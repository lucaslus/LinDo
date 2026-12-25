import React, { act } from "react";
import { createRoot, type Root } from "react-dom/client";
import { afterEach, beforeEach, expect, it, vi } from "vitest";
import { ComposerModal } from "../components/ComposerModal";
import {
  clearAllCloudDraftDiscardTombstones,
  deleteCloudDraft,
  fetchSingleCloudDraft,
  saveCloudDraft,
} from "../lib/drafts/api";
import { deleteLocalDraftInRust, saveLocalDraftInRust } from "../lib/bootstrap";
import { publishReply } from "../lib/posts/api";
import { searchUsersForMention } from "../lib/search/api";
import type { CategoryMeta, CloudDraftItem, ComposerLaunchRequest, LocalDraftRecord } from "../lib/types";

vi.mock("../lib/drafts/api", async original => ({
  ...await original<typeof import("../lib/drafts/api")>(),
  fetchSingleCloudDraft: vi.fn(), saveCloudDraft: vi.fn(), deleteCloudDraft: vi.fn(),
}));
vi.mock("../lib/bootstrap", async original => ({
  ...await original<typeof import("../lib/bootstrap")>(),
  saveLocalDraftInRust: vi.fn(), deleteLocalDraftInRust: vi.fn(),
}));
vi.mock("../lib/posts/api", async original => ({
  ...await original<typeof import("../lib/posts/api")>(),
  publishReply: vi.fn(),
}));
vi.mock("../lib/search/api", async original => ({
  ...await original<typeof import("../lib/search/api")>(),
  searchUsersForMention: vi.fn(),
  fetchCategoryAllowedTags: vi.fn(async () => ({ options: [] })),
}));
vi.mock("../lib/topics/api", async original => ({
  ...await original<typeof import("../lib/topics/api")>(),
  fetchSiteCustomEmojis: vi.fn(async () => []),
}));

let host: HTMLDivElement, root: Root;
let local: LocalDraftRecord | undefined;
let remote: CloudDraftItem | null;
let sequence: number;
const reply: ComposerLaunchRequest = { action: "REPLY", topicId: 42, replyToPostNumber: 2 };
const onClose = vi.fn();
const exitGuard = { current: null as ((proceed: () => void) => void) | null };
function serverReply(raw: string, floor = 2): CloudDraftItem {
  return { draftKey: "topic_42", action: "REPLY", raw, title: "", tags: [], sequence, replyToPostNumber: floor };
}
beforeEach(() => {
  vi.useFakeTimers();
  vi.resetAllMocks();
  clearAllCloudDraftDiscardTombstones();
  (globalThis as any).IS_REACT_ACT_ENVIRONMENT = true;
  local = undefined; remote = null; sequence = 4;
  vi.mocked(fetchSingleCloudDraft).mockImplementation(async () => ({ draft: remote, sequence }));
  vi.mocked(saveLocalDraftInRust).mockImplementation(async value => { local = value; });
  vi.mocked(deleteLocalDraftInRust).mockImplementation(async () => { local = undefined; });
  vi.mocked(saveCloudDraft).mockImplementation(async ({ data }) => {
    sequence++; remote = serverReply(data.reply); return sequence;
  });
  vi.mocked(deleteCloudDraft).mockImplementation(async (_, version) => { if (version === sequence) remote = null; });
  host = document.createElement("div"); document.body.append(host);
  root = createRoot(host);
});
afterEach(async () => {
  await act(async () => root.unmount());
  host.remove();
  vi.useRealTimers();
});
async function open(request: ComposerLaunchRequest = reply, categories: CategoryMeta[] = [], appendQuote?: { text: string; nonce: number }) {
  await act(async () => root.render(React.createElement(ComposerModal, {
    request, savedDraft: local, categories, appendQuote, exitGuardRef: exitGuard,
    onClose, onPublished: vi.fn(), onTopicEdited: vi.fn(), onTriggerVerify: vi.fn(),
  })));
}
async function typeField(field: HTMLInputElement | HTMLTextAreaElement, value: string) {
  await act(async () => {
    Object.getOwnPropertyDescriptor(Object.getPrototypeOf(field), "value")!.set!.call(field, value);
    field.dispatchEvent(new Event("input", { bubbles: true }));
  });
}
const body = () => host.querySelector("textarea")!;
const close = () => act(async () => host.querySelector<HTMLButtonElement>('button[title="关闭"]')!.click());
const tick = (ms: number) => act(async () => { await vi.advanceTimersByTimeAsync(ms); });

