// @contract
// Owned state:    inboxListeners (private message inbox refresh subscribers)
// Inputs/Events:  fetchChatHistory, sendChatMessage, markChatRead, fetchChatChannels, fetchPrivateMessages, sendPrivateMessage
// Forbidden:      dropping expectedSession on account-scoped chat/PM writes
// Log tag:        [desktop.chat]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/chatWorkspace.test.ts

import { uploadMediaToSite } from "../bootstrap";
import { clearTopicDetailCache } from "../cache/topicDetailCache";
import { chatFile, messageRows } from "../communityTools";
import { DiscourseClientError, LindoDiscourseClient } from "../LindoDiscourseClient";
import { confirmedTopicReadFloors } from "../notifications/api";
import { forum, publishForumBadges } from "../notifications/forumBadges";
import { SiteError, buildOwnerExpectedSession, rethrowDiscourseAsSiteError, type ExpectedSession } from "../session/desktopSessionContext";
import type {
TopicPoster,
TopicSummary
} from "../types";

import type { ChatFile, Message, Quote } from "../communityTools";

function normalizeTypedChatMessages(rawMessages: unknown[]): Message[] {
  const out: Message[] = [];
  for (const item of rawMessages) {
    if (!item || typeof item !== "object") continue;
    const rec = item as Record<string, unknown>;
    const id = Number(rec.id);
    if (!Number.isSafeInteger(id) || id <= 0) continue;
    const author = typeof rec.author === "string" && rec.author.trim() ? rec.author : "系统";
    const text = typeof rec.text === "string" ? rec.text : "";
    const date = typeof rec.date === "string" ? rec.date : "";
    const avatar = typeof rec.avatar === "string" && rec.avatar.trim() ? rec.avatar.trim() : undefined;
    let quote: Quote | undefined;
    if (rec.quote && typeof rec.quote === "object") {
      const q = rec.quote as Record<string, unknown>;
      const qid = Number(q.id);
      if (Number.isSafeInteger(qid) && qid > 0) {
        quote = {
          id: qid,
          author: typeof q.author === "string" && q.author.trim() ? q.author : "系统",
          text: typeof q.text === "string" ? q.text : "",
        };
      }
    }
    let attachments: ChatFile[] | undefined;
    if (Array.isArray(rec.attachments)) {
      const validFiles: ChatFile[] = [];
      for (const f of rec.attachments) {
        if (!f || typeof f !== "object") continue;
        const fr = f as Record<string, unknown>;
        const fid = Number(fr.id);
        const url = typeof fr.url === "string" ? fr.url.trim() : "";
        if (!Number.isSafeInteger(fid) || fid <= 0 || !url) continue;
        validFiles.push({
          id: fid,
          name: typeof fr.name === "string" && fr.name.trim() ? fr.name : "附件",
          url,
          thumbnailUrl: typeof fr.thumbnailUrl === "string" && fr.thumbnailUrl.trim() ? fr.thumbnailUrl.trim() : undefined,
          isImage: Boolean(fr.isImage),
        });
      }
      if (validFiles.length > 0) attachments = validFiles;
    }
    out.push({ id, author, text, date, avatar, quote, attachments });
  }
  return out;
}

export async function fetchChatHistory(
  owner: string,
  channel: number,
  before?: number,
  opts?: { background?: boolean }
) {
  try {
    const res = await LindoDiscourseClient.fetchChatHistory({
      channelId: channel,
      beforeMessageId: before ?? null,
      pageSize: 30,
      background: Boolean(opts?.background),
      expectedSession: buildOwnerExpectedSession(owner),
    });
    if (Array.isArray(res?.messages)) {
      return normalizeTypedChatMessages(res.messages);
    }
    return messageRows((res as any)?.rawRoot, channel);
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "无法读取聊天记录，请在网页版查看");
  }
}

export const LINDO_AUTHOR_USERNAME = "jedilus";

export class DiagnosticSendError extends Error {
  readonly notice: string;
  constructor(notice: string) {
    super(notice);
    this.name = "DiagnosticSendError";
    this.notice = notice;
  }
}

function classifyDiagnosticSendError(err: unknown, duringMessagePost: boolean): DiagnosticSendError {
  if (err instanceof DiagnosticSendError) return err;
  if (err instanceof Error && err.message.includes("账号已切换")) {
    return new DiagnosticSendError("已导出，账号已切换");
  }
  if (err instanceof SiteError) {
    if (err.isAuthRequired) return new DiagnosticSendError("已导出，账号已切换");
    if (err.isVerification || err.isChallenge429) return new DiagnosticSendError("已导出，需完成站点验证后再发送");
    if (err.status === 429) return new DiagnosticSendError("已导出，请求较频繁，未发送");
    if (duringMessagePost && (err.status === 0 || err.status >= 500)) {
      return new DiagnosticSendError("已导出，发送未确认，请查看聊天");
    }
    return new DiagnosticSendError("已导出，未发送");
  }
  return new DiagnosticSendError(duringMessagePost ? "已导出，发送未确认，请查看聊天" : "已导出，未发送");
}

