import { openUrl } from "@tauri-apps/plugin-opener";
import { getApiDarkTheme, openInAppForumPanel } from "./api";
import type { ExternalUrlSafetyTier } from "./cooked";
import type { ExternalLinkOpenMode } from "./types";

export type ExternalLinkOpenChoice = "inApp" | "system";

/**
 * 点击外链后的分流结果：
 * - blocked：安全拦截，不打开
 * - internal：站内链接，走应用内论坛窗口（调用方原有逻辑）
 * - prompt：弹确认框，由用户当场选内置 / 系统浏览器
 * - inApp：直接用内置浏览器打开（与 LinDo 共用登录态，可完成 LINUX DO OAuth 授权）
 * - system：直接用系统默认浏览器打开
 */
export type ExternalLinkAction = "blocked" | "internal" | "prompt" | ExternalLinkOpenChoice;

export function normalizeExternalLinkOpenMode(raw: unknown): ExternalLinkOpenMode {
  return raw === "inApp" || raw === "system" ? raw : "ask";
}

// 与 setApiDarkTheme 同款的模块级镜像：偏好由 App 持有并同步到这里，
// 深层组件（帖子阅读、用户卡）点击链接时直接读取，避免逐层透传 props。
let currentExternalLinkOpenMode: ExternalLinkOpenMode = "ask";

export function setExternalLinkOpenMode(mode: ExternalLinkOpenMode): void {
  currentExternalLinkOpenMode = normalizeExternalLinkOpenMode(mode);
}

export function getExternalLinkOpenMode(): ExternalLinkOpenMode {
  return currentExternalLinkOpenMode;
}

export function resolveExternalLinkAction(
  tier: ExternalUrlSafetyTier,
  mode: ExternalLinkOpenMode = currentExternalLinkOpenMode
): ExternalLinkAction {
  switch (tier) {
    case "BLOCKED":
      return "blocked";
    case "INTERNAL":
      return "internal";
    case "RISKY":
      // 风险链接永远先弹安全确认框，框内再选打开方式。
      return "prompt";
    case "TRUSTED":
    case "STANDARD":
      return mode === "ask" ? "prompt" : mode;
  }
}

/**
 * 按用户选择打开外链。内置打开失败（例如当前平台不支持）时回退系统浏览器，
 * 不能让点击悄悄丢失。
 */
export async function openExternalLinkWithChoice(
  url: string,
  choice: ExternalLinkOpenChoice
): Promise<void> {
  if (choice === "inApp") {
    try {
      await openInAppForumPanel(url, getApiDarkTheme(), { allowExternal: true });
      return;
    } catch {
      // fall through to system browser
    }
  }
  await openUrl(url);
}