it("inserts the selected mention at the active token and discards a dismissed search", async () => {
  vi.stubGlobal("ResizeObserver", class { observe() {} disconnect() {} });
  try {
    await open();
    const users = ["Suda", "Sudark"].map(username => ({ username, avatarTemplate: "" }));
    vi.mocked(searchUsersForMention).mockResolvedValue(users);
    await typeField(body(), "你好 @sud");
    await tick(181);
    expect(host.querySelector('[role="listbox"][aria-label="提及成员"]')).toBeTruthy();
    const key = (key: string) => act(async () => {
      body().dispatchEvent(new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true }));
    });
    await key("ArrowDown");
    await key("Tab");
    expect(body().value).toBe("你好 @Sudark ");
    expect(host.querySelector('[role="listbox"]')).toBeNull();
    let finish!: (value: typeof users) => void;
    vi.mocked(searchUsersForMention).mockImplementationOnce(() => new Promise(resolve => { finish = resolve; }));
    await typeField(body(), "你好 @other");
    await tick(181);
    await key("Escape");
    await act(async () => { finish(users); });
    expect(host.querySelector('[role="listbox"]')).toBeNull();
    expect(body().value).toBe("你好 @other");
    expect(publishReply).not.toHaveBeenCalled();
  } finally {
    vi.unstubAllGlobals();
  }
});

it("keeps the submitted text locally and shows seamless status copy without exposing storage internals", async () => {
  await open();
  await typeField(body(), "已经同步过的第一份回复内容。");
  await tick(3000);
  expect(host.textContent).toContain("草稿已自动保存");
  expect(host.textContent).not.toContain("草稿已同步至云端与本地");

  const updated = "这一份更新后的回复需要保留，收不到回执也不能自动重发。";
  vi.mocked(saveCloudDraft).mockRejectedValueOnce(new Error("HTTP 429"));
  vi.mocked(publishReply).mockRejectedValueOnce(new Error("未收到完整的回复回执，请先查看话题，确认后再决定是否重发"));
  await typeField(body(), updated);
  const send = host.querySelector<HTMLButtonElement>('button[aria-label="发送"]')!;
  await act(async () => { send.click(); send.click(); });
  expect(publishReply).toHaveBeenCalledTimes(1);
  expect(host.textContent).toContain("未收到完整的回复回执");
  expect(local?.raw).toBe(updated);
  await tick(4000);
  expect(body().value).toBe(updated);
  expect(remote?.raw).not.toBe(updated);
  expect(host.textContent).toContain("草稿已自动保存");
  expect(host.textContent).not.toContain("草稿已同步至云端与本地");
  expect(deleteLocalDraftInRust).not.toHaveBeenCalled();
  expect(publishReply).toHaveBeenCalledTimes(1);
});

it("auto-merges strict local continuation silently and keeps the remote-version banner non-blocking for publish", async () => {
  // 1) Local is a strict continuation of remote -> zero conflict bar
  remote = serverReply("这是前缀草稿");
  local = { key: "reply_42", action: "REPLY", raw: "这是前缀草稿，我又继续补充了两句", title: "", tags: [], sequence: 0, updatedAt: 5, replyToPostNumber: 2 };
  await open();
  expect(host.textContent).not.toContain("其他设备有更新的草稿版本");
  expect(body().value).toBe("这是前缀草稿，我又继续补充了两句");
  await act(async () => root.render(null));

  // 2) Truly diverged remote revision shows light non-blocking banner; clicking Send still publishes directly!
  sequence = 9;
  remote = serverReply("另一台设备写的不同内容");
  local = { key: "reply_42", action: "REPLY", raw: "本机正在写的新回复内容", title: "", tags: [], sequence: 3, updatedAt: 5, replyToPostNumber: 2 };
  vi.mocked(publishReply).mockResolvedValueOnce({ id: 501, postNumber: 6 } as any);
  await open();
  expect(host.textContent).toContain("其他设备有更新的草稿版本");
  const send = host.querySelector<HTMLButtonElement>('button[aria-label="发送"]')!;
  expect(send.disabled).toBe(false);
  await act(async () => { send.click(); });
  expect(publishReply).toHaveBeenCalledTimes(1);
});

