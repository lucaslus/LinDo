// @contract
// Owned state:    GLOBAL_NOTIFICATION_READ_COORDINATOR (NotificationReadCoordinatorState)
// Inputs/Events:  NotificationReadCoordinatorState methods, global_notification_read_coordinator
// Forbidden:      network I/O while holding coordinator mutex
// Log tag:        [coordinators.notification_read]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --lib domain_coordinators

use super::bounded_collections::BoundedOrderedSet;
use super::chat_read::clean_owner;
use crate::sync::SafeMutex as Mutex;
use serde::{Deserialize, Serialize};
use std::collections::HashSet;
use std::sync::OnceLock;

const NOTIF_FORMAT_VERSION: &str = "v1";
const NOTIF_MAX_TRACKED_IDS: usize = 1_000;
const NOTIF_MAX_PENDING_IDS: usize = 500;
const NOTIF_PERSIST_TRACKED_CAP: usize = 300;
const NOTIF_PERSIST_PENDING_CAP: usize = 150;
const POST_FLOOR_READABLE_TYPES: &[i32] = &[1, 2, 3, 6, 7, 9, 15, 17, 36, 37, 38, 801, 802];

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NotificationOverlayItemInput {
    pub id: i32,
    #[serde(default)]
    pub notification_type: i32,
    #[serde(default)]
    pub read: bool,
    #[serde(default)]
    pub topic_id: i32,
    #[serde(default = "default_post_number")]
    pub post_number: i32,
    #[serde(default)]
    pub count: i32,
    #[serde(default)]
    pub confirmed_topic_floor: i32,
}

fn default_post_number() -> i32 {
    1
}

#[derive(Debug, Default)]
pub struct NotificationReadCoordinatorState {
    owner_username: String,
    locally_read_ids: BoundedOrderedSet,
    pending_mark_read_ids: BoundedOrderedSet,
    unconfirmed_overlaid_ids: BoundedOrderedSet,
}

impl NotificationReadCoordinatorState {
    pub fn is_auto_readable_by_topic_floor(
        topic_id: i32,
        post_number: i32,
        count: i32,
        notification_type: i32,
    ) -> bool {
        topic_id > 0
            && post_number > 0
            && count <= 1
            && POST_FLOOR_READABLE_TYPES.contains(&notification_type)
    }

    pub fn ensure_owner(&mut self, username: Option<&str>) -> bool {
        let clean = clean_owner(username);
        if clean.is_empty() {
            return false;
        }
        if !self.owner_username.is_empty() && self.owner_username != clean {
            self.locally_read_ids.clear();
            self.pending_mark_read_ids.clear();
            self.unconfirmed_overlaid_ids.clear();
            self.owner_username = clean;
            return true;
        }
        self.owner_username = clean;
        false
    }

    /// Returns `(added, persist_needed)`.
    pub fn acknowledge_single_read(
        &mut self,
        id: i32,
        was_unread_on_server: bool,
    ) -> (bool, bool) {
        if id <= 0 {
            return (false, false);
        }
        let added = self.locally_read_ids.add_bounded(id, NOTIF_MAX_TRACKED_IDS);
        let pending_changed = self
            .pending_mark_read_ids
            .add_bounded(id, NOTIF_MAX_PENDING_IDS);
        let unconfirmed_changed = if was_unread_on_server {
            self.unconfirmed_overlaid_ids
                .add_bounded(id, NOTIF_MAX_PENDING_IDS)
        } else {
            false
        };
        (added, added || pending_changed || unconfirmed_changed)
    }

    pub fn acknowledge_all_read(&mut self, known_ids: &[i32]) -> bool {
        let mut changed =
            !self.pending_mark_read_ids.is_empty() || !self.unconfirmed_overlaid_ids.is_empty();
        for &id in known_ids {
            if id > 0 && self.locally_read_ids.add_bounded(id, NOTIF_MAX_TRACKED_IDS) {
                changed = true;
            }
        }
        self.pending_mark_read_ids.clear();
        self.unconfirmed_overlaid_ids.clear();
        changed
    }

