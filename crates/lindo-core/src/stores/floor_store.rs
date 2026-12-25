// @contract
// Owned state:    TopicLastViewedFloorStoreState (LRU 500 cap)
// Inputs/Events:  record, get, remove, clear, export, restore
// Forbidden:      mutating host disk directly (persistence stays in MonotonicPersistGate)
// Log tag:        [store.floor]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --lib unified_net_guard

use crate::unified_net_guard::*;

#[derive(Debug, Default, Clone)]
pub struct TopicLastViewedFloorStoreState {
    pub(super) entries: Vec<(i32, i32)>,
    pub(super) dirty: bool,
}

impl TopicLastViewedFloorStoreState {
    pub fn record(&mut self, topic_id: i32, floor: i32, touch_on_same: bool) -> bool {
        self.record_with_explicit(topic_id, floor, touch_on_same, true)
    }

    /// Records a viewed floor into the 500-entry LRU.
    ///
    /// LD-225 invariant: passive floor `#1` observations (`floor == 1 && !explicit_top`)
    /// MUST NEVER overwrite an existing `floor > 1` entry or write a passive `1` that
    /// would short-circuit `server_last_read_floor` fallback on next open. Only an explicit
    /// back-to-top user action (`explicit_top == true`) may record floor `1`.
    pub fn record_with_explicit(
        &mut self,
        topic_id: i32,
        floor: i32,
        touch_on_same: bool,
        explicit_top: bool,
    ) -> bool {
        if topic_id <= 0 || floor <= 0 {
            return false;
        }
        if floor <= 1 && !explicit_top {
            return false;
        }
        if let Some(pos) = self.entries.iter().position(|&(tid, _)| tid == topic_id) {
            if self.entries[pos].1 == floor {
                if touch_on_same && pos + 1 != self.entries.len() {
                    // Match v1.1.76 LinkedHashMap(accessOrder = true): reading/revisiting the same
                    // floor promotes the entry to MRU in memory WITHOUT setting `dirty = true`
                    // (avoiding redundant disk writes while keeping revisited topics from eviction).
                    let item = self.entries.remove(pos);
                    self.entries.push(item);
                }
                return false;
            }
            self.entries.remove(pos);
        }
        self.entries.push((topic_id, floor));
        while self.entries.len() > FLOOR_STORE_MAX_ENTRIES {
            self.entries.remove(0);
        }
        self.dirty = true;
        true
    }

    /// One-time lossless migration from legacy external storage (e.g. Desktop localStorage).
    /// Existing Rust entries are treated as newer and preserved over legacy values.
    pub fn merge_legacy_encoded(&mut self, legacy_encoded: Option<&str>) -> bool {
        let raw = legacy_encoded.unwrap_or("").trim();
        if raw.is_empty() {
            return false;
        }
        let mut legacy = TopicLastViewedFloorStoreState::default();
        legacy.restore(Some(raw));
        if legacy.entries.is_empty() {
            return false;
        }
        let existing = std::mem::take(&mut self.entries);
        let mut added = false;
        for (tid, floor) in legacy.entries {
            if floor > 1 && !existing.iter().any(|&(etid, _)| etid == tid) {
                self.entries.push((tid, floor));
                added = true;
            }
        }
        for pair in existing {
            self.entries.push(pair);
        }
        while self.entries.len() > FLOOR_STORE_MAX_ENTRIES {
            self.entries.remove(0);
        }
        if added {
            self.dirty = true;
        }
        added
    }

    pub fn get(&mut self, topic_id: i32) -> Option<i32> {
        if topic_id <= 0 {
            return None;
        }
        let pos = self.entries.iter().position(|&(tid, _)| tid == topic_id)?;
        let item = self.entries.remove(pos);
        let floor = item.1;
        self.entries.push(item);
        Some(floor)
    }

    pub fn remove(&mut self, topic_id: i32, persist_now: bool) -> (bool, Option<String>) {
        if topic_id <= 0 {
            return (false, None);
        }
        let Some(pos) = self.entries.iter().position(|&(tid, _)| tid == topic_id) else {
            return (false, None);
        };
        self.entries.remove(pos);
        self.dirty = true;
        if persist_now {
            self.dirty = false;
            (true, Some(self.export()))
        } else {
            (true, None)
        }
    }

    pub fn clear(&mut self, persist: bool) -> Option<String> {
        let had = !self.entries.is_empty() || self.dirty;
        self.entries.clear();
        self.dirty = false;
        if persist && had {
            Some(String::new())
        } else {
            None
        }
    }

    pub fn export(&self) -> String {
        self.entries
            .iter()
            .filter(|&&(tid, floor)| tid > 0 && floor > 0)
            .map(|&(tid, floor)| format!("{tid}:{floor}"))
            .collect::<Vec<_>>()
            .join(",")
    }

    pub fn restore(&mut self, encoded: Option<&str>) {
        self.entries.clear();
        self.dirty = false;
        let raw = encoded.unwrap_or("").trim();
        if raw.is_empty() {
            return;
        }
        for token in raw.split(',') {
            let trimmed = token.trim();
            let Some((tid_s, floor_s)) = trimmed.split_once(':') else {
                continue;
            };
            let Ok(tid) = tid_s.trim().parse::<i32>() else {
                continue;
            };
            let Ok(floor) = floor_s.trim().parse::<i32>() else {
                continue;
            };
            if tid <= 0 || floor <= 0 {
                continue;
            }
            if let Some(pos) = self.entries.iter().position(|&(t, _)| t == tid) {
                self.entries.remove(pos);
            }
            self.entries.push((tid, floor));
            while self.entries.len() > FLOOR_STORE_MAX_ENTRIES {
                self.entries.remove(0);
            }
        }
    }

    pub fn flush_pending_persist(&mut self) -> Option<String> {
        if !self.dirty {
            return None;
        }
        self.dirty = false;
        Some(self.export())
    }
}

pub(super) fn clamp_resume_floor(floor: i32, highest_post_number: i32) -> Option<i32> {
    let clamped = if highest_post_number > 1 {
        floor.clamp(1, highest_post_number)
    } else {
        floor.max(1)
    };
    (clamped > 1).then_some(clamped)
}

#[allow(clippy::too_many_arguments)]
pub fn resolve_topic_open_floor(
    explicit_target_floor: Option<i32>,
    is_manual_retry: bool,
    bypass_cache: bool,
    open_tab_floor: Option<i32>,
    remember_reading_floor: bool,
    local_last_viewed_floor: Option<i32>,
    server_last_read_floor: Option<i32>,
    highest_post_number: i32,
) -> (Option<i32>, bool) {
    if let Some(explicit) = explicit_target_floor.filter(|&f| f > 0) {
        return (Some(explicit), false);
    }
    if is_manual_retry || bypass_cache {
        return (None, false);
    }
    if let Some(tab_floor) = open_tab_floor.filter(|&f| f > 1) {
        return (clamp_resume_floor(tab_floor, highest_post_number), false);
    }
    if !remember_reading_floor {
        return (None, false);
    }
    if let Some(local_floor) = local_last_viewed_floor {
        if local_floor <= 1 {
            return (None, false);
        }
        let target = clamp_resume_floor(local_floor, highest_post_number);
        return (target, target.is_some());
    }
    if let Some(server_floor) = server_last_read_floor.filter(|&f| f > 1) {
        let target = clamp_resume_floor(server_floor, highest_post_number);
        return (target, target.is_some());
    }
    (None, false)
}

