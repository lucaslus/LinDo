use serde::{Deserialize, Serialize};
use std::collections::{HashSet, VecDeque};
use crate::sync::SafeMutex as Mutex;
use std::sync::OnceLock;

// ============================================================================
// ChatReadCoordinator — 1:1 parity with Android `ChatReadCoordinator.kt`
// ============================================================================

const CHAT_FORMAT_VERSION: &str = "v1";
const CHAT_MAX_TRACKED_CHANNELS: usize = 160;
const CHAT_MAX_PENDING_CHANNELS: usize = 80;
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
struct BoundedOrderedMap {
    entries: VecDeque<(i32, i64)>,
}

impl BoundedOrderedMap {
    fn get(&self, key: i32) -> Option<i64> {
        self.entries
            .iter()
            .rev()
            .find_map(|&(k, v)| (k == key).then_some(v))
    }

    fn is_empty(&self) -> bool {
        self.entries.is_empty()
    }

    fn clear(&mut self) {
        self.entries.clear();
    }

    fn remove(&mut self, key: i32) -> Option<i64> {
        if let Some(pos) = self.entries.iter().position(|&(k, _)| k == key) {
            self.entries.remove(pos).map(|(_, v)| v)
        } else {
            None
        }
    }

    fn put_bounded(&mut self, key: i32, value: i64, max_entries: usize) {
        self.remove(key);
        self.entries.push_back((key, value));
        while self.entries.len() > max_entries {
            self.entries.pop_front();
        }
    }

    fn iter(&self) -> impl Iterator<Item = &(i32, i64)> {
        self.entries.iter()
    }

    fn encode(&self, cap: usize) -> String {
        let skip = self.entries.len().saturating_sub(cap);
        self.entries
            .iter()
            .skip(skip)
            .map(|(k, v)| format!("{k}:{v}"))
            .collect::<Vec<_>>()
            .join(",")
    }
}

#[derive(Debug, Default)]
pub struct ChatReadCoordinatorState {
    owner_username: String,
    locally_read_through: BoundedOrderedMap,
    server_confirmed_through: BoundedOrderedMap,
    pending_mark_reads: BoundedOrderedMap,
}