export async function sendDiagnosticReport(
  username: string,
  report: { generation?: number; content: string; fileName: string }
): Promise<number> {
  if (!username.trim() || username === "linuxdo_user") {
    throw new DiagnosticSendError("已导出，账号已切换");
  }
  const generation = report.generation;
  if (!generation || !Number.isSafeInteger(generation) || generation < 1) {
    throw new DiagnosticSendError("已导出，未发送");
  }
  const session = {username, generation};
  let channelId = 0;
  let fileId = 0;
  try {
    const opened = await LindoDiscourseClient.openDirectChatChannel({
      targetUsername: LINDO_AUTHOR_USERNAME,
      expectedSession: session,
    });
    const channel: any = opened?.channel;
    const chat = channel?.chatable;
    if (channel?.chatable_type !== "DirectMessage" || !Number.isSafeInteger(channel.id) || channel.id <= 0 ||
        chat?.group !== false || !Array.isArray(chat.users) || chat.users.length !== 1 ||
        chat.users[0]?.username?.toLowerCase() !== LINDO_AUTHOR_USERNAME) {
      throw new DiagnosticSendError("已导出，未发送");
    }
    channelId = channel.id;
    const bytes = new TextEncoder().encode(report.content);
    const chunks: string[] = [];
    for (let i = 0; i < bytes.length; i += 0x4000) {
      chunks.push(String.fromCharCode(...bytes.subarray(i, i + 0x4000)));
    }
    const upload = await uploadMediaToSite(report.fileName.replace(/\.log$/, ".txt"), "text/plain",
      btoa(chunks.join("")), session, "chat-composer");
    const file = chatFile(upload.uploadId, upload.originalFilename, upload.url);
    if (!file) throw new DiagnosticSendError("已导出，未发送");
    fileId = file.id;
  } catch (err) {
    try {
      rethrowDiscourseAsSiteError(err, "已导出，未发送");
    } catch (siteErr) {
      throw classifyDiagnosticSendError(siteErr, false);
    }
  }
  try {
    await sendChatMessage(channelId, "Lindo 诊断日志", undefined, fileId, session);
    return channelId;
  } catch (err) {
    throw classifyDiagnosticSendError(err, true);
  }
}

export async function sendChatMessage(channel: number, message: string, replyTo?: number, uploadId?: number, expectedSession?: ExpectedSession): Promise<number> {
  if (uploadId != null && (!Number.isSafeInteger(uploadId) || uploadId <= 0)) throw new Error("附件无效");
  if (!message.trim() && !uploadId) throw new Error("请输入消息或附加文件");
  try {
    const res = await LindoDiscourseClient.sendChatMessage({
      channelId: channel,
      message,
      replyToId: replyTo ?? null,
      uploadId: uploadId ?? null,
      expectedSession: expectedSession ? { ...expectedSession } : undefined,
    });
    const messageId = Number(res?.messageId || 0);
    if (!Number.isSafeInteger(messageId) || messageId <= 0) {
      throw new Error("未确认发送结果，请先刷新核对");
    }
    return messageId;
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "发送聊天消息失败");
  }
}

export async function markChatRead(channel: number, messageId: number) {
  try {
    await LindoDiscourseClient.markChatRead({
      channelId: channel,
      messageId,
      background: true,
    });
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "未能确认已读状态");
  }
}

export async function fetchChatChannels(owner: string, foreground = false): Promise<unknown> {
  try {
    const res = await LindoDiscourseClient.fetchChatChannels({
      background: !foreground,
      expectedSession: buildOwnerExpectedSession(owner),
    });
    if (res && ("directMessageChannels" in res || "publicChannels" in res)) {
      return res;
    }
    return (res as any)?.rawRoot;
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "加载聊天频道列表失败");
  }
}


const privateMailboxRoutes = {
  inbox: "private-messages",
  sent: "private-messages-sent",
  new: "private-messages-new",
  unread: "private-messages-unread",
  archive: "private-messages-archive",
} as const;
export type PrivateMailbox = keyof typeof privateMailboxRoutes;

export type PrivateMessageSummary = TopicSummary & { recipients: TopicPoster[] };

