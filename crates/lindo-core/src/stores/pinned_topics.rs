// @contract
// Owned state:    PinnedTopicsStoreState (20-item pinned topics store)
// Inputs/Events:  toggle, pin, unpin, move_entry, export_str, restore, clear
// Forbidden:      mutating host disk directly
// Log tag:        [store.pinned_topics]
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

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PinnedTopicEntryRecord {
    pub topic_id: i32,
    #[serde(default)]
    pub title: String,
    #[serde(default)]
    pub category_name: String,
    #[serde(default)]
    pub pinned_at_ms: i64,
    #[serde(default)]
    pub category_color_hex: String,
    #[serde(default)]
    pub category_restricted: bool,
    #[serde(default)]
    pub tags: Vec<String>,
    #[serde(default)]
    pub author_username: String,
    #[serde(default)]
    pub author_avatar_template: String,
    #[serde(default)]
    pub op_verified: bool,
}

#[derive(Debug, Default, Clone)]
pub struct PinnedTopicsStoreState {
    pub entries: Vec<PinnedTopicEntryRecord>,
}

impl PinnedTopicsStoreState {
    const MAX_TITLE_LEN: usize = 160;
    const MAX_CAT_LEN: usize = 48;
    const MAX_COLOR_LEN: usize = 16;
    const MAX_TAG_LEN: usize = 36;
    const MAX_TAGS_PER_TOPIC: usize = 5;
    const MAX_USERNAME_LEN: usize = 64;
    const MAX_AVATAR_LEN: usize = 300;

    fn sanitize_field(raw: &str, max_chars: usize) -> String {
        let mut out = String::new();
        let mut prev_space = true;
        let mut chars_count = 0usize;
        for ch in raw.chars() {
            if ch < ' ' || ch == '\u{007f}' || ch.is_whitespace() {
                if !prev_space && chars_count < max_chars {
                    out.push(' ');
                    chars_count += 1;
                    prev_space = true;
                }
            } else {
                if chars_count >= max_chars {
                    break;
                }
                out.push(ch);
                chars_count += 1;
                prev_space = false;
            }
        }
        out.trim().to_string()
    }

    fn sanitize_tags(raw: &[String]) -> Vec<String> {
        let mut seen: HashSet<String> = HashSet::new();
        let mut out: Vec<String> = Vec::new();
        for item in raw {
            let clean = Self::sanitize_field(item, Self::MAX_TAG_LEN);
            if clean.is_empty() {
                continue;
            }
            let lower = clean.to_lowercase();
            if seen.insert(lower) {
                out.push(clean);
                if out.len() >= Self::MAX_TAGS_PER_TOPIC {
                    break;
                }
            }
        }
        out
    }

    fn normalize_list(raw: Vec<PinnedTopicEntryRecord>) -> Vec<PinnedTopicEntryRecord> {
        let mut seen: HashSet<i32> = HashSet::new();
        let mut out: Vec<PinnedTopicEntryRecord> = Vec::new();
        for item in raw {
            if item.topic_id <= 0 || !seen.insert(item.topic_id) {
                continue;
            }
            let title_s = Self::sanitize_field(&item.title, Self::MAX_TITLE_LEN);
            let title = if title_s.is_empty() {
                format!("话题 #{}", item.topic_id)
            } else {
                title_s
            };
            let author = Self::sanitize_field(&item.author_username, Self::MAX_USERNAME_LEN);
            out.push(PinnedTopicEntryRecord {
                topic_id: item.topic_id,
                title,
                category_name: Self::sanitize_field(&item.category_name, Self::MAX_CAT_LEN),
                pinned_at_ms: item.pinned_at_ms.max(0),
                category_color_hex: Self::sanitize_field(
                    &item.category_color_hex,
                    Self::MAX_COLOR_LEN,
                ),
                category_restricted: item.category_restricted,
                tags: Self::sanitize_tags(&item.tags),
                op_verified: item.op_verified && !author.is_empty(),
                author_username: author,
                author_avatar_template: Self::sanitize_field(
                    &item.author_avatar_template,
                    Self::MAX_AVATAR_LEN,
                ),
            });
            if out.len() >= PINNED_TOPICS_MAX_ITEMS {
                break;
            }
        }
        out
    }

