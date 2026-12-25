import { invoke } from "@tauri-apps/api/core";
import { useEffect, useRef } from "react";
import { OWN_CLIPBOARD_TOPIC, parseClipboardTopic } from "../lib/clipboard";

type Topic = NonNullable<ReturnType<typeof parseClipboardTopic>>;
interface ClipboardTopicOptions {
  enabled: boolean;
  blocked: boolean;
  activeTopicId?: number;
  onOpen: (topicId: number, floor?: number) => void;
}

const editor = 'input, textarea, select, [contenteditable]:not([contenteditable="false"]), [role="textbox"]';
const overlay = [
  'dialog[open]', '[aria-modal="true"]:not([data-enhanced-reading-dialog]):not([aria-hidden="true"])',
  '[data-in-topic-find]', '[data-enhanced-reply-composer]', '[data-enhanced-boost-input]',
  '[data-testid="immersive-typography-popover"]',
].join(", ");

/** Only retain the last topic/floor, including links copied by Lindo or pasted into an editor. */
export function useClipboardTopic(options: ClipboardTopicOptions) {
  const latest = useRef(options);
  latest.current = options;
  const last = useRef<Topic | null>(null);
  const webDenied = useRef(false);

  useEffect(() => {
    const bridge = (window as Window & { __TAURI_INTERNALS__?: { invoke?: unknown } }).__TAURI_INTERNALS__;
    const native = typeof bridge?.invoke === "function";
    const clipboard = navigator.clipboard;
    let focused = document.hasFocus();
    let sequence = 0;
    let timer: number | undefined;
    let poll: number | undefined;

    function canOpen() {
      return latest.current.enabled && !latest.current.blocked && focused && !document.hidden &&
        document.hasFocus() && !document.activeElement?.closest(editor) && !document.querySelector(overlay);
    }

    function accept(topic: Topic | null, open: boolean) {
      const previous = last.current;
      last.current = topic;
      if (!topic || !open || (previous?.topicId === topic.topicId && previous.postNumber === topic.postNumber)) return;
      if (topic.topicId === latest.current.activeTopicId && !topic.postNumber) return;
      latest.current.onOpen(topic.topicId, topic.postNumber);
    }

    async function read(changesOnly: boolean) {
      if (!canOpen() || (!native && (webDenied.current || !clipboard?.readText))) return;
      const request = ++sequence;
      try {
        // The native command checks the foreground window and returns only a canonical topic URL.
        const value = native
          ? await invoke<string | null>("read_clipboard_topic_url", { changesOnly })
          : await clipboard.readText();
        if (request !== sequence || value == null || !canOpen()) return;
        accept(parseClipboardTopic(value), true);
      } catch {
        // Never retry a browser permission prompt in a loop. Explicit paste remains available.
        if (!native) webDenied.current = true;
      }
    }

    function stop() {
      ++sequence;
      window.clearTimeout(timer);
      window.clearInterval(poll);
    }
    function schedule() {
      stop();
      if (!focused || document.hidden || !options.enabled || options.blocked) return;
      timer = window.setTimeout(() => void read(false), 120);
      // Native webviews don't consistently emit clipboardchange. Poll only the OS change counter.
      if (native) poll = window.setInterval(() => void read(true), 2000);
    }
    function onFocus() { focused = true; schedule(); }
    function onBlur() { focused = false; stop(); }
    function onPaste(event: ClipboardEvent) {
      if (!event.clipboardData) return;
      ++sequence;
      const editing = event.target instanceof Element && event.target.closest(editor);
      accept(parseClipboardTopic(event.clipboardData.getData("text/plain")), !editing && canOpen());
    }
    function onOwnCopy(event: Event) {
      ++sequence;
      last.current = (event as CustomEvent<Topic>).detail;
    }

    window.addEventListener(OWN_CLIPBOARD_TOPIC, onOwnCopy);
    window.addEventListener("paste", onPaste, true);
    window.addEventListener("focus", onFocus);
    window.addEventListener("blur", onBlur);
    document.addEventListener("visibilitychange", schedule);
    clipboard?.addEventListener?.("clipboardchange", schedule);
    schedule();
    return () => {
      stop();
      window.removeEventListener(OWN_CLIPBOARD_TOPIC, onOwnCopy);
      window.removeEventListener("paste", onPaste, true);
      window.removeEventListener("focus", onFocus);
      window.removeEventListener("blur", onBlur);
      document.removeEventListener("visibilitychange", schedule);
      clipboard?.removeEventListener?.("clipboardchange", schedule);
    };
  }, [options.enabled, options.blocked]);
}