it("focuses the line after each new quote and leaves subsequent caret moves alone", async () => {
  const quote = { text: '[quote="exlo, post:2, topic:42"]\n选中的段落\n[/quote]\n', nonce: 1 };
  await open(reply, [], quote);
  expect(body().value).toBe(quote.text);
  expect(document.activeElement).toBe(body());
  expect([body().selectionStart, body().selectionEnd]).toEqual([quote.text.length, quote.text.length]);
  body().setSelectionRange(2, 2);
  await open(reply, [], quote);
  expect(body().selectionStart).toBe(2);
  await typeField(body(), quote.text + "已有正文");
  await act(async () => host.querySelector<HTMLButtonElement>('button[aria-label="预览"]')!.click());
  await open(reply, [], { ...quote, nonce: 2 });
  expect(body().value).toBe(quote.text + "已有正文\n\n" + quote.text);
  expect(document.activeElement).toBe(body());
  expect([body().selectionStart, body().selectionEnd]).toEqual([body().value.length, body().value.length]);
});

it("keeps an existing reply draft when opening from a selected quote", async () => {
  const draft = "保留这段草稿  ";
  local = { key: "reply_42", action: "REPLY", raw: draft, title: "", tags: [], sequence, updatedAt: 5, replyToPostNumber: 2 };
  remote = serverReply(draft);
  const quote = { text: '[quote="exlo, post:2, topic:42"]\n选中文字\n[/quote]\n', nonce: 1 };
  await open(reply, [], quote);
  expect(body().value).toBe(draft + "\n\n" + quote.text);
  expect(body().selectionStart).toBe(body().value.length);
  expect(document.activeElement).toBe(body());
});

it.each([100, 500, 3000])("clears a reply after %i ms without asking to save it, including on reopen", async elapsed => {
  await open();
  await typeField(body(), "已经删掉的字"); await tick(elapsed);
  expect(Boolean(local)).toBe(elapsed >= 450);
  expect(Boolean(remote)).toBe(elapsed >= 2800);
  await typeField(body(), " \n");
  await close();
  expect(onClose).toHaveBeenCalledTimes(1);
  expect(host.textContent).not.toContain("保存草稿？");
  await tick(9000);
  expect(local).toBeUndefined(); expect(remote).toBeNull();
  await act(async () => root.render(null));
  await open();
  expect(body().value).toBe("");
});

it("closes immediately without spinning Send while detached cleanup waits for an in-flight save and deletes it", async () => {
  let release!: () => void;
  vi.mocked(saveCloudDraft).mockImplementationOnce(async ({ data }) => {
    await new Promise<void>(resolve => { release = resolve; });
    sequence++; remote = serverReply(data.reply); return sequence;
  });
  await open(); await typeField(body(), "曾经的回复"); await tick(3000);
  await typeField(body(), "");
  const navigate = vi.fn();
  await act(async () => exitGuard.current!(navigate));
  // Plan A: instant close (0ms) and Send button must NEVER show "提交中" while closing/discarding!
  expect(host.querySelector('button[aria-label="提交中"]')).toBeNull();
  expect(onClose).toHaveBeenCalledTimes(1);
  expect(navigate).toHaveBeenCalledTimes(1);
  expect(local).toBeUndefined();
  // Unmount composer just like App does on close, then release the in-flight cloud save.
  await act(async () => root.render(null));
  await act(async () => { release(); await Promise.resolve(); await Promise.resolve(); });
  expect(deleteCloudDraft).toHaveBeenCalledExactlyOnceWith("topic_42", 5, true);
  expect(remote).toBeNull();
});