fn clean_owner(username: Option<&str>) -> String {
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
struct BoundedOrderedSet {
    items: VecDeque<i32>,
    lookup: HashSet<i32>,
}

impl BoundedOrderedSet {
    fn contains(&self, id: i32) -> bool {
        self.lookup.contains(&id)
    }

    fn is_empty(&self) -> bool {
        self.items.is_empty()
    }

    fn len(&self) -> usize {
        self.items.len()
    }

    fn clear(&mut self) {
        self.items.clear();
        self.lookup.clear();
    }

    fn remove(&mut self, id: i32) -> bool {
        if !self.lookup.remove(&id) {
            return false;
        }
        if let Some(pos) = self.items.iter().position(|&v| v == id) {
            self.items.remove(pos);
        }
        true
    }

    fn add_bounded(&mut self, id: i32, max_entries: usize) -> bool {
        if !self.lookup.insert(id) {
            return false;
        }
        self.items.push_back(id);
        while self.items.len() > max_entries {
            if let Some(evicted) = self.items.pop_front() {
                self.lookup.remove(&evicted);
            } else {
                break;
            }
        }
        true
    }

    fn retain<F>(&mut self, mut predicate: F)
    where
        F: FnMut(i32) -> bool,
    {
        self.items.retain(|&id| {
            let keep = predicate(id);
            if !keep {
                self.lookup.remove(&id);
            }
            keep
        });
    }

    fn to_vec(&self) -> Vec<i32> {
        self.items.iter().copied().collect()
    }

    fn encode(&self, cap: usize) -> String {
        let skip = self.items.len().saturating_sub(cap);
        self.items
            .iter()
            .skip(skip)
            .map(i32::to_string)
            .collect::<Vec<_>>()
            .join(",")
    }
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

const FEATURE_SLUGS: &[&str] = &[
    "beta",
    "network",
    "diagnostics",
    "appearance",
    "apps",
    "shortcuts",
];
const OLD_GUIDE_PREFIX: &str = "https://lucaslus.github.io/LinDo/go/";
const BLOCKED_DEEP_LINK_PREFIXES: &[&str] =
    &["/user-api-key", "/login", "/session", "/challenge", "/auth"];

fn is_legacy_retired_host(host: &str) -> bool {
    if host.len() != 24 {
        return false;
    }
    let mut hash: u64 = 0xcbf29ce484222325;
    for b in host.bytes() {
        hash = (hash ^ (b as u64)).wrapping_mul(1099511628211);
    }
    hash == 0x1ce1003d48c6cef1
}

pub fn resolve_feature_url(raw: &str) -> Option<String> {
    let char_len = raw.chars().count();
    if !(12..=180).contains(&char_len) {
        return None;
    }
    let key: String = if raw.starts_with("lindo://go/") || raw.starts_with("#lindo-go-") {
        raw.to_string()
    } else if let Some(rest) = raw.strip_prefix(OLD_GUIDE_PREFIX) {
        format!("lindo://go/{}", rest.trim_end_matches('/'))
    } else if raw.contains("#lindo-go-") {
        let idx = raw.find("#lindo-go-")?;
        let prefix = &raw[..idx];
        let frag = &raw[idx..];
        let slug = frag.strip_prefix("#lindo-go-")?;
        if slug.is_empty() || !slug.bytes().all(|b| b.is_ascii_lowercase()) {
            return None;
        }
        let body = prefix.strip_prefix("https://linux.do").unwrap_or(prefix);
        let t_rest = body.strip_prefix("/t/")?.trim_end_matches('/');
        let segs: Vec<&str> = t_rest.split('/').collect();
        let valid_topic_path = match segs.as_slice() {
            [topic_id] => !topic_id.is_empty() && topic_id.bytes().all(|b| b.is_ascii_digit()),
            [slug_seg, topic_id] => {
                !slug_seg.is_empty()
                    && !slug_seg.chars().any(char::is_whitespace)
                    && !topic_id.is_empty()
                    && topic_id.bytes().all(|b| b.is_ascii_digit())
            }
            [slug_seg, topic_id, post_num] => {
                !slug_seg.is_empty()
                    && !slug_seg.chars().any(char::is_whitespace)
                    && !topic_id.is_empty()
                    && topic_id.bytes().all(|b| b.is_ascii_digit())
                    && !post_num.is_empty()
                    && post_num.bytes().all(|b| b.is_ascii_digit())
            }
            _ => false,
        };
        if !valid_topic_path {
            return None;
        }
        frag.to_string()
    } else {
        let idx = raw.find("/dl/assets/lindo-go/")?;
        let prefix = &raw[..idx];
        let host = prefix.strip_prefix("https://")?.strip_suffix(":18443")?;
        if host.len() != 24
            || !host
                .bytes()
                .all(|b| matches!(b, b'a'..=b'z' | b'0'..=b'9' | b'.' | b'-'))
            || !is_legacy_retired_host(host)
        {
            return None;
        }
        let slug = raw[idx + "/dl/assets/lindo-go/".len()..].trim_end_matches('/');
        if slug.is_empty() || !slug.bytes().all(|b| b.is_ascii_lowercase()) {
            return None;
        }
        format!("lindo://go/{slug}")
    };

    for &slug in FEATURE_SLUGS {
        let expected_url = format!("lindo://go/{slug}");
        let expected_anchor = format!("#lindo-go-{slug}");
        if key == expected_url || key == expected_anchor {
            return Some(expected_url);
        }
    }
    None
}

#[derive(Debug)]
struct ParsedBasicUri<'a> {
    scheme: String,
    host: String,
    port: Option<u16>,
    raw_path: &'a str,
    decoded_path: String,
    raw_query: &'a str,
    raw_fragment: &'a str,
}

fn percent_decode_utf8(input: &str) -> Option<String> {
    let bytes = input.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0usize;
    while i < bytes.len() {
        match bytes[i] {
            b'%' => {
                if i + 2 >= bytes.len() {
                    return None;
                }
                let h1 = (bytes[i + 1] as char).to_digit(16)?;
                let h2 = (bytes[i + 2] as char).to_digit(16)?;
                out.push(((h1 << 4) | h2) as u8);
                i += 3;
            }
            b => {
                out.push(b);
                i += 1;
            }
        }
    }
    String::from_utf8(out).ok()
}

fn contains_rfc2396_illegal_char(s: &str) -> bool {
    s.bytes().any(|b| {
        matches!(
            b,
            b'"' | b'<' | b'>' | b'`' | b'{' | b'}' | b'|' | b'^' | b'[' | b']' | b'\\'
        )
    })
}

fn parse_basic_uri(raw: &str) -> Option<ParsedBasicUri<'_>> {
    let scheme_sep = raw.find("://")?;
    if scheme_sep == 0 {
        return None;
    }
    let scheme_raw = &raw[..scheme_sep];
    let mut scheme_chars = scheme_raw.chars();
    if !scheme_chars.next()?.is_ascii_alphabetic() {
        return None;
    }
    if !scheme_chars.all(|c| c.is_ascii_alphanumeric() || matches!(c, '+' | '.' | '-')) {
        return None;
    }
    let scheme = scheme_raw.to_ascii_lowercase();

    let mut rest = &raw[scheme_sep + 3..];
    let raw_fragment = if let Some(hash_idx) = rest.find('#') {
        let f = &rest[hash_idx + 1..];
        rest = &rest[..hash_idx];
        f
    } else {
        ""
    };
    let raw_query = if let Some(q_idx) = rest.find('?') {
        let q = &rest[q_idx + 1..];
        rest = &rest[..q_idx];
        q
    } else {
        ""
    };

    if rest.contains('\\')
        || contains_rfc2396_illegal_char(raw_query)
        || contains_rfc2396_illegal_char(raw_fragment)
    {
        return None;
    }

    let (authority, raw_path) = if let Some(slash_idx) = rest.find('/') {
        (&rest[..slash_idx], &rest[slash_idx..])
    } else {
        (rest, "")
    };

    if authority.is_empty() || authority.contains('@') || contains_rfc2396_illegal_char(raw_path) {
        return None;
    }

    let (host_raw, port) = if let Some(colon_idx) = authority.rfind(':') {
        if !authority.ends_with(']') {
            let port_str = &authority[colon_idx + 1..];
            if port_str.is_empty() || !port_str.bytes().all(|b| b.is_ascii_digit()) {
                return None;
            }
            let parsed_port: u16 = port_str.parse().ok()?;
            if parsed_port == 0 {
                return None;
            }
            (&authority[..colon_idx], Some(parsed_port))
        } else {
            (authority, None)
        }
    } else {
        (authority, None)
    };

    if host_raw.is_empty() {
        return None;
    }
    let is_ipv6_literal = host_raw.starts_with('[') && host_raw.ends_with(']');
    if !is_ipv6_literal && contains_rfc2396_illegal_char(host_raw) {
        return None;
    }
    let decoded_path = if raw_path.is_empty() {
        String::new()
    } else {
        percent_decode_utf8(raw_path)?
    };

    Some(ParsedBasicUri {
        scheme,
        host: host_raw.to_ascii_lowercase(),
        port,
        raw_path,
        decoded_path,
        raw_query,
        raw_fragment,
    })
}

