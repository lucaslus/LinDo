import { beforeEach, describe, expect, it, vi } from "vitest";
import type { NotificationItem } from "../lib/types";

const invokeMock = vi.fn();

vi.mock("@tauri-apps/api/core", () => ({
  invoke: (...args: any[]) => invokeMock(...args),
}));

vi.mock("@tauri-apps/api/window", () => ({
  getCurrentWindow: () => ({}),
}));

import { drainPendingMarkReads, fetchNotificationsPage, getShortCachedUnreadCount, markAllNotificationsRead, markSingleNotificationRead, normalizeNotificationsLoadMoreUrl, recordConfirmedTopicFloorForNotifications, resetNotificationReadState, resolveAuthoritativeUnreadCount } from "../lib/notifications/api";
import { getForumBadges } from "../lib/notifications/forumBadges";
import { saveCloudDraft } from "../lib/drafts/api";
import { SiteError } from "../lib/session/desktopSessionContext";

const fetchNotificationsItems = (nextPageUrl: string | null = null, forceRefresh = false) =>
  fetchNotificationsPage(nextPageUrl, forceRefresh).then((page) => page.items);

function makeNotif(id: number, overrides: Partial<NotificationItem> = {}): NotificationItem {
  return {
    id,
    notificationType: 2,
    read: false,
    createdAt: "2026-11-21T10:00:00Z",
    topicId: 100,
    postNumber: 2,
    title: `Topic ${id}`,
    actorUsername: "tester",
    ...overrides,
  };
}

function makeDtoNotif(
  id: number,
  read = false,
  topicId = 100,
  postNumber = 2,
  extra: Record<string, unknown> = {}
) {
  const notificationType = Number(extra.notificationType ?? 2);
  return {
    id,
    notificationType,
    isPrivateMessage: notificationType === 6 || notificationType === 7,
    read,
    createdAt: "2026-11-21T10:00:00Z",
    topicId,
    postNumber,
    title: `Topic ${id}`,
    primaryActor: "tester",
    actorUsername: "tester",
    count: 0,
    isConsolidatedReplies: false,
    ...extra,
  };
}

function makeDiscourseError(detail: {
  code: string;
  messageZh: string;
  status: number;
  retryable: boolean;
  isChallenge: boolean;
  isUnauthenticated: boolean;
}): string {
  return JSON.stringify(detail);
}

