// @contract
// Owned state:    per-mount user preferences, read floors, local drafts, pinned topics, system dark preference
// Inputs/Events:  consumed by App.tsx root assembly
// Forbidden:      module-level mutable singletons (keeps Vitest renders isolated)
// Log tag:        [desktop.preferences_store]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/pinnedTopicsPersistence.test.ts

import { useState } from "react";
import { DEFAULT_PREFS } from "./appStateDefaults";
import type { LocalDraftRecord, PinnedTopicRecord, UserPreferences } from "../lib/types";

export function usePreferencesStore() {
  const [preferences, setPreferences] = useState<UserPreferences>(DEFAULT_PREFS);
  const [readFloors, setReadFloors] = useState<Record<string, number>>({});
  const [drafts, setDrafts] = useState<Record<string, LocalDraftRecord>>({});
  const [pinnedTopics, setPinnedTopics] = useState<PinnedTopicRecord[]>([]);
  const [systemPrefersDark, setSystemPrefersDark] = useState(() =>
    typeof window !== "undefined" && window.matchMedia
      ? window.matchMedia("(prefers-color-scheme: dark)").matches
      : true
  );

  return {
    preferences,
    setPreferences,
    readFloors,
    setReadFloors,
    drafts,
    setDrafts,
    pinnedTopics,
    setPinnedTopics,
    systemPrefersDark,
    setSystemPrefersDark,
  };
}
