// @vitest-environment jsdom
import React, { act } from "react";
import { createRoot, type Root } from "react-dom/client";
import { afterEach, describe, expect, it } from "vitest";
import { SearchResultLruCache, useImeSearchInput, type UseImeSearchInputResult } from "../lib/imeSearch";

(globalThis as Record<string, unknown>).IS_REACT_ACT_ENVIRONMENT = true;

let activeRoot: Root | null = null;
let activeHost: HTMLDivElement | null = null;

function mountImeHook(initialValue = "") {
  let latest!: UseImeSearchInputResult;
  function Harness() {
    latest = useImeSearchInput(initialValue);
    return React.createElement("input", { ...latest.inputProps });
  }
  activeHost = document.createElement("div");
  document.body.appendChild(activeHost);
  activeRoot = createRoot(activeHost);
  act(() => {
    activeRoot!.render(React.createElement(Harness));
  });
  return {
    get state() {
      return latest;
    },
    input: activeHost.querySelector("input")!,
  };
}

function setInputValue(input: HTMLInputElement, value: string): void {
  const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value")!.set!;
  setter.call(input, value);
}

describe("IME-aware search query hook & LRU cache (PC)", () => {
  afterEach(() => {
    if (activeRoot) {
      act(() => activeRoot!.unmount());
      activeRoot = null;
    }
    if (activeHost) {
      activeHost.remove();
      activeHost = null;
    }
  });

  it("freezes committedValue while Pinyin IME is composing and commits cleanly on compositionend (Chrome order)", () => {
    const h = mountImeHook("");

    act(() => {
      h.state.inputProps.onCompositionStart();
      h.state.inputProps.onChange({ target: { value: "h" } } as React.ChangeEvent<HTMLInputElement>);
    });
    expect(h.state.inputValue).toBe("h");
    expect(h.state.committedValue).toBe("");

    act(() => {
      h.state.inputProps.onChange({ target: { value: "huan'cun" } } as React.ChangeEvent<HTMLInputElement>);
    });
    expect(h.state.inputValue).toBe("huan'cun");
    expect(h.state.committedValue).toBe("");

    // Chrome order: final onChange("缓存") arrives before compositionend
    act(() => {
      h.state.inputProps.onChange({ target: { value: "缓存" } } as React.ChangeEvent<HTMLInputElement>);
    });
    expect(h.state.committedValue).toBe("");
    act(() => {
      setInputValue(h.input, "缓存");
      h.state.inputProps.onCompositionEnd({ currentTarget: h.input } as React.CompositionEvent<HTMLInputElement>);
    });
    expect(h.state.inputValue).toBe("缓存");
    expect(h.state.committedValue).toBe("缓存");
  });

  it("handles macOS WKWebView order where compositionend fires BEFORE final onChange", () => {
    const h = mountImeHook("antigravity");

    act(() => {
      h.state.inputProps.onCompositionStart();
      h.state.inputProps.onChange({ target: { value: "antigravityhuan'cun" } } as React.ChangeEvent<HTMLInputElement>);
    });
    expect(h.state.committedValue).toBe("antigravity");

    act(() => {
      setInputValue(h.input, "antigravity缓存");
      h.state.inputProps.onCompositionEnd({ currentTarget: h.input } as React.CompositionEvent<HTMLInputElement>);
    });
    expect(h.state.committedValue).toBe("antigravity缓存");
    act(() => {
      h.state.inputProps.onChange({ target: { value: "antigravity缓存" } } as React.ChangeEvent<HTMLInputElement>);
    });
    expect(h.state.committedValue).toBe("antigravity缓存");
  });

  it("updates immediately when typing non-IME text or clearing programmatically", () => {
    const h = mountImeHook("");

    act(() => {
      h.state.inputProps.onChange({ target: { value: "codex" } } as React.ChangeEvent<HTMLInputElement>);
    });
    expect(h.state.inputValue).toBe("codex");
    expect(h.state.committedValue).toBe("codex");

    act(() => {
      h.state.inputProps.onCompositionStart();
      h.state.inputProps.onChange({ target: { value: "codexnihao" } } as React.ChangeEvent<HTMLInputElement>);
      h.state.setDirect("");
    });
    expect(h.state.inputValue).toBe("");
    expect(h.state.committedValue).toBe("");
  });

  it("caches recent search responses with TTL and LRU eviction", () => {
    const cache = new SearchResultLruCache<string>(2, 60_000);
    cache.set("k1", "v1", 1000);
    cache.set("k2", "v2", 1010);
    expect(cache.get("k1", 1020)).toBe("v1"); // touches k1 -> k2 becomes LRU

    cache.set("k3", "v3", 1030); // evicts k2
    expect(cache.get("k2", 1040)).toBeUndefined();
    expect(cache.get("k1", 1040)).toBe("v1");
    expect(cache.get("k3", 1040)).toBe("v3");

    // Expires after TTL
    expect(cache.get("k1", 70_000)).toBeUndefined();
  });
});
