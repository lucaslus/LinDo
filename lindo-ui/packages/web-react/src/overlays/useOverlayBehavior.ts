import { useEffect, useRef, type RefObject } from "react";

const overlayStack: symbol[] = [];
let scrollLockCount = 0;
let savedBodyOverflow: string | null = null;
let savedHtmlOverflow: string | null = null;
let savedHtmlOverscroll: string | null = null;
const inertRefCounts = new Map<HTMLElement, { count: number; hadInert: boolean }>();

function isInertExempt(el: HTMLElement): boolean {
  return (
    el.hasAttribute("data-lindo-inert-exempt") &&
    el.getAttribute("data-lindo-inert-exempt") !== "false"
  );
}

function hasInertExemptDescendant(el: HTMLElement): boolean {
  return (
    el.querySelector('[data-lindo-inert-exempt]:not([data-lindo-inert-exempt="false"])') !== null
  );
}

function markElementOrNonExemptChildren(
  el: HTMLElement,
  container: HTMLElement,
  marked: HTMLElement[]
): void {
  if (el === container || el.contains(container)) return;
  if (el.tagName === "SCRIPT" || el.tagName === "STYLE") return;
  if (isInertExempt(el)) return;
  if (hasInertExemptDescendant(el)) {
    for (const child of Array.from(el.children)) {
      if (child instanceof HTMLElement) {
        markElementOrNonExemptChildren(child, container, marked);
      }
    }
    return;
  }
  const entry = inertRefCounts.get(el);
  if (entry) {
    entry.count += 1;
  } else {
    inertRefCounts.set(el, { count: 1, hadInert: el.hasAttribute("inert") });
    el.setAttribute("inert", "");
  }
  marked.push(el);
}

function acquireBackgroundInert(container: HTMLElement | null): HTMLElement[] {
  if (!container || typeof document === "undefined") return [];
  const marked: HTMLElement[] = [];
  // Walk up from `container` to `document.body`, marking sibling subtrees at each ancestor level
  // so both document.body Portals AND inline non-portal overlays cleanly inert the background
  // without inerting themselves or `data-lindo-inert-exempt` hosts (e.g. Windows caption controls / toasts).
  let current: HTMLElement | null = container;
  while (current && current !== document.body && current.parentElement) {
    const parent: HTMLElement = current.parentElement;
    for (const sibling of Array.from(parent.children)) {
      if (!(sibling instanceof HTMLElement)) continue;
      if (sibling === current || sibling.contains(container)) continue;
      markElementOrNonExemptChildren(sibling, container, marked);
    }
    current = parent;
  }
  return marked;
}

function releaseBackgroundInert(marked: HTMLElement[]): void {
  for (const child of marked) {
    const entry = inertRefCounts.get(child);
    if (!entry) continue;
    entry.count -= 1;
    if (entry.count <= 0) {
      inertRefCounts.delete(child);
      if (!entry.hadInert && child.isConnected) {
        child.removeAttribute("inert");
      }
    }
  }
}

const FOCUSABLE_SELECTOR = [
  'a[href]',
  'button:not([disabled])',
  'input:not([disabled]):not([type="hidden"])',
  'select:not([disabled])',
  'textarea:not([disabled])',
  '[tabindex]:not([tabindex="-1"])',
].join(",");

function isElementVisibleForFocus(el: HTMLElement): boolean {
  if (el.hasAttribute("disabled") || el.hasAttribute("hidden")) return false;
  if (el.getAttribute("aria-hidden") === "true") return false;
  if (el.closest('[hidden], [inert], [aria-hidden="true"]')) return false;
  if (typeof window !== "undefined" && typeof window.getComputedStyle === "function") {
    // Walk the full ancestor chain so descendants inside a `display: none` or `visibility: hidden`
    // ancestor are never treated as focusable trap candidates.
    let cur: HTMLElement | null = el;
    while (cur) {
      const style = window.getComputedStyle(cur);
      if (style.display === "none" || style.visibility === "hidden") return false;
      cur = cur.parentElement;
    }
  }
  return true;
}

function getFocusableElements(container: HTMLElement): HTMLElement[] {
  return Array.from(container.querySelectorAll<HTMLElement>(FOCUSABLE_SELECTOR)).filter(
    isElementVisibleForFocus
  );
}

export interface UseOverlayBehaviorOptions {
  readonly open: boolean;
  readonly onClose: () => void;
  readonly containerRef: RefObject<HTMLElement | null>;
  readonly closeOnEscape?: boolean;
  readonly lockScroll?: boolean;
  readonly trapFocus?: boolean;
}

