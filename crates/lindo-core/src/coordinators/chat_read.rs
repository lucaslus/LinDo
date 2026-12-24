// @contract
// Owned state:    GLOBAL_CHAT_READ_COORDINATOR (ChatReadCoordinatorState)
// Inputs/Events:  ChatReadCoordinatorState methods, global_chat_read_coordinator
// Forbidden:      network I/O while holding coordinator mutex
// Log tag:        [coordinators.chat_read]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --lib domain_coordinators

use super::bounded_collections::BoundedOrderedMap;
use crate::sync::SafeMutex as Mutex;
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::sync::OnceLock;

const CHAT_FORMAT_VERSION: &str = "v1";
const CHAT_MAX_TRACKED_CHANNELS: usize = 160;
pub(crate) const CHAT_MAX_PENDING_CHANNELS: usize = 80;
const CHAT_PERSIST_CHANNELS_CAP: usize = 120;

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ChatChannelSnapshotInput {
    pub id: i32,
    #[serde(default)]
    pub unread: i32,
    #[serde(default)]
    pub thread_unread: i32,
    #[serde(default)]
    pub last_id: Option<i64>,
    #[serde(default)]
    pub member_read: Option<i64>,
}

#[derive(Debug, Default)]
pub struct ChatReadCoordinatorState {
    owner_username: String,
    locally_read_through: BoundedOrderedMap,
    server_confirmed_through: BoundedOrderedMap,
    pending_mark_reads: BoundedOrderedMap,
}

pub(super) fn clean_owner(username: Option<&str>) -> String {
    let clean = username.unwrap_or("").trim().to_lowercase();
    if clean.is_empty() || clean == "linuxdo_user" {
        String::new()
    } else {
        clean
    }
}

impl ChatReadCoordinatorState {
    pub fn ensure_owner(&mut self, username: Option<&str>) -> bool {
        let clean = clean_owner(username);
        if clean.is_empty() {
            return false;
        }
        if !self.owner_username.is_empty() && self.owner_username != clean {
            self.locally_read_through.clear();
            self.server_confirmed_through.clear();
            self.pending_mark_reads.clear();
            self.owner_username = clean;
            return true;
        }
        self.owner_username = clean;
        false
    }

    /// Returns `(ack_changed, persist_needed)`.
    pub fn acknowledge_local_read(
        &mut self,
        username: Option<&str>,
        channel_id: i32,
        through_message_id: i64,
    ) -> (bool, bool) {
        if channel_id <= 0 || through_message_id <= 0 {
            return (false, false);
        }
        let owner_switched = self.ensure_owner(username);
        let mut changed = false;
        let prev_local = self.locally_read_through.get(channel_id).unwrap_or(0);
        if through_message_id > prev_local {
            self.locally_read_through
                .put_bounded(channel_id, through_message_id, CHAT_MAX_TRACKED_CHANNELS);
            changed = true;
        }
        let confirmed = self.server_confirmed_through.get(channel_id).unwrap_or(0);
        if through_message_id > confirmed {
            let prev_pending = self.pending_mark_reads.get(channel_id).unwrap_or(0);
            if through_message_id > prev_pending {
                self.pending_mark_reads.put_bounded(
                    channel_id,
                    through_message_id,
                    CHAT_MAX_PENDING_CHANNELS,
                );
                changed = true;
            }
        }
        (changed, owner_switched || changed)
    }

    pub fn on_server_mark_read_confirmed(
        &mut self,
        username: Option<&str>,
        channel_id: i32,
        through_message_id: i64,
    ) -> bool {
        if channel_id <= 0 || through_message_id <= 0 {
            return false;
        }
        let owner_switched = self.ensure_owner(username);
        let mut changed = false;
        let prev_local = self.locally_read_through.get(channel_id).unwrap_or(0);
        if through_message_id > prev_local {
            self.locally_read_through
                .put_bounded(channel_id, through_message_id, CHAT_MAX_TRACKED_CHANNELS);
            changed = true;
        }
        let prev_confirmed = self.server_confirmed_through.get(channel_id).unwrap_or(0);
        if through_message_id > prev_confirmed {
            self.server_confirmed_through.put_bounded(
                channel_id,
                through_message_id,
                CHAT_MAX_TRACKED_CHANNELS,
            );
            changed = true;
        }
        if let Some(pending) = self.pending_mark_reads.get(channel_id) {
            if pending <= through_message_id {
                self.pending_mark_reads.remove(channel_id);
                changed = true;
            }
        }
        owner_switched || changed
    }

    pub fn discard_pending_channel(&mut self, username: Option<&str>, channel_id: i32) -> bool {
        if channel_id <= 0 {
            return false;
        }
        let clean = clean_owner(username);
        if !clean.is_empty() && !self.owner_username.is_empty() && self.owner_username != clean {
            return false;
        }
        self.pending_mark_reads.remove(channel_id).is_some()
    }