    pub fn parse_topic_id_from_input(raw: &str) -> Option<i32> {
        let trimmed = raw.trim();
        if trimmed.is_empty() {
            return None;
        }
        if trimmed.bytes().all(|b| b.is_ascii_digit()) {
            return trimmed.parse::<i32>().ok().filter(|&id| id > 0);
        }
        let lower = trimmed.to_ascii_lowercase();
        let path = if let Some(rest) = lower.strip_prefix("https://linux.do") {
            rest
        } else if let Some(rest) = lower.strip_prefix("https://www.linux.do") {
            rest
        } else if let Some(rest) = lower.strip_prefix("http://linux.do") {
            rest
        } else if let Some(rest) = lower.strip_prefix("http://www.linux.do") {
            rest
        } else if lower.starts_with('/') {
            lower.as_str()
        } else {
            return None;
        };
        let rest = path.strip_prefix("/t/")?;
        let no_qf = rest.split(['?', '#']).next().unwrap_or("");
        let mut segs = no_qf.split('/').filter(|s| !s.is_empty());
        let first = segs.next()?;
        if first.bytes().all(|b| b.is_ascii_digit()) {
            return first.parse::<i32>().ok().filter(|&id| id > 0);
        }
        let second = segs.next()?;
        if second.bytes().all(|b| b.is_ascii_digit()) {
            return second.parse::<i32>().ok().filter(|&id| id > 0);
        }
        None
    }

    pub fn export_str(&self) -> String {
        if self.entries.is_empty() {
            String::new()
        } else {
            serde_json::to_string(&self.entries).unwrap_or_default()
        }
    }

    pub fn is_pinned(&self, topic_id: i32) -> bool {
        topic_id > 0 && self.entries.iter().any(|e| e.topic_id == topic_id)
    }

    #[allow(clippy::too_many_arguments)]
    pub fn toggle(
        &mut self,
        topic_id: i32,
        title: &str,
        category_name: &str,
        now_ms: i64,
        category_color_hex: &str,
        category_restricted: bool,
        tags: &[String],
        author_username: &str,
        author_avatar_template: &str,
        op_verified: bool,
    ) -> (bool, String) {
        if topic_id <= 0 {
            return (false, self.export_str());
        }
        if self.is_pinned(topic_id) {
            self.entries.retain(|e| e.topic_id != topic_id);
            return (false, self.export_str());
        }
        let clean_author = Self::sanitize_field(author_username, Self::MAX_USERNAME_LEN);
        let title_s = Self::sanitize_field(title, Self::MAX_TITLE_LEN);
        let entry = PinnedTopicEntryRecord {
            topic_id,
            title: if title_s.is_empty() {
                format!("话题 #{topic_id}")
            } else {
                title_s
            },
            category_name: Self::sanitize_field(category_name, Self::MAX_CAT_LEN),
            pinned_at_ms: now_ms.max(0),
            category_color_hex: Self::sanitize_field(category_color_hex, Self::MAX_COLOR_LEN),
            category_restricted,
            tags: Self::sanitize_tags(tags),
            op_verified: op_verified && !clean_author.is_empty(),
            author_username: clean_author,
            author_avatar_template: Self::sanitize_field(
                author_avatar_template,
                Self::MAX_AVATAR_LEN,
            ),
        };
        let mut combined = Vec::with_capacity(self.entries.len() + 1);
        combined.push(entry);
        combined.extend(self.entries.iter().cloned());
        self.entries = Self::normalize_list(combined);
        (true, self.export_str())
    }

