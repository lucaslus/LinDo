import { beforeEach, describe, expect, it, vi } from "vitest";

const openUrlMock = vi.fn(async (_url: string) => {});
const openInAppForumPanelMock = vi.fn(async (_url: string, _isDark: boolean, _opts?: unknown) => {});

vi.mock("@tauri-apps/plugin-opener", () => ({
  openUrl: (url: string) => openUrlMock(url),
}));

vi.mock("../lib/api", () => ({
  getApiDarkTheme: () => true,
  openInAppForumPanel: (url: string, isDark: boolean, opts?: unknown) =>
    openInAppForumPanelMock(url, isDark, opts),
}));

import {
  normalizeExternalLinkOpenMode,
  openExternalLinkWithChoice,
  resolveExternalLinkAction,
} from "../lib/externalLinks";

describe("external link open mode — post link routing", () => {
  beforeEach(() => {
    openUrlMock.mockClear();
    openInAppForumPanelMock.mockClear();
    openInAppForumPanelMock.mockResolvedValue(undefined);
  });

  it("asks on every external link in ask mode, including trusted hosts", () => {
    expect(resolveExternalLinkAction("STANDARD", "ask")).toBe("prompt");
    expect(resolveExternalLinkAction("TRUSTED", "ask")).toBe("prompt");
  });

  it("opens directly in the configured browser in inApp/system modes", () => {
    expect(resolveExternalLinkAction("STANDARD", "inApp")).toBe("inApp");
    expect(resolveExternalLinkAction("TRUSTED", "inApp")).toBe("inApp");
    expect(resolveExternalLinkAction("STANDARD", "system")).toBe("system");
    expect(resolveExternalLinkAction("TRUSTED", "system")).toBe("system");
  });

  it("always prompts for risky links and never opens blocked or internal ones externally", () => {
    expect(resolveExternalLinkAction("RISKY", "inApp")).toBe("prompt");
    expect(resolveExternalLinkAction("RISKY", "system")).toBe("prompt");
    expect(resolveExternalLinkAction("BLOCKED", "inApp")).toBe("blocked");
    expect(resolveExternalLinkAction("INTERNAL", "system")).toBe("internal");
  });

  it("normalizes unknown persisted values back to ask", () => {
    expect(normalizeExternalLinkOpenMode("inApp")).toBe("inApp");
    expect(normalizeExternalLinkOpenMode("system")).toBe("system");
    expect(normalizeExternalLinkOpenMode(undefined)).toBe("ask");
    expect(normalizeExternalLinkOpenMode("banana")).toBe("ask");
  });

  it("opens in the shared-session in-app browser when the user picks it", async () => {
    await openExternalLinkWithChoice("https://example.com/oauth", "inApp");
    expect(openInAppForumPanelMock).toHaveBeenCalledWith("https://example.com/oauth", true, {
      allowExternal: true,
    });
    expect(openUrlMock).not.toHaveBeenCalled();
  });

  it("falls back to the system browser if the in-app browser cannot open", async () => {
    openInAppForumPanelMock.mockRejectedValueOnce(new Error("unsupported"));
    await openExternalLinkWithChoice("https://example.com/oauth", "inApp");
    expect(openUrlMock).toHaveBeenCalledWith("https://example.com/oauth");
  });

  it("opens in the system browser when the user picks it", async () => {
    await openExternalLinkWithChoice("https://example.com/page", "system");
    expect(openUrlMock).toHaveBeenCalledWith("https://example.com/page");
    expect(openInAppForumPanelMock).not.toHaveBeenCalled();
  });
});