fn has_web_one_query_param(raw_query: &str) -> bool {
    if raw_query.trim().is_empty() {
        return false;
    }
    raw_query.split('&').any(|pair| {
        let clean = pair.trim();
        if clean.eq_ignore_ascii_case("web=1") {
            return true;
        }
        clean
            .split_once('=')
            .is_some_and(|(k, v)| k.eq_ignore_ascii_case("web") && v.eq_ignore_ascii_case("1"))
    })
}

fn matches_path_segment_prefix(lower_path: &str, prefix: &str) -> bool {
    if !lower_path.starts_with(prefix) {
        return false;
    }
    if lower_path.len() == prefix.len() {
        return true;
    }
    lower_path.as_bytes().get(prefix.len()) == Some(&b'/')
}

fn has_non_empty_tail(path: &str, prefix: &str) -> bool {
    let Some(head) = path.get(..prefix.len()) else {
        return false;
    };
    if !head.eq_ignore_ascii_case(prefix) {
        return false;
    }
    path.get(prefix.len()..)
        .is_some_and(|tail| !tail.trim_matches('/').is_empty())
}

fn is_allowed_https_content_path(raw_path: &str, decoded_path: &str) -> bool {
    if raw_path.is_empty() || !raw_path.starts_with('/') {
        return false;
    }
    if raw_path.starts_with("//") || raw_path.contains("//") {
        return false;
    }
    if decoded_path.contains('\\')
        || decoded_path.split('/').any(|seg| seg == ".." || seg == ".")
    {
        return false;
    }

    let lower_decoded = decoded_path.to_ascii_lowercase();
    let lower_raw = raw_path.to_ascii_lowercase();
    for &blocked in BLOCKED_DEEP_LINK_PREFIXES {
        if matches_path_segment_prefix(&lower_decoded, blocked)
            || matches_path_segment_prefix(&lower_raw, blocked)
        {
            return false;
        }
    }

    for prefix in ["/t/", "/p/", "/c/", "/tag/", "/tags/", "/u/"] {
        if has_non_empty_tail(raw_path, prefix) && has_non_empty_tail(decoded_path, prefix) {
            return true;
        }
    }

    matches_path_segment_prefix(&lower_raw, "/badges")
        && matches_path_segment_prefix(&lower_decoded, "/badges")
}