describe("Notification read-state & 60-page sync refactor", () => {
  beforeEach(() => {
    invokeMock.mockReset();
    resetNotificationReadState();
  });

  it("resolves authoritative unread count across <60, mixed 60, and all-unread 60 pages", () => {
    const small = [makeNotif(1, { read: false }), makeNotif(2, { read: true })];
    expect(resolveAuthoritativeUnreadCount(small, 19, 60)).toBe(1);

    const fullMixed = Array.from({ length: 60 }, (_, idx) =>
      makeNotif(idx + 1, { read: idx >= 4 })
    );
    expect(resolveAuthoritativeUnreadCount(fullMixed, 50, 60)).toBe(4);

    const fullUnread = Array.from({ length: 60 }, (_, idx) =>
      makeNotif(idx + 1, { read: false })
    );
    expect(resolveAuthoritativeUnreadCount(fullUnread, 82, 60)).toBe(82);
  });

  it("optimistically marks single read in shortNotifCache, survives 403, and drains once recovered", async () => {
    let allowPut = false;
    let putCalls = 0;
    const serverNotifs = [makeDtoNotif(11, false), makeDtoNotif(12, false)];

    invokeMock.mockImplementation(async (cmd: string, args: any) => {
      if (cmd === "set_unread_badge") return null;
      if (cmd === "discourse_call" && args?.op === "fetch_notifications_page") {
        return {
          items: serverNotifs.map((n) => ({ ...n })),
          nextPageUrl: null,
          avatarWarmups: [],
        };
      }
      if (cmd === "discourse_call" && args?.op === "mark_notifications_read") {
        putCalls += 1;
        if (!allowPut) {
          throw makeDiscourseError({
            code: "challenge",
            messageZh: "需要完成站点安全验证",
            status: 403,
            retryable: true,
            isChallenge: true,
            isUnauthenticated: false,
          });
        }
        serverNotifs[0] = { ...serverNotifs[0], read: true };
        return { ok: true, notificationId: args?.params?.notificationId ?? null };
      }
      return {};
    });

    const initial = await fetchNotificationsItems(null, true);
    expect(initial.map((x) => x.read)).toEqual([false, false]);

    await markSingleNotificationRead(11);
    expect(putCalls).toBe(1);
    expect(getShortCachedUnreadCount()).toBe(1);

    // Opening Messages before the retry reads the optimistic cache, not a server acknowledgement.
    expect((await fetchNotificationsItems())[0].read).toBe(true);
    allowPut = true;
    await drainPendingMarkReads();
    expect(serverNotifs[0].read).toBe(true);

    allowPut = false;
    serverNotifs[0].read = false;
    await markSingleNotificationRead(11);
    // Even if server hasn't persisted yet, forceRefresh still overlays locallyReadNotifIds
    // and drainPendingMarkReads keeps pending id until server 200
    const reloadedWhileBlocked = await fetchNotificationsItems(null, true);
    expect(reloadedWhileBlocked.find((x) => x.id === 11)?.read).toBe(true);
    expect(reloadedWhileBlocked.find((x) => x.id === 12)?.read).toBe(false);

    allowPut = true;
    await drainPendingMarkReads();
    expect(putCalls).toBeGreaterThanOrEqual(2);
    expect(serverNotifs[0].read).toBe(true);
  });

  it("maps confirmed topic read floor to matching cached notifications and preserves across reload", async () => {
    const serverNotifs: any[] = [
      makeDtoNotif(21, false, 500, 6),
      makeDtoNotif(22, false, 500, 12),
      makeDtoNotif(23, false, 500, 2, { notificationType: 5 }),
      makeDtoNotif(24, false, 500, 3, {
        notificationType: 2,
        title: "Topic 24",
        primaryActor: null,
        actorUsername: "",
        count: 3,
        isConsolidatedReplies: true,
      }),
    ];

    invokeMock.mockImplementation(async (cmd: string, args: any) => {
      if (cmd === "set_unread_badge") return null;
      if (cmd === "discourse_call" && args?.op === "fetch_notifications_page") {
        return {
          items: serverNotifs.map((n) => ({ ...n })),
          nextPageUrl: null,
          avatarWarmups: [],
        };
      }
      if (cmd === "discourse_call" && args?.op === "mark_notifications_read") {
        return { ok: true, notificationId: args?.params?.notificationId ?? null };
      }
      return {};
    });

    await fetchNotificationsItems(null, true);
    const cleared = recordConfirmedTopicFloorForNotifications(500, 8);
    expect(cleared).toBe(1);
    expect(getShortCachedUnreadCount()).toBe(3);

    const refreshed = await fetchNotificationsItems(null, true);
    expect(refreshed.find((x) => x.id === 21)?.read).toBe(true);
    expect(refreshed.find((x) => x.id === 22)?.read).toBe(false);
    expect(refreshed.find((x) => x.id === 23)?.read).toBe(false);
    expect(refreshed.find((x) => x.id === 24)?.read).toBe(false);
  });

  it("clears locally tracked read notifications and topic floors on resetNotificationReadState", async () => {
    invokeMock.mockImplementation(async (cmd: string, args: any) => {
      if (cmd === "discourse_call" && args?.op === "fetch_notifications_page") {
        return {
          items: [makeDtoNotif(31, false, 700, 3)],
          nextPageUrl: null,
          avatarWarmups: [],
        };
      }
      if (cmd === "discourse_call" && args?.op === "mark_notifications_read") {
        return { ok: true, notificationId: args?.params?.notificationId ?? null };
      }
      return null;
    });

    await fetchNotificationsItems(null, true);
    await markSingleNotificationRead(31);
    recordConfirmedTopicFloorForNotifications(700, 5);
    expect((await fetchNotificationsItems(null, false))[0].read).toBe(true);

    resetNotificationReadState();
    const afterReset = await fetchNotificationsItems(null, true);
    expect(afterReset[0].read).toBe(false);
  });

  it("counts older unread rows once and preserves their receipts across a head refresh", async () => {
    let fresh = [makeDtoNotif(4, true), makeDtoNotif(3)];
    const cursor = "https://linux.do/notifications.json?before_id=3";
    invokeMock.mockImplementation(async (cmd, args) => {
      if (cmd !== "discourse_call") return null;
      if (args?.op === "mark_notifications_read") {
        return { ok: true, notificationId: args?.params?.notificationId ?? null };
      }
      if (args?.op === "fetch_notifications_page") {
        const nextUrl = String(args?.params?.nextPageUrl ?? "");
        if (nextUrl.includes("before_id")) {
          return {
            items: [
              makeDtoNotif(3),
              makeDtoNotif(2),
              makeDtoNotif(1),
              makeDtoNotif(6, false, 100, 2, { notificationType: 6, isPrivateMessage: true }),
            ],
            nextPageUrl: null,
            avatarWarmups: [],
          };
        }
        return {
          items: fresh.map((n) => ({ ...n })),
          nextPageUrl: cursor,
          avatarWarmups: [],
        };
      }
      return null;
    });
    const head = await fetchNotificationsPage(null, true);
    const older = await fetchNotificationsPage(head.nextPageUrl, true);
    expect(getForumBadges()).toEqual({ notifications: 3, privateMessages: 1 });
    await markSingleNotificationRead(2, older.items.find(item => item.id === 2));
    expect(getForumBadges().notifications).toBe(2);
    fresh = [makeDtoNotif(5), ...fresh];
    await fetchNotificationsPage(null, true);
    expect(getForumBadges().notifications).toBe(3);
    expect(getShortCachedUnreadCount()).toBe(3);
    await markAllNotificationsRead();
    await fetchNotificationsPage(cursor, true);
    expect(getForumBadges()).toEqual({ notifications: 0, privateMessages: 1 });
  });

  it("keeps an in-flight older page read when mark-all succeeds first", async () => {
    let release!: () => void;
    const blocked = new Promise<void>(resolve => { release = resolve; });
    invokeMock.mockImplementation(async (cmd, args) => {
      if (cmd !== "discourse_call") return null;
      if (args?.op === "mark_notifications_read") {
        return { ok: true, notificationId: args?.params?.notificationId ?? null };
      }
      if (args?.op === "fetch_notifications_page") {
        const older = Boolean(args?.params?.nextPageUrl && String(args.params.nextPageUrl).includes("before_id"));
        if (older) await blocked;
        return {
          items: [makeDtoNotif(older ? 1 : 2)],
          nextPageUrl: older ? null : "https://linux.do/notifications.json?before_id=2",
          avatarWarmups: [],
        };
      }
      return null;
    });
    const head = await fetchNotificationsPage(null, true);
    const pending = fetchNotificationsPage(head.nextPageUrl, true);
    await markAllNotificationsRead();
    release();
    expect((await pending).items[0].read).toBe(true);
    expect(getForumBadges().notifications).toBe(0);
  });

  it("paginates notifications via Discourse cursor load_more_notifications without sending offset=", async () => {
    const requestedNextUrls: Array<string | null> = [];
    const cursorUrl =
      "https://linux.do/notifications.json?before_created_at=2026-12-06T12%3A34%3A56.123456Z&before_id=101&limit=60&username=lucas";
    invokeMock.mockImplementation(async (cmd: string, args: any) => {
      if (cmd === "set_unread_badge") return null;
      if (cmd === "discourse_call" && args?.op === "fetch_notifications_page") {
        const nextUrl = args?.params?.nextPageUrl ?? null;
        requestedNextUrls.push(nextUrl);
        if (nextUrl === null) {
          return {
            items: [makeDtoNotif(101, false)],
            nextPageUrl: cursorUrl,
            avatarWarmups: [],
          };
        }
        if (nextUrl === cursorUrl) {
          return {
            items: [makeDtoNotif(100, true)],
            nextPageUrl: null,
            avatarWarmups: [],
          };
        }
      }
      throw makeDiscourseError({
        code: "http_400",
        messageZh: "Bad Request",
        status: 400,
        retryable: false,
        isChallenge: false,
        isUnauthenticated: false,
      });
    });

    const page0 = await fetchNotificationsPage(null, true);
    expect(page0.items.map((x) => x.id)).toEqual([101]);
    expect(page0.nextPageUrl).toBe(cursorUrl);

    // Cached page 0 hit preserves nextPageUrl without issuing a duplicate request
    const cachedPage0 = await fetchNotificationsPage(null, false);
    expect(cachedPage0.nextPageUrl).toBe(page0.nextPageUrl);
    expect(requestedNextUrls).toHaveLength(1);

    const page1 = await fetchNotificationsPage(page0.nextPageUrl, true);
    expect(page1.items.map((x) => x.id)).toEqual([100]);
    expect(page1.nextPageUrl).toBeNull();
    expect(requestedNextUrls.every((u) => !String(u || "").includes("offset="))).toBe(true);

    // URL normalization safety checks
    expect(normalizeNotificationsLoadMoreUrl("https://evil.com/notifications?before_id=1")).toBeNull();
    expect(normalizeNotificationsLoadMoreUrl("//evil.com/notifications?before_id=1")).toBeNull();
    expect(normalizeNotificationsLoadMoreUrl("/notifications/mark-read?id=1")).toBeNull();
    expect(normalizeNotificationsLoadMoreUrl("/notifications")).toBeNull();
    expect(
      normalizeNotificationsLoadMoreUrl(
        "HTTPS://LINUX.DO/notifications?before_created_at=2026-12-06T12%3A34%3A56.123456Z&before_id=101#frag"
      )
    ).toBe(
      "https://linux.do/notifications.json?before_created_at=2026-12-06T12%3A34%3A56.123456Z&before_id=101"
    );
  });

  it("discards permanent 4xx errors during drainPendingMarkReads so later notifications still drain", async () => {
    const putIds: string[] = [];
    let transientBlocked = true;
    invokeMock.mockImplementation(async (cmd: string, args: any) => {
      if (cmd === "set_unread_badge") return null;
      if (cmd === "discourse_call" && args?.op === "mark_notifications_read") {
        const id = String(args?.params?.notificationId || "");
        putIds.push(id);
        if (transientBlocked) {
          throw makeDiscourseError({
            code: "challenge",
            messageZh: "需要完成站点安全验证",
            status: 403,
            retryable: true,
            isChallenge: true,
            isUnauthenticated: false,
          });
        }
        if (id === "51") {
          throw makeDiscourseError({
            code: "http_404",
            messageZh: "not found",
            status: 404,
            retryable: false,
            isChallenge: false,
            isUnauthenticated: false,
          });
        }
        return { ok: true, notificationId: Number(id) };
      }
      return {};
    });

    await markSingleNotificationRead(51);
    await markSingleNotificationRead(52);
    transientBlocked = false;
    putIds.length = 0;

    await drainPendingMarkReads();
    expect(putIds).toEqual(["51", "52"]);
    putIds.length = 0;

    // 51 was permanently discarded on 404 and 52 succeeded on 200, so a subsequent drain makes zero requests
    await drainPendingMarkReads();
    expect(putIds).toEqual([]);
  });

  it("never triggers interactive site_verify modal when background saveCloudDraft hits 403 challenge", async () => {
    const seenCmds: string[] = [];
    invokeMock.mockImplementation(async (cmd: string) => {
      seenCmds.push(cmd);
      if (cmd === "discourse_call") {
        throw JSON.stringify({
          code: "challenge",
          messageZh: "需要完成站点安全验证",
          status: 403,
          retryable: true,
          isChallenge: true,
          isUnauthenticated: false,
        });
      }
      if (cmd === "site_verify") {
        return true;
      }
      return {};
    });

    await expect(
      saveCloudDraft({
        draftKey: "topic_100",
        sequence: 1,
        data: { reply: "typing draft..." },
      })
    ).rejects.toBeInstanceOf(SiteError);

    expect(seenCmds).toEqual(["discourse_call"]);
  });
});
