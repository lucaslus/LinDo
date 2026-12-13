import { afterEach, describe, expect, it, vi } from "vitest";
import { holdReaderOverflowAnchor, isReaderTailAppend } from "../lib/readerTailAnchor";

afterEach(() => { vi.unstubAllGlobals(); });

describe("WebView2 tail append anchoring", () => {
  const page = (id: number, ids: number[]) => ({ id, posts: ids.map(id => ({ id })) });
  const previous = { topic: 42, last: 3, count: 3 };
  it("only identifies appends after the previously visible page, not prepends or topic changes", () => {
    expect(isReaderTailAppend(previous, page(42, [1, 2, 3, 4]))).toBe(true);
    expect(isReaderTailAppend(previous, page(42, [0, 1, 2, 3]))).toBe(false);
    expect(isReaderTailAppend(previous, page(42, [1, 2, 3]))).toBe(false);
    expect(isReaderTailAppend(previous, page(7, [1, 2, 3, 4]))).toBe(false);
  });

  function makeFrames() {
    const callbacks = new Map<number, FrameRequestCallback>();
    let id = 0;
    vi.stubGlobal("requestAnimationFrame", (fn: FrameRequestCallback) => {
      callbacks.set(++id, fn);
      return id;
    });
    vi.stubGlobal("cancelAnimationFrame", (id: number) => callbacks.delete(id));
    return () => {
      const pending = [...callbacks.values()];
      callbacks.clear();
      pending.forEach(fn => fn(0));
    };
  }

  it("restores existing browser anchoring once layout stays stable", () => {
    const frame = makeFrames();
    const root = document.createElement("div");
    root.style.overflowAnchor = "auto";
    let height = 1000;
    Object.defineProperty(root, "scrollHeight", { get: () => height });
    holdReaderOverflowAnchor(root);
    expect(root.style.overflowAnchor).toBe("none");
    frame();
    height += 40;
    frame();
    frame();
    expect(root.style.overflowAnchor).toBe("none");
    frame();
    expect(root.style.overflowAnchor).toBe("auto");
  });

  it("restores anchoring on cleanup or after eight unstable frames", () => {
    const frame = makeFrames();
    const root = document.createElement("div");
    root.style.overflowAnchor = "auto";
    let height = 0;
    Object.defineProperty(root, "scrollHeight", { get: () => ++height });
    holdReaderOverflowAnchor(root)();
    expect(root.style.overflowAnchor).toBe("auto");
    holdReaderOverflowAnchor(root);
    for (let i = 0; i < 7; i++) frame();
    expect(root.style.overflowAnchor).toBe("none");
    frame();
    expect(root.style.overflowAnchor).toBe("auto");
  });
});