fn build_normalized_https_url(raw_path: &str, raw_query: &str, raw_fragment: &str) -> String {
    let mut out = String::with_capacity(16 + raw_path.len() + raw_query.len() + raw_fragment.len());
    out.push_str("https://linux.do");
    out.push_str(raw_path);
    if !raw_query.trim().is_empty() {
        out.push('?');
        out.push_str(raw_query);
    }
    if !raw_fragment.trim().is_empty() {
        out.push('#');
        out.push_str(raw_fragment);
    }
    out
}

fn is_safe_feature_slug(slug: &str) -> bool {
    !slug.is_empty()
        && slug.len() <= 48
        && slug
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')
}

fn is_shared_url_terminator(c: char) -> bool {
    c.is_whitespace()
        || matches!(
            c,
            '"' | '\''
                | '`'
                | '<'
                | '>'
                | '（'
                | '）'
                | '【'
                | '】'
                | '《'
                | '》'
                | '「'
                | '」'
                | '『'
                | '』'
                | '“'
                | '”'
                | '‘'
                | '’'
                | '、'
                | '，'
                | '。'
                | '！'
                | '？'
                | '；'
                | '：'
        )
}

fn is_leading_wrapper_char(c: char) -> bool {
    matches!(
        c,
        '"' | '\''
            | '`'
            | '<'
            | '('
            | '['
            | '{'
            | '（'
            | '【'
            | '《'
            | '「'
            | '『'
            | '“'
            | '‘'
    )
}

fn is_trailing_wrapper_char(c: char) -> bool {
    matches!(
        c,
        '"' | '\''
            | '`'
            | '>'
            | ')'
            | ']'
            | '}'
            | '）'
            | '】'
            | '》'
            | '」'
            | '』'
            | '”'
            | '’'
            | '，'
            | '。'
            | '、'
            | '！'
            | '？'
            | '；'
            | '：'
            | ','
            | '.'
            | '!'
            | '?'
            | ';'
            | ':'
    )
}