export function isPrivateThreadUnread(row: PrivateMessageSummary): boolean {
  return Boolean(row.unseen || row.unreadPosts > 0) &&
    (confirmedTopicReadFloors.get(row.id) ?? 0) < Math.max(row.highestPostNumber, row.postsCount);
}

type InboxListener = (rows: PrivateMessageSummary[]) => void;
const inboxListeners = new Set<InboxListener>();
export function subscribeInboxRefresh(listener: InboxListener) {
  inboxListeners.add(listener);
  return () => { inboxListeners.delete(listener); };
}

export async function fetchPrivateMessages(
  username: string,
  box: PrivateMailbox = "inbox",
  page = 0,
  backgroundCheck?: () => boolean
): Promise<PrivateMessageSummary[]> {
  const owner = forum;
  const version = owner.pmVersion;
  let data: Awaited<ReturnType<typeof LindoDiscourseClient.fetchPrivateMessages>>;
  try {
    data = await LindoDiscourseClient.fetchPrivateMessages({
      username,
      box,
      page,
      omitPageZero: false,
      background: Boolean(backgroundCheck),
    });
  } catch (err) {
    if (backgroundCheck && err instanceof DiscourseClientError && err.discourseError.code === "invalid_payload") {
      throw new Error("Invalid inbox");
    }
    rethrowDiscourseAsSiteError(err, "加载站内私信失败");
  }
  if (owner !== forum || (backgroundCheck && (!backgroundCheck() || version !== owner.pmVersion))) return [];
  const asPoster = (u: any): TopicPoster => ({
    userId: Number(u?.id || 0),
    username: String(u?.username || username),
    name: u?.name ? String(u.name) : undefined,
    avatarTemplate: String(u?.avatarTemplate || ""),
    animatedAvatar: u?.animatedAvatar ? String(u.animatedAvatar) : null,
  });
  const rows: PrivateMessageSummary[] = (data?.topics ?? []).map((t: any) => {
    const originalPoster = asPoster(t?.originalPoster ?? {});
    const otherUsers = new Map<number, TopicPoster>();
    if (originalPoster.username.toLowerCase() === username.toLowerCase()) {
      for (const user of t?.participantAvatars ?? []) {
        if (user?.username && String(user.username).toLowerCase() !== username.toLowerCase()) {
          otherUsers.set(Number(user.id || 0), asPoster(user));
        }
      }
    }
    return {
      id: Number(t.id),
      title: String(t.title || ""),
      slug: String(t.slug || "pm"),
      postsCount: Number(t.postsCount || 1),
      replyCount: Math.max(0, Number(t.postsCount || 1) - 1),
      views: Number(t.views || 0),
      likeCount: Number(t.likeCount || 0),
      highestPostNumber: Number(t.highestPostNumber || 1),
      unreadPosts: Number(t.unreadPosts ?? 0),
      unseen: Boolean(t.unseen),
      pinned: false,
      closed: Boolean(t.closed),
      archived: Boolean(t.archived),
      bookmarked: Boolean(t.bookmarked),
      tags: [],
      createdAt: String(t.createdAt || ""),
      lastPostedAt: String(t.lastPostedAt || t.createdAt || ""),
      originalPoster,
      recipients: [...otherUsers.values()],
    };
  });
  if (box === "inbox") {
    for (const row of rows) {
      if (!isPrivateThreadUnread(row)) {
        row.unseen = false;
        row.unreadPosts = 0;
      }
    }
    forum.inboxPage(rows, page === 0 && !data.moreTopicsUrl && rows.length < 25);
    if (backgroundCheck) {
      for (const listener of inboxListeners) {
        try {
          listener(rows);
        } catch {
          // isolate subscriber errors
        }
      }
    } else publishForumBadges("inbox");
  }
  return rows;
}

export async function archivePrivateMessage(topicId: number, archived = true): Promise<void> {
  try {
    await LindoDiscourseClient.archivePrivateMessage(topicId, archived);
    clearTopicDetailCache();
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "归档私信失败");
  }
}

export async function sendPrivateMessage(params: {
  recipients: string;
  title: string;
  raw: string;
}): Promise<number> {
  try {
    const res = await LindoDiscourseClient.sendPrivateMessage({
      targetUsernames: params.recipients,
      title: params.title,
      raw: params.raw,
    });
    clearTopicDetailCache();
    if (res?.enqueued) return 0;
    const topicId = Number(res?.topicId || 0);
    if (!(topicId > 0)) {
      throw new SiteError("未收到私信回执，请先查看已发送的私信再决定是否重发");
    }
    return topicId;
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "发送私信失败");
  }
}