it("closes immediately on slow cloud delete without spinning Send button", async () => {
  let releaseDelete!: () => void;
  remote = serverReply("之前同步过的草稿");
  vi.mocked(deleteCloudDraft).mockImplementationOnce(async (_, version) => {
    await new Promise<void>(resolve => { releaseDelete = resolve; });
    if (version === sequence) remote = null;
  });
  await open();
  expect(body().value).toBe("之前同步过的草稿");
  await typeField(body(), "");
  await close();
  expect(host.querySelector('button[aria-label="提交中"]')).toBeNull();
  expect(onClose).toHaveBeenCalledTimes(1);
  expect(local).toBeUndefined();
  expect(deleteCloudDraft).toHaveBeenCalledExactlyOnceWith("topic_42", sequence, true);
  // Even if user reopens before the slow cloud DELETE finishes, tombstone prevents resurrecting stale text.
  await act(async () => root.render(null));
  await open();
  expect(body().value).toBe("");
  await act(async () => { releaseDelete(); await Promise.resolve(); });
  expect(remote).toBeNull();
});

it("a late lookup cannot block close or reinsert old text after clearing a restored draft", async () => {
  let resolve!: (item: {draft: CloudDraftItem | null; sequence: number}) => void;
  vi.mocked(fetchSingleCloudDraft).mockImplementationOnce(() => new Promise(done => { resolve = done; }));
  remote = serverReply("上次保存的草稿");
  local = { key: "reply_42_2", action: "REPLY", raw: remote.raw, title: "", tags: [], sequence, updatedAt: 1, replyToPostNumber: 2 };
  await open(); await typeField(body(), ""); await close();
  expect(host.querySelector('button[aria-label="提交中"]')).toBeNull();
  expect(onClose).toHaveBeenCalledTimes(1);
  expect(local).toBeUndefined();
  await act(async () => root.render(null));
  await act(async () => { resolve({ draft: remote, sequence }); await Promise.resolve(); await Promise.resolve(); });
  expect(fetchSingleCloudDraft).toHaveBeenCalledTimes(1);
  expect(deleteCloudDraft).toHaveBeenCalledExactlyOnceWith("topic_42", sequence, true);
  expect(remote).toBeNull();
});

it("preserves another floor's cloud draft and silently saves a new topic with only a title on close", async () => {
  remote = serverReply("另一楼", 3);
  await open(); await typeField(body(), "临时回复"); await tick(500); await typeField(body(), ""); await close();
  expect(deleteCloudDraft).not.toHaveBeenCalled(); expect(remote?.raw).toBe("另一楼");
  await act(async () => root.render(null));
  remote = null;
  await open({ action: "NEW_TOPIC" });
  await typeField(host.querySelector<HTMLInputElement>('input[placeholder="话题标题"]')!, "保留这个标题");
  await typeField(body(), "先写正文"); await typeField(body(), ""); await close();
  expect(host.textContent).not.toContain("保存草稿？");
  expect(local?.title).toBe("保留这个标题"); expect(local?.raw).toBe("");
});

it("closes immediately when cloud deletion fails offline, suppresses resurrection on reopen, and retries cleanup silently", async () => {
  remote = serverReply("已经同步的草稿");
  vi.mocked(deleteCloudDraft).mockRejectedValueOnce(new Error("offline"));
  await open(); expect(body().value).toBe(remote.raw);
  await typeField(body(), ""); await close();
  expect(host.querySelector('button[aria-label="提交中"]')).toBeNull();
  expect(onClose).toHaveBeenCalledTimes(1);
  expect(document.querySelector('dialog[aria-label="云端草稿未清除"]')).toBeNull();
  // Cloud draft still exists because initial DELETE failed offline
  expect(remote?.raw).toBe("已经同步的草稿");
  // Reopen: tombstone suppresses old cloud copy and silently retries DELETE in background
  await act(async () => root.render(null));
  await open();
  expect(body().value).toBe("");
  expect(deleteCloudDraft).toHaveBeenCalledTimes(2);
  expect(remote).toBeNull();
});