/// Safely extracts the first allow-listed LINUX DO content link from `Intent.ACTION_SEND` plain text
/// (aligned 1:1 with `v1.1.73` `AndroidDeepLinkPolicy.extractFirstSharedInAppRouteUrl`).
pub fn extract_first_shared_in_app_route_url(shared_text: Option<&str>) -> Option<String> {
    let raw = shared_text?;
    let bounded_owned: String = raw.chars().take(8192).collect();
    let bounded = bounded_owned.trim();
    if bounded.is_empty() {
        return None;
    }
    let bytes = bounded.as_bytes();
    let mut i = 0usize;
    while i < bytes.len() {
        let rest_slice = &bounded[i..];
        let matched_prefix_len = if rest_slice.len() >= 8
            && rest_slice.is_char_boundary(8)
            && rest_slice[..8].eq_ignore_ascii_case("https://")
        {
            8
        } else if rest_slice.len() >= 11
            && rest_slice.is_char_boundary(11)
            && rest_slice[..11].eq_ignore_ascii_case("lindo://go/")
        {
            11
        } else {
            let step = rest_slice.chars().next().map_or(1, char::len_utf8);
            i += step;
            continue;
        };

        let tail = &rest_slice[matched_prefix_len..];
        let mut end_rel = tail.len();
        for (idx, ch) in tail.char_indices() {
            if is_shared_url_terminator(ch) {
                end_rel = idx;
                break;
            }
        }
        let match_len = matched_prefix_len + end_rel;
        if end_rel > 0 {
            let mut candidate = rest_slice[..match_len].trim_start_matches(is_leading_wrapper_char);
            while !candidate.is_empty() {
                if let Some(valid) = extract_in_app_route_url(Some(candidate)) {
                    return Some(valid);
                }
                let Some(last) = candidate.chars().next_back() else {
                    break;
                };
                if !is_trailing_wrapper_char(last) {
                    break;
                }
                let next_len = candidate.len() - last.len_utf8();
                candidate = &candidate[..next_len];
            }
        }
        i += match_len.max(1);
    }
    None
}

