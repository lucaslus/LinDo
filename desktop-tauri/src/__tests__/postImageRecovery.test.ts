import { afterEach, describe, expect, it, vi } from "vitest";
import { observeCookedForumImages } from "../lib/forumMedia";

let cleanup: (() => void) | undefined;
let body: HTMLDivElement | undefined;

function readerImage() {
  body = document.body.appendChild(document.createElement("div"));
  body.innerHTML = '<a href="https://example.test/article"><img src="https://example.test/post.png" data-canonical-src="https://example.test/post.png" data-lindo-loading="1" class="lindo-img-loading" loading="lazy"></a>';
  const img = body.querySelector("img")!;
  Object.defineProperty(img, "complete", { configurable: true, value: false });
  Object.defineProperty(img, "naturalWidth", { configurable: true, value: 0 });
  img.getBoundingClientRect = () => new DOMRect(10, 10, 100, 100);
  cleanup = observeCookedForumImages(body);
  return { img, body, retry: () => body?.querySelector<HTMLButtonElement>(".lindo-retry-image") };
}

afterEach(() => {
  cleanup?.();
  body?.remove();
  cleanup = undefined;
  body = undefined;
  vi.useRealTimers();
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
});

describe("reader recovery for a stalled or failed post image", () => {
  it("reconciles a completed image on focus without replacing its URL", () => {
    vi.stubGlobal("IntersectionObserver", undefined);
    const hidden = vi.spyOn(document, "hidden", "get").mockReturnValue(true);
    const { img, retry } = readerImage();
    Object.defineProperty(img, "complete", { value: true });
    Object.defineProperty(img, "naturalWidth", { value: 700 });
    hidden.mockReturnValue(false);
    window.dispatchEvent(new Event("focus"));
    expect(img.classList.contains("lindo-img-loaded")).toBe(true);
    expect(img.getAttribute("src")).toBe("https://example.test/post.png");
    expect(retry()).toBeNull();
  });

  it("shows one manual retry outside the link, preserves the image and clears the button after recovery", () => {
    vi.stubGlobal("IntersectionObserver", undefined);
    vi.spyOn(document, "hidden", "get").mockReturnValue(false);
    const { img, body, retry } = readerImage();
    img.dispatchEvent(new Event("error"));
    expect(retry()?.textContent).toBe("重试图片");
    expect(retry()?.closest("a")).toBeNull();
    window.dispatchEvent(new Event("focus"));
    expect(body.querySelectorAll(".lindo-retry-image")).toHaveLength(1);
    retry()!.click();
    expect(body.querySelector("img")).toBe(img);
    expect(img.loading).toBe("eager");
    expect(img.getAttribute("src")).toBe("https://example.test/post.png");
    img.dispatchEvent(new Event("load"));
    expect(img.classList.contains("lindo-img-loaded")).toBe(true);
    expect(retry()).toBeNull();
  });

  it("offers recovery after a visible stall and cancels the timer on teardown", () => {
    vi.useFakeTimers();
    vi.stubGlobal("IntersectionObserver", undefined);
    vi.spyOn(document, "hidden", "get").mockReturnValue(false);
    const { retry } = readerImage();
    vi.advanceTimersByTime(12_000);
    expect(retry()).toBeTruthy();
    cleanup?.();
    window.dispatchEvent(new Event("focus"));
    vi.advanceTimersByTime(12_000);
    expect(retry()).toBeNull();
  });
});
