// @contract
// Owned state:    none (shared pure UI primitives & helper functions breaking cross-screen import cycles)
// Inputs/Events:  PanelRightToggleIcon, SubLoadErrorState, classifyVerifyRecoveryError, resolveVerifyRecoveryLabel, sanitizeDesktopUpdateNotes
// Forbidden:      importing from DiscoverScreen, MessagesScreen, UpdateNotice, or UserAndMediaModals
// Log tag:        [desktop.screens.shared]
// Targeted test:  scripts/fast-verify.sh --desktop-ts-only

import React from "react";
import { SiteError } from "../lib/session/desktopSessionContext";
import { forumRecoveryAction, shouldOfferManualVerifyEscape } from "../lib/verificationStatus";

export const PanelRightToggleIcon: React.FC<{ collapsed?: boolean; size?: number }> = ({
  collapsed = false,
  size = 16,
}) => (
  <svg
    width={size}
    height={size}
    viewBox="0 0 24 24"
    fill="none"
    aria-hidden="true"
  >
    <path
      d={
        collapsed
          ? "M5 4 H19 C20.1 4 21 4.9 21 6 V18 C21 19.1 20.1 20 19 20 H5 C3.9 20 3 19.1 3 18 V6 C3 4.9 3.9 4 5 4 Z M15 4 V20 M10 15 L7 12 L10 9"
          : "M5 4 H19 C20.1 4 21 4.9 21 6 V18 C21 19.1 20.1 20 19 20 H5 C3.9 20 3 19.1 3 18 V6 C3 4.9 3.9 4 5 4 Z M15 4 V20 M8 9 L11 12 L8 15"
      }
      stroke="currentColor"
      strokeWidth={1.85}
      strokeLinecap="round"
      strokeLinejoin="round"
    />
  </svg>
);

export type SubLoadErrorState = {
  message: string;
  needsVerify: boolean;
  retryAfterMs?: number;
  isRateLimited?: boolean;
};

export function classifyVerifyRecoveryError(err: unknown, fallbackMessage: string): SubLoadErrorState {
  const message =
    err instanceof Error && err.message.trim()
      ? err.message.trim()
      : typeof (err as any)?.message === "string" && String((err as any).message).trim()
        ? String((err as any).message).trim()
        : fallbackMessage;
  const isSiteErr = err instanceof SiteError;
  const needsVerify =
    Boolean(forumRecoveryAction(message)) ||
    (isSiteErr && (err.isVerification || err.isChallenge429 || err.retryReadAfterVerification)) ||
    shouldOfferManualVerifyEscape({
      message,
      isChallenge429: isSiteErr ? err.isChallenge429 : undefined,
    });
  const retryAfterMs = isSiteErr && err.retryAfterMs > 0 ? err.retryAfterMs : 0;
  const isRateLimited = isSiteErr && (err.status === 429 || retryAfterMs > 0);
  return { message, needsVerify, retryAfterMs, isRateLimited };
}

export function resolveVerifyRecoveryLabel(err: SubLoadErrorState | null): string | null {
  if (!err) return null;
  return forumRecoveryAction(err.message) ?? (err.needsVerify ? "去验证" : null);
}

/* ==================== 客户端更新日志清洗 ==================== */
export function sanitizeDesktopUpdateNotes(rawNotes: string[]): string[] {
  const out: string[] = [];
  for (const raw of rawNotes) {
    const trimmed = raw.trim();
    const lower = trimmed.toLowerCase();
    if (
      !trimmed ||
      trimmed.startsWith("#") ||
      trimmed.startsWith("```") ||
      trimmed.startsWith("---") ||
      lower.includes("full changelog") ||
      lower.includes("what's changed") ||
      lower.includes("new contributors") ||
      lower.includes("made their first contribution")
    ) {
      continue;
    }
    const cleaned = trimmed
      .replace(/^[-*•]\s+/, "")
      .replace(/^\d+\.\s+/, "")
      .replace(/\[([^\]]+)\]\(https?:\/\/[^)\s]+\)/g, "$1")
      .replace(/\s+by\s+@\S+\s+in\s+https?:\/\/\S+/gi, "")
      .replace(/https?:\/\/\S+/gi, "")
      .replace(/\*\*|__|`/g, "")
      .trim()
      .replace(/[:：\-·]+$/, "")
      .trim();
    if (!cleaned || /^chore\(release\)/i.test(cleaned)) continue;
    if (!out.includes(cleaned)) {
      out.push(cleaned);
      if (out.length >= 6) break;
    }
  }
  return out;
}