pub fn extract_in_app_route_url(raw_uri: Option<&str>) -> Option<String> {
    let trimmed = raw_uri.unwrap_or("").trim();
    if trimmed.is_empty() || trimmed.encode_utf16().count() > 2048 {
        return None;
    }
    if trimmed
        .chars()
        .any(|c| (c as u32) < 32 || (c as u32) == 127 || c.is_whitespace())
    {
        return None;
    }

    let uri = parse_basic_uri(trimmed)?;
    if has_web_one_query_param(uri.raw_query) || uri.raw_fragment.eq_ignore_ascii_case("lindo-verify")
    {
        return None;
    }

    if uri.scheme == "lindo" {
        if uri.host != "go" || uri.port.is_some() {
            return None;
        }
        if is_allowed_https_content_path(uri.raw_path, &uri.decoded_path) {
            return Some(build_normalized_https_url(
                uri.raw_path,
                uri.raw_query,
                uri.raw_fragment,
            ));
        }
        let slug = uri.raw_path.trim_matches('/');
        let feature_candidate = format!("lindo://go/{slug}");
        if let Some(resolved) = resolve_feature_url(&feature_candidate) {
            return Some(resolved);
        }
        if is_safe_feature_slug(slug) {
            return Some(format!("lindo://go/{slug}"));
        }
        return None;
    }

    if uri.scheme != "https" {
        return None;
    }
    if uri.host != "linux.do" && uri.host != "www.linux.do" {
        return None;
    }
    if !matches!(uri.port, None | Some(443)) {
        return None;
    }
    if !is_allowed_https_content_path(uri.raw_path, &uri.decoded_path) {
        return None;
    }

    Some(build_normalized_https_url(
        uri.raw_path,
        uri.raw_query,
        uri.raw_fragment,
    ))
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CoordinatorPairOutput {
    pub channel_id: i32,
    pub message_id: i64,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn chat_read_coordinator_isolates_owners_caps_entries_and_roundtrips_v1_ledger() {
        let mut coord = ChatReadCoordinatorState::default();
        assert!(!coord.ensure_owner(Some("  Alice ")));
        let (ack1, persist1) = coord.acknowledge_local_read(Some("Alice"), 31, 5001);
        assert!(ack1 && persist1);
        let (ack2, persist2) = coord.acknowledge_local_read(Some("alice"), 32, 6001);
        assert!(ack2 && persist2);

        let exported = coord.export();
        assert_eq!(exported, "v1|alice|31:5001,32:6001||31:5001,32:6001");

        let mut restored = ChatReadCoordinatorState::default();
        restored.restore(Some(&exported));
        assert_eq!(
            restored.snapshot_pending_reads(Some("alice")),
            vec![(31, 5001), (32, 6001)]
        );
        assert_eq!(restored.snapshot_pending_reads(Some("bob")), Vec::new());

        // Channel snapshot clearing main unread marks confirmed and drops pending
        assert!(restored.reconcile_channel_snapshot(
            Some("alice"),
            &[ChatChannelSnapshotInput {
                id: 31,
                unread: 0,
                thread_unread: 0,
                last_id: Some(5001),
                member_read: Some(5000),
            }]
        ));
        assert_eq!(restored.snapshot_pending_reads(Some("alice")), vec![(32, 6001)]);
        assert_eq!(
            restored.snapshot_server_confirmed_through(Some("alice")),
            vec![(31, 5001)]
        );

        // Switching owner clears prior owner ledgers cleanly
        assert!(restored.ensure_owner(Some("bob")));
        assert_eq!(restored.export(), "");
        assert!(restored.snapshot_local_read_through(Some("bob")).is_empty());

        // Capacity bound preserves insertion order and drops oldest
        let mut bounded = ChatReadCoordinatorState::default();
        for ch in 1..=(CHAT_MAX_PENDING_CHANNELS as i32 + 10) {
            bounded.acknowledge_local_read(Some("cap"), ch, ch as i64 * 10);
        }
        let pend = bounded.snapshot_pending_reads(Some("cap"));
        assert_eq!(pend.len(), CHAT_MAX_PENDING_CHANNELS);
        assert_eq!(pend.first().copied(), Some((11, 110)));
        assert_eq!(pend.last().copied(), Some((90, 900)));
    }

    #[test]
    fn notification_read_coordinator_guards_non_authoritative_cache_and_page_zero_exact_unread() {
        let mut coord = NotificationReadCoordinatorState::default();
        assert!(!coord.ensure_owner(Some("Jedilus")));
        let (added1, p1) = coord.acknowledge_single_read(901, true);
        let (added2, p2) = coord.acknowledge_single_read(902, true);
        assert!(added1 && p1 && added2 && p2);
        assert_eq!(coord.adjust_external_server_unread_count(2), 0);
        assert_eq!(coord.adjust_external_server_unread_count(3), 1);

        // Non-authoritative local cache pass MUST NOT delete pending IDs even when read=true
        let (flags_cache, changed_cache) = coord.overlay_notifications(
            &[
                NotificationOverlayItemInput {
                    id: 901,
                    notification_type: 2,
                    read: true,
                    topic_id: 10,
                    post_number: 3,
                    count: 1,
                    confirmed_topic_floor: 0,
                },
                NotificationOverlayItemInput {
                    id: 902,
                    notification_type: 2,
                    read: false,
                    topic_id: 11,
                    post_number: 4,
                    count: 1,
                    confirmed_topic_floor: 0,
                },
            ],
            false,
            false,
            60,
        );
        assert_eq!(flags_cache, vec![true, true]);
        assert!(!changed_cache);
        assert_eq!(coord.snapshot_pending_ids(), vec![901, 902]);

        // Topic floor auto-read marks unread notification read and queues pending mark-read
        let (flags_floor, changed_floor) = coord.overlay_notifications(
            &[NotificationOverlayItemInput {
                id: 903,
                notification_type: 2,
                read: false,
                topic_id: 50,
                post_number: 8,
                count: 1,
                confirmed_topic_floor: 9,
            }],
            true,
            false,
            60,
        );
        assert_eq!(flags_floor, vec![true]);
        assert!(changed_floor);
        assert_eq!(coord.snapshot_pending_ids(), vec![901, 902, 903]);

        // Export & restore v1 5-part and legacy 4-part formats
        let exported = coord.export();
        let mut restored = NotificationReadCoordinatorState::default();
        restored.restore(Some(&exported));
        assert_eq!(restored.snapshot_pending_ids(), vec![901, 902, 903]);
        assert!(restored.is_locally_read(903));

        restored.restore(Some("v1|jedilus|10,11|12"));
        assert_eq!(restored.snapshot_pending_ids(), vec![12]);
        assert!(restored.is_locally_read(12));
        assert_eq!(restored.adjust_external_server_unread_count(5), 4);

        // Page-0 < 60 exact unread calculation
        assert_eq!(
            NotificationReadCoordinatorState::resolve_authoritative_unread_count(&[false, true], 18, 60),
            1
        );
        // v1.1.73: PM notifications are excluded from regular notification unread count
        assert_eq!(
            NotificationReadCoordinatorState::resolve_authoritative_unread_count_with_pm(
                &[false, false, true],
                &[true, false, false],
                18,
                60
            ),
            1
        );
        assert!(NotificationReadCoordinatorState::is_auto_readable_by_topic_floor(10, 2, 1, 7));
        let full_unread_page = vec![false; 60];
        assert_eq!(
            NotificationReadCoordinatorState::resolve_authoritative_unread_count(
                &full_unread_page,
                75,
                60
            ),
            75
        );
        let full_page_all_pm_plus_one_read = {
            let mut reads = vec![false; 60];
            reads[59] = true;
            reads
        };
        let pm_flags = vec![true; 60];
        assert_eq!(
            NotificationReadCoordinatorState::resolve_authoritative_unread_count_with_pm(
                &full_page_all_pm_plus_one_read,
                &pm_flags,
                12,
                60
            ),
            0
        );
    }

    #[test]
    fn deep_link_policy_matches_android_allow_and_reject_rules() {
        assert_eq!(
            extract_in_app_route_url(Some("https://linux.do/t/topic-slug/12345/18")),
            Some("https://linux.do/t/topic-slug/12345/18".to_string())
        );
        assert_eq!(
            extract_in_app_route_url(Some("https://www.linux.do/t/12345?u=neo")),
            Some("https://linux.do/t/12345?u=neo".to_string())
        );
        assert_eq!(
            extract_in_app_route_url(Some("https://www.linux.do/tags/c/develop/4/rust")),
            Some("https://linux.do/tags/c/develop/4/rust".to_string())
        );
        assert_eq!(
            extract_in_app_route_url(Some("https://linux.do/badges")),
            Some("https://linux.do/badges".to_string())
        );
        assert_eq!(
            extract_in_app_route_url(Some("lindo://go/connect")),
            Some("lindo://go/connect".to_string())
        );
        assert_eq!(
            extract_in_app_route_url(Some("lindo://go/t/5566")),
            Some("https://linux.do/t/5566".to_string())
        );

        for blocked in [
            "https://linux.do/user-api-key/new?client_id=abc",
            "https://linux.do/login",
            "https://linux.do/session/sso",
            "https://linux.do/challenge",
            "https://linux.do/t/topic/12345?web=1",
            "https://linux.do/t/topic/12345?u=neo&web=1",
            "https://linux.do/t/topic/12345#lindo-verify",
            "https://linux.do/",
            "https://linux.do/t/..%2Fuser-api-key/new",
            "http://linux.do/t/12345",
            "https://connect.linux.do/t/12345",
            "https://evil-linux.do/t/12345",
            "https://example.com/t/12345",
            "lindo://auth_redirect?payload=xyz",
            "discourse://auth_redirect?payload=xyz",
        ] {
            assert_eq!(
                extract_in_app_route_url(Some(blocked)),
                None,
                "expected deep link to be rejected: {blocked}"
            );
        }

        assert_eq!(
            resolve_feature_url("https://lucaslus.github.io/LinDo/go/network/"),
            Some("lindo://go/network".to_string())
        );
        assert_eq!(
            resolve_feature_url("https://linux.do/t/topic/12345/2#lindo-go-beta"),
            Some("lindo://go/beta".to_string())
        );

        assert_eq!(
            extract_first_shared_in_app_route_url(Some(
                "推荐好帖：《Rust 实践》https://linux.do/t/rust/12345/2），快看看！"
            )),
            Some("https://linux.do/t/rust/12345/2".to_string())
        );
        assert_eq!(
            extract_first_shared_in_app_route_url(Some(
                "忽略外链 https://example.com/foo 然后打开 (lindo://go/connect)!"
            )),
            Some("lindo://go/connect".to_string())
        );
        assert_eq!(
            extract_first_shared_in_app_route_url(Some("https://linux.do/login?next=/t/123")),
            None
        );
    }
}
