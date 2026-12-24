// @contract
// Owned state:    none (bounded ordered map/set value types)
// Inputs/Events:  BoundedOrderedMap, BoundedOrderedSet operations
// Forbidden:      global mutable state, network I/O
// Log tag:        [coordinators.bounded_collections]
// Targeted test:  cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --lib coordinators

use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet, VecDeque};


#[derive(Debug, Default)]
pub(super) struct BoundedOrderedMap {
    entries: VecDeque<(i32, i64)>,
}

impl BoundedOrderedMap {
    pub(super) fn get(&self, key: i32) -> Option<i64> {
        self.entries
            .iter()
            .rev()
            .find_map(|&(k, v)| (k == key).then_some(v))
    }

    pub(super) fn is_empty(&self) -> bool {
        self.entries.is_empty()
    }

    pub(super) fn clear(&mut self) {
        self.entries.clear();
    }

    pub(super) fn remove(&mut self, key: i32) -> Option<i64> {
        if let Some(pos) = self.entries.iter().position(|&(k, _)| k == key) {
            self.entries.remove(pos).map(|(_, v)| v)
        } else {
            None
        }
    }

    pub(super) fn put_bounded(&mut self, key: i32, value: i64, max_entries: usize) {
        self.remove(key);
        self.entries.push_back((key, value));
        while self.entries.len() > max_entries {
            self.entries.pop_front();
        }
    }

    pub(super) fn iter(&self) -> impl Iterator<Item = &(i32, i64)> {
        self.entries.iter()
    }

    pub(super) fn encode(&self, cap: usize) -> String {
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
pub(super) struct BoundedOrderedSet {
    items: VecDeque<i32>,
    lookup: HashSet<i32>,
}

impl BoundedOrderedSet {
    pub(super) fn contains(&self, id: i32) -> bool {
        self.lookup.contains(&id)
    }

    pub(super) fn is_empty(&self) -> bool {
        self.items.is_empty()
    }

    pub(super) fn len(&self) -> usize {
        self.items.len()
    }

    pub(super) fn clear(&mut self) {
        self.items.clear();
        self.lookup.clear();
    }

    pub(super) fn remove(&mut self, id: i32) -> bool {
        if !self.lookup.remove(&id) {
            return false;
        }
        if let Some(pos) = self.items.iter().position(|&v| v == id) {
            self.items.remove(pos);
        }
        true
    }

    pub(super) fn add_bounded(&mut self, id: i32, max_entries: usize) -> bool {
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

    pub(super) fn retain<F>(&mut self, mut predicate: F)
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

    pub(super) fn to_vec(&self) -> Vec<i32> {
        self.items.iter().copied().collect()
    }

    pub(super) fn encode(&self, cap: usize) -> String {
        let skip = self.items.len().saturating_sub(cap);
        self.items
            .iter()
            .skip(skip)
            .map(i32::to_string)
            .collect::<Vec<_>>()
            .join(",")
    }
}