it("lifts the discard tombstone when another device saves a genuinely newer cloud revision", async () => {
  remote = serverReply("旧设备放弃的草稿");
  vi.mocked(deleteCloudDraft).mockRejectedValueOnce(new Error("offline"));
  await open();
  await typeField(body(), ""); await close();
  await act(async () => root.render(null));
  // Simulate another device advancing the cloud draft to sequence + 1
  sequence += 1;
  remote = serverReply("另一台设备新写的回复");
  await open();
  expect(body().value).toBe("另一台设备新写的回复");
});

it("matches the restored draft again in the background if the opening lookup failed", async () => {
  remote = serverReply("已保存的回复");
  local = { key: "reply_42", action: "REPLY", raw: remote.raw, title: "", tags: [], sequence, updatedAt: 5, replyToPostNumber: 2 };
  vi.mocked(fetchSingleCloudDraft).mockRejectedValueOnce(new Error("offline"));
  await open(); await typeField(body(), ""); await close();
  await act(async () => { await Promise.resolve(); await Promise.resolve(); });
  expect(fetchSingleCloudDraft).toHaveBeenCalledTimes(2);
  expect(deleteCloudDraft).toHaveBeenCalledExactlyOnceWith("topic_42", sequence, true);
  expect(onClose).toHaveBeenCalledTimes(1); expect(local).toBeUndefined(); expect(remote).toBeNull();
});

it("explicit discard closes immediately without spinning Send or autosaving discarded text", async () => {
  remote = serverReply("已同步的草稿");
  vi.mocked(deleteCloudDraft).mockRejectedValueOnce(new Error("offline"));
  await open(); await typeField(body(), "已经放弃的修改"); await tick(500);
  await act(async () => host.querySelector<HTMLButtonElement>('button[aria-label="放弃草稿"]')!.click());
  const discard = document.querySelector<HTMLDialogElement>('dialog[aria-label="放弃当前草稿？"]')!;
  expect(discard.textContent).toContain("放弃当前草稿？");
  const confirmDiscard = [...discard.querySelectorAll("button")].filter(b => b.textContent?.trim() === "放弃草稿").pop()!;
  await act(async () => confirmDiscard.click());
  expect(host.querySelector('button[aria-label="提交中"]')).toBeNull();
  expect(document.querySelector('dialog[aria-label="云端草稿未清除"]')).toBeNull();
  expect(onClose).toHaveBeenCalledTimes(1);
  expect(local).toBeUndefined();
  await act(async () => root.render(null));
  await tick(3000);
  expect(local).toBeUndefined(); expect(saveCloudDraft).not.toHaveBeenCalled();
});

it("just opening and closing a blank composer leaves local and remote storage untouched", async () => {
  await open(); await close();
  expect(onClose).toHaveBeenCalledTimes(1);
  expect(deleteLocalDraftInRust).not.toHaveBeenCalled(); expect(deleteCloudDraft).not.toHaveBeenCalled();
  expect(saveLocalDraftInRust).not.toHaveBeenCalled(); expect(saveCloudDraft).not.toHaveBeenCalled();
});

it("a late category template respects a deliberately cleared body and still works while editing the title", async () => {
  const request: ComposerLaunchRequest = { action: "NEW_TOPIC", initialCategoryId: 4 };
  const category: CategoryMeta = { id: 4, name: "开发", displayName: "开发", slug: "dev", colorHex: "0088cc",
    description: "", readRestricted: false, topicTemplate: "复现步骤" };
  await open(request);
  await typeField(body(), "正文"); await typeField(body(), "");
  await open(request, [category]); expect(body().value).toBe("");
  await act(async () => root.render(null));
  await open(request);
  await typeField(host.querySelector<HTMLInputElement>('input[placeholder="话题标题"]')!, "只有标题");
  await open(request, [category]); expect(body().value).toBe("复现步骤");
});
