import React, { act } from "react";
import { createRoot, type Root } from "react-dom/client";
import { clearMocks, mockIPC } from "@tauri-apps/api/mocks";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { useClipboardTopic } from "../hooks/useClipboardTopic";
import { copyTextSafely } from "../lib/clipboard";

describe("clipboard topic navigation", () => {
  const originalClipboard = Object.getOwnPropertyDescriptor(navigator, "clipboard");
  const originalPlatform = document.documentElement.dataset.platform;
  const onOpen = vi.fn();
  let root: Root;
  let clipboard: EventTarget & { readText: ReturnType<typeof vi.fn>; writeText: ReturnType<typeof vi.fn> };

  function Reader(props: { blocked?: boolean; activeTopicId?: number }) {
    useClipboardTopic({ enabled: true, blocked: Boolean(props.blocked), activeTopicId: props.activeTopicId, onOpen });
    return null;
  }
  async function render(props: React.ComponentProps<typeof Reader> = {}) {
    await act(async () => { root.render(React.createElement(Reader, props)); });
    await advance(200);
  }
  async function advance(ms: number) {
    await act(async () => { await vi.advanceTimersByTimeAsync(ms); });
  }
  function paste(text: string, target: HTMLElement = document.body) {
    const event = new Event("paste", { bubbles: true, cancelable: true });
    Object.defineProperty(event, "clipboardData", { value: { getData: () => text } });
    target.dispatchEvent(event);
    expect(event.defaultPrevented).toBe(false);
  }
  beforeEach(() => {
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
    vi.useFakeTimers();
    vi.spyOn(document, "hasFocus").mockReturnValue(true);
    document.documentElement.dataset.platform = "macos";
    onOpen.mockClear();
    clipboard = Object.assign(new EventTarget(), { readText: vi.fn(), writeText: vi.fn() });
    Object.defineProperty(navigator, "clipboard", { value: clipboard, configurable: true });
    root = createRoot(document.body.appendChild(document.createElement("div")));
  });
  afterEach(() => {
    act(() => root.unmount());
    document.body.replaceChildren();
    if (originalPlatform == null) delete document.documentElement.dataset.platform;
    else document.documentElement.dataset.platform = originalPlatform;
    if (originalClipboard) Object.defineProperty(navigator, "clipboard", originalClipboard);
    else Reflect.deleteProperty(navigator, "clipboard");
    clearMocks();
    vi.useRealTimers();
    vi.restoreAllMocks();
    vi.unstubAllGlobals();
  });

  it("opens the initial topic once, picks up a new floor from a clipboard manager and does no background reads", async () => {
    let url: string | null = "https://linux.do/t/3426279";
    const reads = vi.fn((_changesOnly: boolean) => url);
    mockIPC((cmd, args: any) => cmd === "read_clipboard_topic_url" ? reads(args.changesOnly) : null);
    await render();
    expect(onOpen.mock.calls).toEqual([[3426279, undefined]]);
    window.dispatchEvent(new Event("focus"));
    await advance(200);
    expect(onOpen).toHaveBeenCalledTimes(1);
    url = "https://linux.do/t/3426279/6";
    await advance(5000);
    expect(reads).toHaveBeenCalledWith(true);
    expect(onOpen.mock.calls).toEqual([[3426279, undefined], [3426279, 6]]);
    window.dispatchEvent(new Event("blur"));
    reads.mockClear();
    await advance(10000);
    expect(reads).not.toHaveBeenCalled();
    url = null;
    window.dispatchEvent(new Event("focus"));
    await advance(200);
    expect(reads).toHaveBeenCalledWith(false);
    expect(clipboard.readText).not.toHaveBeenCalled();
    expect(onOpen).toHaveBeenCalledTimes(2);
  });

  it("ignores its own share links and active topic while allowing navigation to a different topic inside enhanced reading", async () => {
    const modal = document.body.appendChild(document.createElement("div"));
    modal.setAttribute("aria-modal", "true");
    modal.dataset.enhancedReadingDialog = "true";
    let url = "https://linux.do/t/11";
    mockIPC(() => url);
    await render({ activeTopicId: 11 });
    expect(onOpen).not.toHaveBeenCalled();
    await render({ blocked: true });
    await copyTextSafely("https://linux.do/t/topic/42/8");
    url = "https://linux.do/t/42/8";
    await render();
    expect(onOpen).not.toHaveBeenCalled();
    url = "https://linux.do/t/43/12";
    clipboard.dispatchEvent(new Event("clipboardchange"));
    await advance(200);
    expect(onOpen.mock.calls).toEqual([[43, 12]]);
  });

  it("does not navigate behind an editor, find bar or another dialog, or replay text pasted into an editor", async () => {
    const read = vi.fn(() => "https://linux.do/t/99");
    mockIPC(read);
    const editor = document.body.appendChild(document.createElement("textarea"));
    editor.focus();
    await render();
    paste("https://linux.do/t/99", editor);
    editor.remove();
    const bar = document.body.appendChild(document.createElement("div"));
    bar.setAttribute("data-in-topic-find", "1");
    await advance(5000);
    bar.remove();
    const dialog = document.body.appendChild(document.createElement("div"));
    dialog.setAttribute("aria-modal", "true");
    await advance(5000);
    expect(read).not.toHaveBeenCalled();
    dialog.remove();
    window.dispatchEvent(new Event("focus"));
    await advance(200);
    expect(read).toHaveBeenCalled();
    expect(onOpen).not.toHaveBeenCalled();
  });

  it("discards a delayed clipboard read after the app loses focus or opens a blocking overlay", async () => {
    let resolveRead!: (value: string) => void;
    mockIPC(() => new Promise<string>((resolve) => { resolveRead = resolve; }));
    await render();
    window.dispatchEvent(new Event("blur"));
    resolveRead("https://linux.do/t/1001");
    await advance(300);
    window.dispatchEvent(new Event("focus"));
    await advance(200);
    await render({ blocked: true });
    resolveRead("https://linux.do/t/1002");
    await advance(300);
    expect(onOpen).not.toHaveBeenCalled();
  });

  it("stops automatic web reads after permission denial but still recognizes a single official topic URL on paste", async () => {
    clipboard.readText.mockRejectedValue(new DOMException("Denied", "NotAllowedError"));
    await render();
    window.dispatchEvent(new Event("focus"));
    clipboard.dispatchEvent(new Event("clipboardchange"));
    await advance(5000);
    expect(clipboard.readText).toHaveBeenCalledTimes(1);
    for (const value of [
      "https://linux.do.example/t/42", "https://user@linux.do/t/42", "https://linux.do@elsewhere.org/t/42",
      "https://www.linux.do/t/42", "https://linux.do:8080/t/42", "file://linux.do/t/42", "//linux.do/t/42",
      "https://linux.do/u/user", "https://linux.do/t/0", "https://linux.do/t/9007199254740992",
      "https://linux.do/t/42/0", "https://linux.do/t/42/9007199254740992", "https://linux.do/t//42",
      "https://linux.do/t/../t/42", "https://linux.do/t/42/6/7",
      "other text https://linux.do/t/42", "https://linux.do/t/42 https://linux.do/t/43",
    ]) paste(value);
    expect(onOpen).not.toHaveBeenCalled();
    paste("  https://linux.do/t/hello/3426279/12?u=abc  ");
    paste("https://linux.do/t/3426279/12");
    paste("http://linux.do/t/-/781#post_5");
    paste("https://linux.do/t/987/last");
    expect(onOpen.mock.calls).toEqual([[3426279, 12], [781, 5], [987, 999999]]);
  });

  it("allows a topic to open again once the clipboard has changed to unrelated content", async () => {
    let value = "https://linux.do/t/42";
    mockIPC(() => value);
    await render();
    value = "";
    await advance(2500);
    value = "https://linux.do/t/42";
    await advance(2500);
    expect(onOpen.mock.calls).toEqual([[42, undefined], [42, undefined]]);
  });
});