    pub fn on_server_mark_read_confirmed(&mut self, id: i32) -> bool {
        if id <= 0 {
            return false;
        }
        let removed_pending = self.pending_mark_read_ids.remove(id);
        let removed_unconfirmed = self.unconfirmed_overlaid_ids.remove(id);
        let added_local = self.locally_read_ids.add_bounded(id, NOTIF_MAX_TRACKED_IDS);
        removed_pending || removed_unconfirmed || added_local
    }

    pub fn discard_pending_id(&mut self, id: i32) -> bool {
        if id <= 0 {
            return false;
        }
        let removed_pending = self.pending_mark_read_ids.remove(id);
        let removed_unconfirmed = self.unconfirmed_overlaid_ids.remove(id);
        removed_pending || removed_unconfirmed
    }

    pub fn overlay_notifications(
        &mut self,
        items: &[NotificationOverlayItemInput],
        from_authoritative_server_payload: bool,
        is_authoritative_page_zero: bool,
        page_size_limit: usize,
    ) -> (Vec<bool>, bool) {
        if items.is_empty() {
            let mut changed = false;
            if from_authoritative_server_payload
                && is_authoritative_page_zero
                && !self.unconfirmed_overlaid_ids.is_empty()
            {
                self.unconfirmed_overlaid_ids.clear();
                changed = true;
            }
            return (Vec::new(), changed);
        }

        let mut changed = false;
        if from_authoritative_server_payload
            && is_authoritative_page_zero
            && items.len() < page_size_limit
        {
            let raw_unread_ids: HashSet<i32> =
                items.iter().filter(|i| !i.read).map(|i| i.id).collect();
            let raw_read_ids: HashSet<i32> =
                items.iter().filter(|i| i.read).map(|i| i.id).collect();
            let before_size = self.unconfirmed_overlaid_ids.len();
            let pending_snapshot = &self.pending_mark_read_ids;
            self.unconfirmed_overlaid_ids.retain(|id| {
                (raw_unread_ids.contains(&id) || pending_snapshot.contains(id))
                    && !raw_read_ids.contains(&id)
            });
            if self.unconfirmed_overlaid_ids.len() != before_size {
                changed = true;
            }
        }

        let mut read_flags = Vec::with_capacity(items.len());
        for item in items {
            if item.read {
                if from_authoritative_server_payload {
                    if self.pending_mark_read_ids.remove(item.id) {
                        changed = true;
                    }
                    if self.unconfirmed_overlaid_ids.remove(item.id) {
                        changed = true;
                    }
                }
                read_flags.push(true);
            } else {
                let read_locally = self.locally_read_ids.contains(item.id);
                let read_by_topic_floor = Self::is_auto_readable_by_topic_floor(
                    item.topic_id,
                    item.post_number,
                    item.count,
                    item.notification_type,
                ) && item.confirmed_topic_floor >= item.post_number;
                if read_locally || read_by_topic_floor {
                    if self
                        .locally_read_ids
                        .add_bounded(item.id, NOTIF_MAX_TRACKED_IDS)
                    {
                        changed = true;
                    }
                    if read_by_topic_floor
                        && self
                            .pending_mark_read_ids
                            .add_bounded(item.id, NOTIF_MAX_PENDING_IDS)
                    {
                        changed = true;
                    }
                    if from_authoritative_server_payload
                        && self
                            .unconfirmed_overlaid_ids
                            .add_bounded(item.id, NOTIF_MAX_PENDING_IDS)
                    {
                        changed = true;
                    }
                    read_flags.push(true);
                } else {
                    read_flags.push(false);
                }
            }
        }

        (read_flags, changed)
    }

    pub fn adjust_external_server_unread_count(&self, server_reported_unread: i32) -> i32 {
        (server_reported_unread.max(0) - (self.unconfirmed_overlaid_ids.len() as i32)).max(0)
    }

    pub fn snapshot_pending_ids(&self) -> Vec<i32> {
        self.pending_mark_read_ids.to_vec()
    }

    pub fn is_locally_read(&self, id: i32) -> bool {
        id > 0 && self.locally_read_ids.contains(id)
    }

    pub fn resolve_authoritative_unread_count(
        read_flags: &[bool],
        previous_cached_count: i32,
        page_size_limit: usize,
    ) -> i32 {
        let page_unread = read_flags.iter().filter(|&&r| !r).count() as i32;
        if read_flags.len() < page_size_limit || read_flags.iter().any(|&r| r) {
            page_unread
        } else {
            previous_cached_count.max(0).max(page_unread)
        }
    }

