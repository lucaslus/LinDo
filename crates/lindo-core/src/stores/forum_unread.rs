// @contract
// Owned state:    ForumUnreadState (monotonic versioned unread counters)
// Inputs/Events:  ForumUnreadNotificationInput, ForumUnreadInboxRowInput
// Forbidden:      allowing rehydrate to roll back monotonic version
// Log tag:        [store.forum_unread]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --lib unified_net_guard

use crate::unified_net_guard::*;
use super::*;
use crate::net::*;
use chrono::{DateTime, NaiveDateTime};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::collections::{HashMap, HashSet, VecDeque};
use std::net::Ipv4Addr;
use std::sync::atomic::{AtomicU64, Ordering};
use crate::sync::SafeMutex as Mutex;
use std::sync::{Arc, OnceLock};

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ForumUnreadNotificationInput {
    #[serde(default)]
    pub id: i32,
    #[serde(default)]
    pub topic_id: i32,
    #[serde(default = "default_forum_unread_post_number")]
    pub post_number: i32,
    #[serde(default)]
    pub read: bool,
    #[serde(default)]
    pub is_private_message: bool,
}

pub(super) fn default_forum_unread_post_number() -> i32 {
    1
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ForumUnreadInboxRowInput {
    #[serde(default)]
    pub id: i32,
    #[serde(default)]
    pub unseen: bool,
    #[serde(default)]
    pub unread_posts: i32,
    #[serde(default)]
    pub highest_post_number: i32,
    #[serde(default)]
    pub posts_count: i32,
}

/// Pure PM-thread vs notification unread deduplication state machine (`v1.1.68` `ForumUnread.kt`).
#[derive(Debug, Default, Clone)]
pub struct ForumUnreadState {
    pub(super) published: Option<(i32, i32)>,
    pub(super) notices: HashMap<i32, i32>,
    pub(super) inbox: HashMap<i32, i32>,
    pub(super) summary_pm: i32,
    pub(super) has_inbox: bool,
    pub(super) has_page: bool,
    pub(super) version: i64,
}

impl ForumUnreadState {
    fn snapshot_with_changed(&self, changed: bool) -> Value {
        match self.published {
            Some((notifications, private_messages)) => {
                let total = (notifications as i64 + private_messages as i64)
                    .min(i32::MAX as i64) as i32;
                json!({
                    "hasValue": true,
                    "notifications": notifications,
                    "privateMessages": private_messages,
                    "total": total,
                    "changed": changed,
                    "version": self.version,
                    "summaryPm": self.summary_pm,
                    "hasInbox": self.has_inbox,
                    "hasPage": self.has_page,
                    "noticeCount": self.notices.len(),
                    "inboxCount": self.inbox.len()
                })
            }
            None => json!({
                "hasValue": false,
                "notifications": Value::Null,
                "privateMessages": Value::Null,
                "total": Value::Null,
                "changed": changed,
                "version": self.version,
                "summaryPm": self.summary_pm,
                "hasInbox": self.has_inbox,
                "hasPage": self.has_page,
                "noticeCount": self.notices.len(),
                "inboxCount": self.inbox.len()
            }),
        }
    }

    pub fn snapshot(&self) -> Value {
        self.snapshot_with_changed(false)
    }

    fn publish(&mut self, notifications: i32) -> Value {
        let mut union_keys: HashSet<i32> = HashSet::with_capacity(self.notices.len() + self.inbox.len());
        union_keys.extend(self.notices.keys().copied());
        union_keys.extend(self.inbox.keys().copied());
        let next = (
            notifications.max(0),
            self.summary_pm.max(union_keys.len() as i32),
        );
        let changed = self.published != Some(next);
        if changed {
            self.published = Some(next);
        }
        self.snapshot_with_changed(changed)
    }

    pub fn reset(&mut self) -> Value {
        let had_value = self.published.is_some();
        self.version += 1;
        self.notices.clear();
        self.inbox.clear();
        self.summary_pm = 0;
        self.has_inbox = false;
        self.has_page = false;
        self.published = None;
        self.snapshot_with_changed(had_value)
    }

    pub fn on_summary(&mut self, total: i32, private_messages: Option<i32>) -> Value {
        if !self.has_inbox {
            if let Some(pm) = private_messages {
                self.summary_pm = pm.max(0);
            }
        }
        let regular = if self.has_page {
            self.published.map_or(0, |(n, _)| n)
        } else {
            total - self.summary_pm
        };
        self.publish(regular)
    }

    pub fn on_notifications(
        &mut self,
        items: &[ForumUnreadNotificationInput],
        previous: i32,
        page_size_limit: usize,
    ) -> Value {
        self.version += 1;
        self.has_page = true;
        self.notices.clear();
        for item in items {
            if item.read {
                continue;
            }
            if item.is_private_message {
                let key = if item.topic_id > 0 {
                    item.topic_id
                } else {
                    -item.id
                };
                let floor = item.post_number.max(1);
                let entry = self.notices.entry(key).or_insert(0);
                if floor > *entry {
                    *entry = floor;
                }
            }
        }
        let previous_regular = previous - self.summary_pm.max(self.notices.len() as i32);
        let page_unread = items
            .iter()
            .filter(|i| !i.read && !i.is_private_message)
            .count() as i32;
        let resolved_regular = if items.len() < page_size_limit || items.iter().any(|i| i.read) {
            page_unread
        } else {
            previous_regular.max(0).max(page_unread)
        };
        self.publish(resolved_regular)
    }

    pub fn mark_notifications_read(&mut self) -> Value {
        for (&id, &floor) in &self.notices {
            if id > 0 {
                let entry = self.inbox.entry(id).or_insert(0);
                if floor > *entry {
                    *entry = floor;
                }
            }
        }
        self.on_notifications(&[], 0, 60)
    }

    pub fn on_inbox(
        &mut self,
        rows: &[ForumUnreadInboxRowInput],
        complete: bool,
        fallback: i32,
    ) -> Value {
        self.version += 1;
        self.has_inbox = true;
        if complete {
            self.inbox.clear();
            self.summary_pm = 0;
        }
        for row in rows {
            if row.unseen || row.unread_posts > 0 {
                let floor = if row.unread_posts > 0 {
                    row.highest_post_number.max(row.posts_count).max(1)
                } else {
                    1
                };
                self.inbox.insert(row.id, floor);
            } else {
                self.inbox.remove(&row.id);
                if self.notices.get(&row.id).copied().unwrap_or(0) <= row.highest_post_number {
                    self.notices.remove(&row.id);
                }
            }
        }
        let regular = self.published.map_or(fallback, |(n, _)| n);
        self.publish(regular)
    }

    pub fn mark_topic_read(&mut self, topic_id: i32, floor: i32) -> Value {
        let latest = self
            .notices
            .get(&topic_id)
            .copied()
            .unwrap_or(0)
            .max(self.inbox.get(&topic_id).copied().unwrap_or(0));
        if latest <= 0 || floor < latest {
            return self.snapshot_with_changed(false);
        }
        self.version += 1;
        self.has_inbox = true;
        self.notices.remove(&topic_id);
        self.inbox.remove(&topic_id);
        self.summary_pm = (self.summary_pm - 1).max(0);
        let regular = self.published.map_or(0, |(n, _)| n);
        self.publish(regular)
    }

    pub fn mark_notification_read(&mut self, fallback: i32) -> Value {
        self.version += 1;
        self.has_page = true;
        let base = self.published.map_or(fallback, |(n, _)| n);
        self.publish(base - 1)
    }
}

pub fn reset_scope_forum_unread(scope_name: Option<&str>) {
    let reg = registry();
    let name = scope_name.unwrap_or("default").trim();
    let key = if name.is_empty() { "default" } else { name };
    let scope_opt = reg.scopes.lock().unwrap().get(key).cloned();
    if let Some(scope) = scope_opt {
        scope.forum_unread.lock().unwrap().reset();
    }
}

pub fn should_mitm_host(host: &str) -> bool {
    let clean = host.trim().trim_end_matches('.').to_ascii_lowercase();
    if clean.is_empty() {
        return false;
    }
    clean == "linux.do"
        || clean.ends_with(".linux.do")
        || clean == "ldstatic.com"
        || clean.ends_with(".ldstatic.com")
        || clean == "idcflare.com"
        || clean.ends_with(".idcflare.com")
}

pub fn forum_proxy_applies(
    host: &str,
    http: bool,
    socks: bool,
    pac: bool,
    bypass_entries: &[String],
) -> bool {
    if !http && !socks && !pac {
        return false;
    }
    let target = host.trim().trim_end_matches('.').to_ascii_lowercase();
    for raw in bypass_entries {
        for part in raw.split(['|', ',']) {
            let pattern = part.trim().to_ascii_lowercase();
            if pattern.is_empty() {
                continue;
            }
            let bypassed = if pattern == "*" {
                true
            } else if let Some(rest) = pattern.strip_prefix("*.") {
                target.ends_with(&format!(".{rest}")) || target == rest
            } else if let Some(suffix) = pattern.strip_prefix('*') {
                target.ends_with(suffix)
            } else if let Some(prefix) = pattern.strip_suffix('*') {
                target.starts_with(prefix)
            } else {
                target == pattern
            };
            if bypassed {
                return false;
            }
        }
    }
    true
}

