// @contract
// Owned state:    per-mount feed/tab/reader imperative signal counters (centralizes 14 *Seq counters into one hook)
// Inputs/Events:  explicit semantic action dispatchers (requestNotifRefresh, requestTargetJump, etc.)
// Forbidden:      module-level mutable singletons (keeps Vitest renders isolated)
// Log tag:        [desktop.feed_signals]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/feedResume.test.ts

import { useCallback, useState } from "react";

export interface DeletedDraftEvent {
  seq: number;
  key: string;
  draftKey?: string;
}

export interface FeedUiSignals {
  notifRefreshSeq: number;
  messagesTabTapSeq: number;
  discoverManualRefreshSeq: number;
  messageJumpSeq: number;
  messagesManualRefreshSeq: number;
  targetJumpSeq: number;
  filterSettledSeq: number;
  msgJumpSeq: number;
  msgFilterSettledSeq: number;
  pmRefreshSeq: number;
  profileResetSeq: number;
  profileWorkbenchActivitySeq: number;
  profileDeletedDraftEvent: DeletedDraftEvent | null;
  homeFeedScrollToTopSeq: number;
}

const INITIAL_SIGNALS: FeedUiSignals = {
  notifRefreshSeq: 0,
  messagesTabTapSeq: 0,
  discoverManualRefreshSeq: 0,
  messageJumpSeq: 0,
  messagesManualRefreshSeq: 0,
  targetJumpSeq: 0,
  filterSettledSeq: 0,
  msgJumpSeq: 0,
  msgFilterSettledSeq: 0,
  pmRefreshSeq: 0,
  profileResetSeq: 0,
  profileWorkbenchActivitySeq: 0,
  profileDeletedDraftEvent: null,
  homeFeedScrollToTopSeq: 0,
};

export function useFeedUiSignals() {
  const [signals, setSignals] = useState<FeedUiSignals>(INITIAL_SIGNALS);

  const requestNotifRefresh = useCallback(
    () => setSignals((s) => ({ ...s, notifRefreshSeq: s.notifRefreshSeq + 1 })),
    []
  );
  const requestMessagesTabTap = useCallback(
    () => setSignals((s) => ({ ...s, messagesTabTapSeq: s.messagesTabTapSeq + 1 })),
    []
  );
  const requestDiscoverManualRefresh = useCallback(
    () =>
      setSignals((s) => ({
        ...s,
        discoverManualRefreshSeq: s.discoverManualRefreshSeq + 1,
      })),
    []
  );
  const requestMessageJump = useCallback(
    () => setSignals((s) => ({ ...s, messageJumpSeq: s.messageJumpSeq + 1 })),
    []
  );
  const requestMessagesManualRefresh = useCallback(
    () =>
      setSignals((s) => ({
        ...s,
        messagesManualRefreshSeq: s.messagesManualRefreshSeq + 1,
      })),
    []
  );
  const requestTargetJump = useCallback(
    () => setSignals((s) => ({ ...s, targetJumpSeq: s.targetJumpSeq + 1 })),
    []
  );
  const requestFilterSettled = useCallback(
    () => setSignals((s) => ({ ...s, filterSettledSeq: s.filterSettledSeq + 1 })),
    []
  );
  const requestMsgJump = useCallback(
    () => setSignals((s) => ({ ...s, msgJumpSeq: s.msgJumpSeq + 1 })),
    []
  );
  const requestMsgFilterSettled = useCallback(
    () => setSignals((s) => ({ ...s, msgFilterSettledSeq: s.msgFilterSettledSeq + 1 })),
    []
  );
  const requestPmRefresh = useCallback(
    () => setSignals((s) => ({ ...s, pmRefreshSeq: s.pmRefreshSeq + 1 })),
    []
  );
  const requestProfileReset = useCallback(
    () => setSignals((s) => ({ ...s, profileResetSeq: s.profileResetSeq + 1 })),
    []
  );
  const requestProfileWorkbenchActivity = useCallback(
    () =>
      setSignals((s) => ({
        ...s,
        profileWorkbenchActivitySeq: s.profileWorkbenchActivitySeq + 1,
      })),
    []
  );
  const markDraftDeleted = useCallback(
    (key: string, draftKey?: string) =>
      setSignals((s) => ({
        ...s,
        profileDeletedDraftEvent: {
          seq: (s.profileDeletedDraftEvent?.seq ?? 0) + 1,
          key,
          draftKey,
        },
      })),
    []
  );
  const requestHomeFeedScrollToTop = useCallback(
    () => setSignals((s) => ({ ...s, homeFeedScrollToTopSeq: s.homeFeedScrollToTopSeq + 1 })),
    []
  );

  return {
    signals,
    requestNotifRefresh,
    requestMessagesTabTap,
    requestDiscoverManualRefresh,
    requestMessageJump,
    requestMessagesManualRefresh,
    requestTargetJump,
    requestFilterSettled,
    requestMsgJump,
    requestMsgFilterSettled,
    requestPmRefresh,
    requestProfileReset,
    requestProfileWorkbenchActivity,
    markDraftDeleted,
    requestHomeFeedScrollToTop,
  };
}