    pub fn resolve_authoritative_unread_count_with_pm(
        read_flags: &[bool],
        pm_flags: &[bool],
        previous_cached_count: i32,
        page_size_limit: usize,
    ) -> i32 {
        let page_unread = read_flags
            .iter()
            .enumerate()
            .filter(|(idx, &read)| !read && !pm_flags.get(*idx).copied().unwrap_or(false))
            .count() as i32;
        if read_flags.len() < page_size_limit || read_flags.iter().any(|&r| r) {
            page_unread
        } else {
            previous_cached_count.max(0).max(page_unread)
        }
    }

    pub fn export(&self) -> String {
        if self.owner_username.is_empty()
            || (self.locally_read_ids.is_empty()
                && self.pending_mark_read_ids.is_empty()
                && self.unconfirmed_overlaid_ids.is_empty())
        {
            return String::new();
        }
        [
            NOTIF_FORMAT_VERSION.to_string(),
            self.owner_username.clone(),
            self.locally_read_ids.encode(NOTIF_PERSIST_TRACKED_CAP),
            self.pending_mark_read_ids.encode(NOTIF_PERSIST_PENDING_CAP),
            self.unconfirmed_overlaid_ids
                .encode(NOTIF_PERSIST_PENDING_CAP),
        ]
        .join("|")
    }

    pub fn restore(&mut self, encoded: Option<&str>) {
        self.locally_read_ids.clear();
        self.pending_mark_read_ids.clear();
        self.unconfirmed_overlaid_ids.clear();
        self.owner_username.clear();

        let raw = encoded.unwrap_or("").trim();
        if raw.is_empty() {
            return;
        }
        let parts: Vec<&str> = raw.split('|').collect();
        if parts.len() < 4 || parts[0] != NOTIF_FORMAT_VERSION {
            return;
        }
        let restored_owner = clean_owner(Some(parts[1]));
        if restored_owner.is_empty() {
            return;
        }
        self.owner_username = restored_owner;

        fn decode_into(segment: &str, target: &mut BoundedOrderedSet, cap: usize) {
            if segment.trim().is_empty() {
                return;
            }
            for token in segment.split(',') {
                let Ok(id) = token.trim().parse::<i32>() else {
                    continue;
                };
                if id > 0 {
                    target.add_bounded(id, cap);
                }
            }
        }

        decode_into(parts[2], &mut self.locally_read_ids, NOTIF_MAX_TRACKED_IDS);
        decode_into(
            parts[3],
            &mut self.pending_mark_read_ids,
            NOTIF_MAX_PENDING_IDS,
        );
        if parts.len() >= 5 {
            decode_into(
                parts[4],
                &mut self.unconfirmed_overlaid_ids,
                NOTIF_MAX_PENDING_IDS,
            );
        } else {
            for id in self.pending_mark_read_ids.to_vec() {
                self.unconfirmed_overlaid_ids
                    .add_bounded(id, NOTIF_MAX_PENDING_IDS);
            }
        }
        for id in self.pending_mark_read_ids.to_vec() {
            self.locally_read_ids
                .add_bounded(id, NOTIF_MAX_TRACKED_IDS);
        }
    }

    pub fn clear(&mut self) {
        self.owner_username.clear();
        self.locally_read_ids.clear();
        self.pending_mark_read_ids.clear();
        self.unconfirmed_overlaid_ids.clear();
    }
}

static GLOBAL_NOTIFICATION_READ_COORDINATOR: OnceLock<Mutex<NotificationReadCoordinatorState>> =
    OnceLock::new();

pub fn global_notification_read_coordinator() -> &'static Mutex<NotificationReadCoordinatorState> {
    GLOBAL_NOTIFICATION_READ_COORDINATOR
        .get_or_init(|| Mutex::new(NotificationReadCoordinatorState::default()))
}

// ============================================================================
// DeepLinkPolicy — 1:1 parity with Android `AndroidDeepLinkPolicy.kt` + `FeatureLinks.kt`
// ============================================================================