    pub fn reconcile_channel_snapshot(
        &mut self,
        username: Option<&str>,
        channels: &[ChatChannelSnapshotInput],
    ) -> bool {
        if channels.is_empty() {
            return false;
        }
        let owner_switched = self.ensure_owner(username);
        let mut changed = false;
        for ch in channels {
            if ch.id <= 0 {
                continue;
            }
            let server_read = ch.member_read.unwrap_or(0);
            if server_read > 0 {
                if server_read > self.server_confirmed_through.get(ch.id).unwrap_or(0) {
                    self.server_confirmed_through.put_bounded(
                        ch.id,
                        server_read,
                        CHAT_MAX_TRACKED_CHANNELS,
                    );
                    changed = true;
                }
                if server_read > self.locally_read_through.get(ch.id).unwrap_or(0) {
                    self.locally_read_through.put_bounded(
                        ch.id,
                        server_read,
                        CHAT_MAX_TRACKED_CHANNELS,
                    );
                    changed = true;
                }
            }
            if let Some(pending) = self.pending_mark_reads.get(ch.id) {
                let main_cleared_on_server =
                    ch.unread <= ch.thread_unread && ch.last_id.is_none_or(|last| last >= pending);
                if server_read >= pending || main_cleared_on_server {
                    let effective_confirmed = server_read.max(pending);
                    if effective_confirmed > self.server_confirmed_through.get(ch.id).unwrap_or(0) {
                        self.server_confirmed_through.put_bounded(
                            ch.id,
                            effective_confirmed,
                            CHAT_MAX_TRACKED_CHANNELS,
                        );
                    }
                    self.pending_mark_reads.remove(ch.id);
                    changed = true;
                }
            }
        }
        owner_switched || changed
    }

    fn owner_matches(&self, username: Option<&str>) -> bool {
        let clean = clean_owner(username);
        !clean.is_empty() && (self.owner_username.is_empty() || self.owner_username == clean)
    }

    pub fn snapshot_local_read_through(&self, username: Option<&str>) -> Vec<(i32, i64)> {
        if !self.owner_matches(username) {
            return Vec::new();
        }
        self.locally_read_through.iter().copied().collect()
    }

    pub fn snapshot_server_confirmed_through(&self, username: Option<&str>) -> Vec<(i32, i64)> {
        if !self.owner_matches(username) {
            return Vec::new();
        }
        self.server_confirmed_through.iter().copied().collect()
    }

    pub fn snapshot_pending_reads(&self, username: Option<&str>) -> Vec<(i32, i64)> {
        if !self.owner_matches(username) {
            return Vec::new();
        }
        self.pending_mark_reads.iter().copied().collect()
    }

    pub fn export(&self) -> String {
        if self.owner_username.is_empty()
            || (self.locally_read_through.is_empty()
                && self.server_confirmed_through.is_empty()
                && self.pending_mark_reads.is_empty())
        {
            return String::new();
        }
        [
            CHAT_FORMAT_VERSION.to_string(),
            self.owner_username.clone(),
            self.locally_read_through.encode(CHAT_PERSIST_CHANNELS_CAP),
            self.server_confirmed_through
                .encode(CHAT_PERSIST_CHANNELS_CAP),
            self.pending_mark_reads.encode(CHAT_MAX_PENDING_CHANNELS),
        ]
        .join("|")
    }

    pub fn restore(&mut self, encoded: Option<&str>) {
        self.locally_read_through.clear();
        self.server_confirmed_through.clear();
        self.pending_mark_reads.clear();
        self.owner_username.clear();

        let raw = encoded.unwrap_or("").trim();
        if raw.is_empty() {
            return;
        }
        let parts: Vec<&str> = raw.split('|').collect();
        if parts.len() < 5 || parts[0] != CHAT_FORMAT_VERSION {
            return;
        }
        let restored_owner = clean_owner(Some(parts[1]));
        if restored_owner.is_empty() {
            return;
        }
        self.owner_username = restored_owner;

        fn decode_into(segment: &str, target: &mut BoundedOrderedMap, cap: usize) {
            if segment.trim().is_empty() {
                return;
            }
            for token in segment.split(',') {
                let Some((ch_raw, msg_raw)) = token.split_once(':') else {
                    continue;
                };
                let Ok(ch_id) = ch_raw.trim().parse::<i32>() else {
                    continue;
                };
                let Ok(msg_id) = msg_raw.trim().parse::<i64>() else {
                    continue;
                };
                if ch_id > 0 && msg_id > 0 {
                    let prev = target.get(ch_id).unwrap_or(0);
                    target.put_bounded(ch_id, prev.max(msg_id), cap);
                }
            }
        }

        decode_into(
            parts[2],
            &mut self.locally_read_through,
            CHAT_MAX_TRACKED_CHANNELS,
        );
        decode_into(
            parts[3],
            &mut self.server_confirmed_through,
            CHAT_MAX_TRACKED_CHANNELS,
        );
        decode_into(
            parts[4],
            &mut self.pending_mark_reads,
            CHAT_MAX_PENDING_CHANNELS,
        );

        let confirmed_pairs: Vec<(i32, i64)> =
            self.server_confirmed_through.iter().copied().collect();
        for (ch_id, confirmed_id) in confirmed_pairs {
            if confirmed_id > self.locally_read_through.get(ch_id).unwrap_or(0) {
                self.locally_read_through.put_bounded(
                    ch_id,
                    confirmed_id,
                    CHAT_MAX_TRACKED_CHANNELS,
                );
            }
            if let Some(pending) = self.pending_mark_reads.get(ch_id) {
                if pending <= confirmed_id {
                    self.pending_mark_reads.remove(ch_id);
                }
            }
        }
    }

    pub fn clear(&mut self) {
        self.owner_username.clear();
        self.locally_read_through.clear();
        self.server_confirmed_through.clear();
        self.pending_mark_reads.clear();
    }
}

static GLOBAL_CHAT_READ_COORDINATOR: OnceLock<Mutex<ChatReadCoordinatorState>> = OnceLock::new();

pub fn global_chat_read_coordinator() -> &'static Mutex<ChatReadCoordinatorState> {
    GLOBAL_CHAT_READ_COORDINATOR.get_or_init(|| Mutex::new(ChatReadCoordinatorState::default()))
}

// ============================================================================
// NotificationReadCoordinator — 1:1 parity with Android `NotificationReadCoordinator.kt`
// ============================================================================
