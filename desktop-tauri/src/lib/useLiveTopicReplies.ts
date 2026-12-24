import { useEffect, useMemo, useRef, useState } from "react";
import { fetchNewTopicReplies } from "./topics/api";
import { SiteError } from "./session/desktopSessionContext";
import { discourseMessageBus } from "./messageBus";
import { liveTailFloor, mergeLiveReplies, newLiveReplies } from "./topicTailRefresh";
import type { GrantedBadge, TopicDetailModel } from "./types";

const quietInterval = 60_000;
const activeInterval = 30_000;
const pageVisible = () => !document.hidden && navigator.onLine !== false;

interface Reader {
  detail: TopicDetailModel | null;
  badges: Map<number, GrantedBadge[]>;
  atTail: (floor: number) => boolean;
  update?: (apply: (previous: TopicDetailModel) => TopicDetailModel) => void;
}

export function useLiveTopicReplies(
  topicId: number | undefined, account: number, enabled: boolean, reader: Reader
) {
  const latest = useRef(reader);
  latest.current = reader;
  const session = useMemo(() => ({
    checked: Date.now(), retryAt: 0, failures: 0, inFlight: false, activeUntil: 0,
  }), [topicId, account]);
  const [notice, setNotice] = useState<{ session: typeof session; first: number; count: number }>();
  const [visible, setVisible] = useState(pageVisible);
  useEffect(() => {
    const change = () => setVisible(pageVisible());
    document.addEventListener("visibilitychange", change);
    window.addEventListener("online", change);
    window.addEventListener("offline", change);
    return () => {
      document.removeEventListener("visibilitychange", change);
      window.removeEventListener("online", change);
      window.removeEventListener("offline", change);
    };
  }, []);

  useEffect(() => {
    if (!topicId || !enabled || !visible) return;
    let disposed = false;
    let pending = true; // Reconcile once after subscribing with a fresh bus cursor.
    let halted = false;
    let timer: ReturnType<typeof setTimeout>;
    const interval = () => Date.now() < session.activeUntil ? activeInterval : quietInterval;
    const schedule = (ms: number) => {
      clearTimeout(timer);
      if (!disposed && !halted) timer = setTimeout(check, Math.max(ms, session.retryAt - Date.now()));
    };
    const check = async () => {
      if (disposed || !pageVisible() || halted) return;
      if (session.inFlight) { schedule(1500); return; }
      const { detail, badges } = latest.current;
      const after = detail && liveTailFloor(detail);
      if (!detail || detail.id !== topicId || !after || (!pending && !discourseMessageBus.topicFallbackNeeded)) {
        schedule(interval());
        return;
      }
      pending = false;
      session.inFlight = true;
      session.checked = Date.now();
      try {
        const page = await fetchNewTopicReplies(topicId, after, badges, detail.lastReadPostNumber);
        const current = latest.current.detail;
        if (disposed || !pageVisible() || current?.id !== topicId) return;
        const fresh = newLiveReplies(current, page, Math.max(after, liveTailFloor(current)));
        if (fresh.length) {
          const first = fresh[0].postNumber;
          if (!latest.current.atTail(after)) {
            setNotice(old => old?.session === session
              ? { ...old, count: old.count + fresh.length }
              : { session, first, count: fresh.length });
          } else {
            session.activeUntil = Date.now() + 2 * quietInterval;
          }
          latest.current.update?.(prev => prev.id === topicId ? mergeLiveReplies(prev, fresh) : prev);
          pending = true; // A burst may span multiple server pages. Continue at the ordinary cadence.
        }
        session.failures = 0;
        session.retryAt = 0;
      } catch (error) {
        if (disposed) return;
        if (error instanceof SiteError && (error.isVerification || error.isChallenge429 ||
          error.isAuthRequired || [401, 403, 404, 410].includes(error.status))) {
          halted = true;
          return;
        }
        pending = true;
        session.failures += 1;
        const wait = Math.min(300_000, quietInterval * 2 ** Math.min(session.failures - 1, 3));
        session.retryAt = Date.now() + Math.max(wait, error instanceof SiteError ? error.retryAfterMs : 0);
      } finally {
        session.inFlight = false;
        schedule(interval());
      }
    };
    let eventScheduled = false;
    const unsubscribe = discourseMessageBus.subscribe(`/topic/${topicId}`, data => {
      if (data?.type !== "created" || halted) return;
      pending = true;
      if (eventScheduled || session.inFlight) return;
      clearTimeout(timer);
      eventScheduled = true;
      timer = setTimeout(() => {
        eventScheduled = false;
        void check();
      }, Math.max(1000, session.retryAt - Date.now(), session.checked + 4500 - Date.now()));
    });
    const elapsed = Date.now() - session.checked;
    schedule(elapsed >= activeInterval ? 1200 : quietInterval - elapsed);
    return () => { disposed = true; clearTimeout(timer); unsubscribe(); };
  }, [topicId, enabled, visible, session]);

  return { notice: notice?.session === session ? notice : undefined, dismiss: () => setNotice(undefined) };
}
