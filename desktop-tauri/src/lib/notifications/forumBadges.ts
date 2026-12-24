// @contract
// Owned state:    forum (ForumUnread badge store), badgeListeners
// Inputs/Events:  getForumBadges, subscribeForumBadges, publishForumBadges, resetForumUnread
// Forbidden:      importing sibling API domain modules (topics/notifications/chat)
// Log tag:        [desktop.unread]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/notificationUnreadSync.test.ts

import { setUnreadBadgeInRust } from "../bootstrap";
import { recordDiagBreadcrumb } from "../diagnostics";
import { ForumUnread } from "../messageUnread";

const badgeListeners = new Set<() => void>();
let pendingMarkReadCountProvider: () => number = () => 0;

export let forum = new ForumUnread();

export const getForumBadges = () => forum.badges;

export function setPendingMarkReadCountProvider(provider: () => number): void {
  pendingMarkReadCountProvider = provider;
}

export function subscribeForumBadges(listener: () => void): () => void {
  badgeListeners.add(listener);
  return () => {
    badgeListeners.delete(listener);
  };
}

export function publishForumBadges(source: string, persist = true): void {
  const { notifications, privateMessages } = forum.badges;
  recordDiagBreadcrumb(
    "Unread",
    `source=${source} notifications=${notifications} pm=${privateMessages} pending=${pendingMarkReadCountProvider()}`
  );
  for (const listener of badgeListeners) {
    try {
      listener();
    } catch {
      // isolate subscriber errors so unread badge propagation never breaks sibling listeners
    }
  }
  if (persist) void setUnreadBadgeInRust(notifications + privateMessages).catch(() => {});
}

export function resetForumUnread(): void {
  forum = new ForumUnread();
}
