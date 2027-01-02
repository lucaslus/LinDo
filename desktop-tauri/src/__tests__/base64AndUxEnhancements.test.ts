import React, { act } from "react";
import { createRoot, type Root } from "react-dom/client";
import { afterEach, describe, expect, it, vi } from "vitest";
import {
  detectBase64SnippetsFromHtml,
  detectBase64SnippetsFromText,
  tryDecodeBase64Token,
} from "../lib/base64Text";
import { buildDiscourseSearchQuery } from "../lib/search/api";
import { resolveUiVisualMode } from "../lib/uiVisualMode";
import {
  AvatarContextMenuProvider,
  openAvatarContextMenu,
} from "../features/pc-only/avatarContextMenu";
import { handleBoostEmojiErrorCapture } from "../components/reader/readerSections";

vi.mock("../lib/clipboard", () => ({
  copyTextSafely: vi.fn(async () => true),
}));

describe("LD-157 Base64 cipher detector & decoder", () => {
  it("decodes standard & URL-safe Base64 for URLs, Chinese text, and contact handles", () => {
    const urlEncoded = "aHR0cHM6Ly9saW51eC5kby90L3RvcGljLzMzMjg5NDM=";
    expect(tryDecodeBase64Token(urlEncoded)).toBe("https://linux.do/t/topic/3328943");

    // Genuine UTF-8 Base64 for "真诚 · 友善 · 团结 · 专业"
    const zhBytes = new TextEncoder().encode("真诚 · 友善 · 团结 · 专业");
    const zhEncoded = btoa(String.fromCharCode(...zhBytes));
    const zhHits = detectBase64SnippetsFromText(`联系方式与暗号：${zhEncoded}`);
    expect(zhHits).toHaveLength(1);
    expect(zhHits[0]?.decoded).toContain("真诚");
    expect(zhHits[0]?.isUrl).toBe(false);

    const html = `<p>资源地址：<code>${urlEncoded}</code></p><p><a href="https://linux.do/uploads/${urlEncoded}">附件</a></p>`;
    const htmlHits = detectBase64SnippetsFromHtml(html);
    expect(htmlHits).toHaveLength(1);
    expect(htmlHits[0]?.decoded).toBe("https://linux.do/t/topic/3328943");
    expect(htmlHits[0]?.isUrl).toBe(true);
  });

  it("rejects SHA-256 hex hashes, camelCase code identifiers, plain words, and URL path segments", () => {
    expect(
      detectBase64SnippetsFromText(
        "SHA256: 5b440363d3a006faa0ac2c03ba092965ddc5ebfe011ca9de2b8933333e001dc4"
      )
    ).toEqual([]);
    expect(
      detectBase64SnippetsFromText(
        "Component TopicReaderFloatingBottomActions and CommunityCustomizationPreferences"
      )
    ).toEqual([]);
    expect(
      detectBase64SnippetsFromText(
        "Visit https://example.com/aHR0cHM6Ly9saW51eC5kby90L3RvcGljLzMzMjg5NDM= directly"
      )
    ).toEqual([]);
    expect(
      detectBase64SnippetsFromText(
        "Query https://example.com/oauth?token=aHR0cHM6Ly9saW51eC5kby90L3RvcGljLzMzMjg5NDM=&state=1#aHR0cHM6Ly9saW51eC5kby90L3RvcGljLzMzMjg5NDM="
      )
    ).toEqual([]);
    // Double-escaped HTML entity &amp;lt; must not double-decode into an HTML tag before stripping
    const entityHtml = `<p>&amp;lt;not-a-tag&amp;gt; aHR0cHM6Ly9saW51eC5kby90L3RvcGljLzMzMjg5NDM=</p><p><a href="https://example.com">https://example.com/aHR0cHM6Ly9saW51eC5kby90L3RvcGljLzMzMjg5NDM=</a></p>`;
    const entityHits = detectBase64SnippetsFromHtml(entityHtml);
    expect(entityHits).toHaveLength(1);
    expect(entityHits[0]?.decoded).toBe("https://linux.do/t/topic/3328943");
  });
});

