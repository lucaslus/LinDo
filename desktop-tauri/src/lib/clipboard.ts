import { parseInternalTopicLink } from "./cooked";

/** Automatic navigation only accepts a single official topic URL, never a link embedded in copied prose. */
export function parseClipboardTopic(value: unknown) {
  if (typeof value !== "string" || value.length > 4096) return null;
  const url = value.trim();
  if (/[\s\x00-\x1f\x7f\\<>"']/.test(url)) return null;
  // Don't let the general forum parser repair malformed URLs or treat a numeric ID as a slug.
  const match = url.match(/^https?:\/\/linux\.do\/t\/([^?#]+)(?:[?#].*)?$/i);
  if (!match) return null;
  const parts = match[1].replace(/\/$/, "").split("/");
  if (parts.some(part => !part || /^(?:\.|%2e){1,2}$/i.test(part))) return null;
  const idIndex = /^\d+$/.test(parts[0]) ? 0 : 1;
  if (parts.length > idIndex + 2) return null;
  const floor = parts[idIndex + 1];
  if (floor && !/^last$/i.test(floor) && (!Number.isSafeInteger(Number(floor)) || Number(floor) < 1)) return null;
  return parseInternalTopicLink(url);
}

export const OWN_CLIPBOARD_TOPIC = "lindo:clipboard-topic-written";

function notifyTopicCopy(text: string) {
  const topic = parseClipboardTopic(text);
  if (topic && typeof window !== "undefined") {
    window.dispatchEvent(new CustomEvent(OWN_CLIPBOARD_TOPIC, { detail: topic }));
  }
}

export async function copyTextSafely(text: string): Promise<boolean> {
  try {
    if (typeof navigator !== "undefined" && typeof navigator.clipboard?.writeText === "function") {
      await navigator.clipboard.writeText(text);
      notifyTopicCopy(text);
      return true;
    }
  } catch {
    // Fall back to execCommand when Clipboard API rejects (e.g. NotAllowedError in WebView).
  }

  if (typeof document === "undefined" || !document.body) {
    return false;
  }

  const activeEl = document.activeElement instanceof HTMLElement ? document.activeElement : null;
  const selection = typeof window !== "undefined" ? window.getSelection?.() : null;
  const savedRanges: Range[] = [];
  if (selection && selection.rangeCount > 0) {
    for (let i = 0; i < selection.rangeCount; i += 1) {
      try {
        savedRanges.push(selection.getRangeAt(i).cloneRange());
      } catch {
        // ignore detached range
      }
    }
  }

  const textarea = document.createElement("textarea");
  textarea.value = text;
  textarea.setAttribute("readonly", "");
  textarea.setAttribute("aria-hidden", "true");
  textarea.style.position = "fixed";
  textarea.style.top = "-9999px";
  textarea.style.left = "-9999px";
  textarea.style.opacity = "0";
  textarea.style.pointerEvents = "none";

  let copied = false;
  try {
    document.body.appendChild(textarea);
    textarea.focus();
    textarea.select();
    textarea.setSelectionRange(0, text.length);
    copied = typeof document.execCommand === "function" && Boolean(document.execCommand("copy"));
  } catch {
    copied = false;
  } finally {
    try {
      textarea.remove();
    } catch {
      // ignore
    }
    if (selection) {
      try {
        selection.removeAllRanges();
        for (const range of savedRanges) {
          selection.addRange(range);
        }
      } catch {
        // ignore
      }
    }
    try {
      activeEl?.focus?.({ preventScroll: true });
    } catch {
      // ignore
    }
  }
  if (copied) notifyTopicCopy(text);
  return copied;
}