    #[allow(clippy::too_many_arguments)]
    pub fn pin(
        &mut self,
        topic_id: i32,
        title: &str,
        category_name: &str,
        now_ms: i64,
        category_color_hex: &str,
        category_restricted: bool,
        tags: &[String],
        author_username: &str,
        author_avatar_template: &str,
        op_verified: bool,
    ) -> Option<String> {
        if topic_id <= 0 {
            return None;
        }
        let existing = self.entries.iter().find(|e| e.topic_id == topic_id).cloned();
        let s_title = Self::sanitize_field(title, Self::MAX_TITLE_LEN);
        let resolved_title = if !s_title.is_empty() {
            s_title
        } else if let Some(ref ex) = existing {
            if !ex.title.is_empty() {
                ex.title.clone()
            } else {
                format!("话题 #{topic_id}")
            }
        } else {
            format!("话题 #{topic_id}")
        };
        let s_cat = Self::sanitize_field(category_name, Self::MAX_CAT_LEN);
        let resolved_cat = if !s_cat.is_empty() {
            s_cat
        } else {
            existing.as_ref().map(|e| e.category_name.clone()).unwrap_or_default()
        };
        let s_color = Self::sanitize_field(category_color_hex, Self::MAX_COLOR_LEN);
        let resolved_color = if !s_color.is_empty() {
            s_color
        } else {
            existing
                .as_ref()
                .map(|e| e.category_color_hex.clone())
                .unwrap_or_default()
        };
        let s_tags = Self::sanitize_tags(tags);
        let resolved_tags = if !s_tags.is_empty() {
            s_tags
        } else {
            existing.as_ref().map(|e| e.tags.clone()).unwrap_or_default()
        };
        let s_author = Self::sanitize_field(author_username, Self::MAX_USERNAME_LEN);
        let s_avatar = Self::sanitize_field(author_avatar_template, Self::MAX_AVATAR_LEN);
        let author_changed = !s_author.is_empty()
            && existing.as_ref().is_some_and(|e| {
                !e.author_username.is_empty()
                    && e.author_username.to_lowercase() != s_author.to_lowercase()
            });
        let resolved_author = if !s_author.is_empty() {
            s_author
        } else {
            existing
                .as_ref()
                .map(|e| e.author_username.clone())
                .unwrap_or_default()
        };
        let resolved_avatar = if !s_avatar.is_empty() {
            s_avatar
        } else if author_changed {
            String::new()
        } else {
            existing
                .as_ref()
                .map(|e| e.author_avatar_template.clone())
                .unwrap_or_default()
        };
        let resolved_op = if author_changed {
            op_verified && !resolved_author.is_empty()
        } else {
            (op_verified || existing.as_ref().is_some_and(|e| e.op_verified))
                && !resolved_author.is_empty()
        };
        let entry = PinnedTopicEntryRecord {
            topic_id,
            title: resolved_title,
            category_name: resolved_cat,
            pinned_at_ms: existing
                .as_ref()
                .map(|e| e.pinned_at_ms)
                .filter(|&t| t > 0)
                .unwrap_or_else(|| now_ms.max(0)),
            category_color_hex: resolved_color,
            category_restricted: category_restricted
                || existing.as_ref().is_some_and(|e| e.category_restricted),
            tags: resolved_tags,
            author_username: resolved_author,
            author_avatar_template: resolved_avatar,
            op_verified: resolved_op,
        };
        let mut combined = vec![entry];
        combined.extend(self.entries.iter().filter(|e| e.topic_id != topic_id).cloned());
        self.entries = Self::normalize_list(combined);
        Some(self.export_str())
    }