describe("#63 Boost broken emoji image fallback", () => {
  it("hides broken emoji img and inserts native alt unicode span once without shortcode leak", () => {
    const wrapper = document.createElement("span");
    wrapper.innerHTML = `<img class="emoji" src="https://linux.do/broken.png" alt="🫠"><img class="emoji" src="https://linux.do/custom.png" alt=":custom_only:">`;
    const [unicodeImg, shortcodeImg] = Array.from(wrapper.querySelectorAll("img"));

    handleBoostEmojiErrorCapture({ target: unicodeImg } as unknown as React.SyntheticEvent<HTMLElement>);
    handleBoostEmojiErrorCapture({ target: unicodeImg } as unknown as React.SyntheticEvent<HTMLElement>);
    expect(unicodeImg.getAttribute("data-lindo-icon-error")).toBe("1");
    const fallbacks = wrapper.querySelectorAll(".lindo-boost-emoji-fallback");
    expect(fallbacks).toHaveLength(1);
    expect(fallbacks[0]?.textContent).toBe("🫠");

    handleBoostEmojiErrorCapture({ target: shortcodeImg } as unknown as React.SyntheticEvent<HTMLElement>);
    expect(shortcodeImg.getAttribute("data-lindo-icon-error")).toBe("1");
    expect(wrapper.querySelectorAll(".lindo-boost-emoji-fallback")).toHaveLength(1);
  });
});

describe("LD-161 Discourse search sort orders & LD-131 / LD-050 visual mode flags", () => {
  it("appends order:latest_topic and order:read cleanly in search queries", () => {
    expect(buildDiscourseSearchQuery("Claude", "latest_topic")).toBe("Claude order:latest_topic");
    expect(buildDiscourseSearchQuery("MCP", "read", { inTitle: true })).toBe(
      "MCP in:title order:read"
    );
  });

  it("defaults hideAvatars and focusScrollAutoHide to falsy and enables them explicitly", () => {
    const defMode = resolveUiVisualMode("standard", false, true);
    expect(Boolean(defMode.hideAvatars)).toBe(false);
    expect(Boolean(defMode.focusScrollAutoHide)).toBe(false);

    const activeMode = resolveUiVisualMode("standard", false, true, true, {
      hideAvatars: true,
      focusScrollAutoHide: true,
    });
    expect(activeMode.hideAvatars).toBe(true);
    expect(activeMode.focusScrollAutoHide).toBe(true);
  });
});

describe("LD-173 PC-only right-click avatar context menu", () => {
  let root: Root | null = null;
  let host: HTMLDivElement | null = null;

  afterEach(() => {
    if (root) {
      act(() => {
        root!.unmount();
      });
      root = null;
    }
    if (host) {
      host.remove();
      host = null;
    }
  });

  it("opens portaled menu on avatar right-click and copies user ID or display name", async () => {
    const notices: string[] = [];
    host = document.createElement("div");
    document.body.appendChild(host);
    root = createRoot(host);
    act(() => {
      root!.render(
        React.createElement(
          AvatarContextMenuProvider,
          { onNotify: (msg: string) => { notices.push(msg); } },
          React.createElement("button", {
            "data-testid": "avatar-trigger",
            onContextMenu: (e: React.MouseEvent) => {
              openAvatarContextMenu(e, { username: "neo", displayName: "Neo Admin" });
            },
          })
        )
      );
    });

    const trigger = host.querySelector('[data-testid="avatar-trigger"]') as HTMLButtonElement;
    expect(trigger).toBeTruthy();
    act(() => {
      trigger.dispatchEvent(
        new MouseEvent("contextmenu", { bubbles: true, cancelable: true, clientX: 120, clientY: 160 })
      );
    });

    const menu = document.body.querySelector('[data-testid="pc-avatar-context-menu"]');
    expect(menu).toBeTruthy();
    const items = Array.from(menu!.querySelectorAll("button"));
    expect(items.some((b) => b.textContent?.includes("复制用户 ID (neo)"))).toBe(true);
    expect(items.some((b) => b.textContent?.includes("复制名称 (Neo Admin)"))).toBe(true);

    const copyIdBtn = items.find((b) => b.textContent?.includes("复制用户 ID (neo)"))!;
    await act(async () => {
      copyIdBtn.click();
    });
    expect(notices).toContain("已复制用户 ID：neo");
  });
});