/**
 * Shared overlay accessibility & lifecycle engine for LindoModalShell, LindoBottomSheet,
 * LindoImageLightbox, LindoPopoverMenu, LindoSelect, and LindoDatePicker:
 * - LIFO Escape stack: pressing Escape ONLY closes the topmost open overlay or popover
 * - Dual-root (`body` + `html`) scroll lock with reference counting across stacked overlays
 * - Visibility-aware Focus Trap (skips `hidden`/`inert`/`display:none`/`visibility:hidden`)
 * - Topmost-only focus restoration so closing a background overlay never steals focus from a higher layer
 */
export function useOverlayBehavior({
  open,
  onClose,
  containerRef,
  closeOnEscape = true,
  lockScroll = true,
  trapFocus = true,
}: UseOverlayBehaviorOptions): void {
  const onCloseRef = useRef(onClose);
  onCloseRef.current = onClose;
  const closeOnEscapeRef = useRef(closeOnEscape);
  closeOnEscapeRef.current = closeOnEscape;
  const trapFocusRef = useRef(trapFocus);
  trapFocusRef.current = trapFocus;

  // Independent scroll-lock effect so toggling `lockScroll` never tears down or re-orders `overlayStack`.
  useEffect(() => {
    if (!open || !lockScroll || typeof document === "undefined") return;
    if (scrollLockCount === 0) {
      savedBodyOverflow = document.body.style.overflow;
      savedHtmlOverflow = document.documentElement.style.overflow;
      savedHtmlOverscroll = document.documentElement.style.overscrollBehavior;
      document.body.style.overflow = "hidden";
      document.documentElement.style.overflow = "hidden";
      document.documentElement.style.overscrollBehavior = "none";
    }
    scrollLockCount += 1;
    return () => {
      scrollLockCount = Math.max(0, scrollLockCount - 1);
      if (scrollLockCount === 0) {
        document.body.style.overflow = savedBodyOverflow ?? "";
        document.documentElement.style.overflow = savedHtmlOverflow ?? "";
        document.documentElement.style.overscrollBehavior = savedHtmlOverscroll ?? "";
        savedBodyOverflow = null;
        savedHtmlOverflow = null;
        savedHtmlOverscroll = null;
      }
    };
  }, [open, lockScroll]);

  useEffect(() => {
    if (!open || typeof document === "undefined") return;

    const token = Symbol("lindo-overlay");
    overlayStack.push(token);

    const previouslyFocused = document.activeElement instanceof HTMLElement ? document.activeElement : null;
    const initialTrapFocus = trapFocusRef.current;

    const container = containerRef.current;
    const inertSiblings = initialTrapFocus ? acquireBackgroundInert(container) : [];

    // Move focus into dialog container if focus is currently outside it
    if (initialTrapFocus && container && !container.contains(document.activeElement)) {
      const focusables = getFocusableElements(container);
      const target = focusables[0] ?? container;
      target.focus({ preventScroll: true });
    }

    const handleKeyDown = (e: KeyboardEvent) => {
      // Only the topmost overlay/popover handles Escape and Tab focus trapping
      if (overlayStack[overlayStack.length - 1] !== token) return;

      if (e.key === "Escape" && closeOnEscapeRef.current) {
        e.preventDefault();
        e.stopPropagation();
        onCloseRef.current();
        return;
      }

      if (e.key === "Tab" && trapFocusRef.current && containerRef.current) {
        const focusables = getFocusableElements(containerRef.current);
        if (focusables.length === 0) {
          e.preventDefault();
          containerRef.current.focus({ preventScroll: true });
          return;
        }
        const first = focusables[0];
        const last = focusables[focusables.length - 1];
        const active = document.activeElement;
        if (e.shiftKey) {
          if (active === first || !containerRef.current.contains(active)) {
            e.preventDefault();
            last.focus();
          }
        } else if (active === last || !containerRef.current.contains(active)) {
          e.preventDefault();
          first.focus();
        }
      }
    };

    document.addEventListener("keydown", handleKeyDown);

    return () => {
      document.removeEventListener("keydown", handleKeyDown);
      releaseBackgroundInert(inertSiblings);
      const wasTopmost = overlayStack[overlayStack.length - 1] === token;
      const idx = overlayStack.lastIndexOf(token);
      if (idx >= 0) overlayStack.splice(idx, 1);

      // Only restore focus when closing the topmost layer so background unmounts never steal focus from an active overlay
      if (
        trapFocusRef.current &&
        wasTopmost &&
        previouslyFocused &&
        previouslyFocused.isConnected &&
        typeof previouslyFocused.focus === "function"
      ) {
        previouslyFocused.focus({ preventScroll: true });
      }
    };
  }, [open, containerRef]);
}