    #[allow(clippy::too_many_arguments)]
    pub fn update_metadata_if_pinned(
        &mut self,
        topic_id: i32,
        title: &str,
        category_name: &str,
        category_color_hex: &str,
        category_restricted: bool,
        tags: &[String],
        author_username: &str,
        author_avatar_template: &str,
        op_verified: bool,
    ) -> (bool, String) {
        if topic_id <= 0 {
            return (false, self.export_str());
        }
        let s_title = Self::sanitize_field(title, Self::MAX_TITLE_LEN);
        let s_cat = Self::sanitize_field(category_name, Self::MAX_CAT_LEN);
        let s_color = Self::sanitize_field(category_color_hex, Self::MAX_COLOR_LEN);
        let s_tags = Self::sanitize_tags(tags);
        let s_author = Self::sanitize_field(author_username, Self::MAX_USERNAME_LEN);
        let s_avatar = Self::sanitize_field(author_avatar_template, Self::MAX_AVATAR_LEN);
        if s_title.is_empty()
            && s_cat.is_empty()
            && s_color.is_empty()
            && !category_restricted
            && s_tags.is_empty()
            && s_author.is_empty()
            && s_avatar.is_empty()
            && !op_verified
        {
            return (false, self.export_str());
        }
        let Some(idx) = self.entries.iter().position(|e| e.topic_id == topic_id) else {
            return (false, self.export_str());
        };
        let existing = self.entries[idx].clone();
        let author_changed = !s_author.is_empty()
            && !existing.author_username.is_empty()
            && existing.author_username.to_lowercase() != s_author.to_lowercase();
        let resolved_author = if !s_author.is_empty() {
            s_author
        } else {
            existing.author_username.clone()
        };
        let resolved_avatar = if !s_avatar.is_empty() {
            s_avatar
        } else if author_changed {
            String::new()
        } else {
            existing.author_avatar_template.clone()
        };
        let resolved_op = if author_changed {
            op_verified && !resolved_author.is_empty()
        } else {
            (existing.op_verified || op_verified) && !resolved_author.is_empty()
        };
        let next = PinnedTopicEntryRecord {
            topic_id,
            title: if !s_title.is_empty() {
                s_title
            } else {
                existing.title.clone()
            },
            category_name: if !s_cat.is_empty() {
                s_cat
            } else {
                existing.category_name.clone()
            },
            pinned_at_ms: existing.pinned_at_ms,
            category_color_hex: if !s_color.is_empty() {
                s_color
            } else {
                existing.category_color_hex.clone()
            },
            category_restricted: category_restricted || existing.category_restricted,
            tags: if !s_tags.is_empty() {
                s_tags
            } else {
                existing.tags.clone()
            },
            author_username: resolved_author,
            author_avatar_template: resolved_avatar,
            op_verified: resolved_op,
        };
        if next == existing {
            return (false, self.export_str());
        }
        self.entries[idx] = next;
        (true, self.export_str())
    }

    pub fn unpin(&mut self, topic_id: i32) -> (bool, String) {
        if topic_id <= 0 {
            return (false, self.export_str());
        }
        let before = self.entries.len();
        self.entries.retain(|e| e.topic_id != topic_id);
        (self.entries.len() != before, self.export_str())
    }

    pub fn move_entry(&mut self, topic_id: i32, move_up: bool) -> (bool, String) {
        if topic_id <= 0 {
            return (false, self.export_str());
        }
        let Some(idx) = self.entries.iter().position(|e| e.topic_id == topic_id) else {
            return (false, self.export_str());
        };
        let target = if move_up {
            idx.checked_sub(1)
        } else if idx + 1 < self.entries.len() {
            Some(idx + 1)
        } else {
            None
        };
        let Some(target_idx) = target else {
            return (false, self.export_str());
        };
        let moved = self.entries.remove(idx);
        self.entries.insert(target_idx, moved);
        (true, self.export_str())
    }

    pub fn restore(&mut self, encoded: Option<&str>) {
        let raw = encoded.unwrap_or("").trim();
        if raw.is_empty() {
            self.entries.clear();
            return;
        }
        let Ok(arr) = serde_json::from_str::<Vec<Value>>(raw) else {
            self.entries.clear();
            return;
        };
        let parsed: Vec<PinnedTopicEntryRecord> = arr
            .into_iter()
            .filter_map(|v| serde_json::from_value::<PinnedTopicEntryRecord>(v).ok())
            .collect();
        self.entries = Self::normalize_list(parsed);
    }

    pub fn clear(&mut self, persist: bool) -> bool {
        let had = !self.entries.is_empty();
        self.entries.clear();
        persist && had
    }
}

// ============================================================================
// Global Engine State & Handle Registry
// ============================================================================

