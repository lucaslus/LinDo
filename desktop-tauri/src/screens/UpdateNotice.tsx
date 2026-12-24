// @contract
// Owned state:    none (update banner, beta confirm, update modal, external link safety, site badges wall)
// Inputs/Events:  DesktopUpdateNotice, BetaUpdateConfirmModal, DesktopUpdateModal, ExternalLinkSafetyModal, SiteBadgesModal
// Forbidden:      auto-opening untrusted external URLs without confirmation
// Log tag:        [desktop.screens.update_notice]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/updatePrompt.test.ts

import { openUrl } from "@tauri-apps/plugin-opener";
import React,{ useDeferredValue, useEffect, useMemo, useRef, useState } from "react";
import { CopyFeature } from "../components/FeatureControls";
import {
LinDoIcons
} from "../components/LinDoIcons";
import {
fetchSiteBadges,
mapSiteBadgeList
} from "../lib/api";
import { copyTextSafely } from "../lib/clipboard";
import {
type ExternalUrlAssessment
} from "../lib/cooked";
import {
getEffectiveDesktopAppVersion
} from "../lib/diagnostics";
import { isImeComposingEvent } from "../lib/imeGuard";
import { useImeSearchInput } from "../lib/imeSearch";
import {
formatCompactCount
} from "../lib/palette";
import type {
DesktopUpdateInfo,
GrantedBadge,
UpdateProgressPayload
} from "../lib/types";

import {
  classifyVerifyRecoveryError,
  resolveVerifyRecoveryLabel,
  sanitizeDesktopUpdateNotes,
  type SubLoadErrorState,
} from "./screenSharedPrimitives";
import { OfficialBadgeIcon } from "./sharedUi";

export function DesktopUpdateNotice({ version, onView, onLater }: {
  version: string;
  onView: () => void;
  onLater: () => void;
}) {
  const [hovered, setHovered] = useState(false);
  const [focused, setFocused] = useState(false);
  useEffect(() => {
    if (hovered || focused) return;
    const timer = window.setTimeout(onLater, 15_000);
    return () => window.clearTimeout(timer);
  }, [hovered, focused, onLater]);

  return (
    <aside aria-label="版本更新" onPointerEnter={() => setHovered(true)} onPointerLeave={() => setHovered(false)}
      onFocus={() => setFocused(true)} onBlur={event => setFocused(event.currentTarget.contains(event.relatedTarget))}
      className="fixed bottom-5 left-1/2 z-30 flex w-max max-w-[calc(100%_-_1.5rem)] -translate-x-1/2 items-center gap-2 rounded-2xl border border-[var(--hairline)] bg-[var(--card-surface)] px-3 py-1.5 shadow-lg sm:left-24 sm:translate-x-0">
      <span aria-hidden="true" className="text-[var(--active-chip-text)]"><LinDoIcons.Download size={17} /></span>
      <span role="status" className="text-[13px] font-semibold">发现新版本 v{version}</span>
      <button type="button" onClick={onView} className="lindo-interactive h-9 shrink-0 rounded-lg px-2 text-[13px] font-semibold text-[var(--active-chip-text)]">查看</button>
      <button type="button" onClick={onLater} className="lindo-interactive h-9 shrink-0 rounded-lg px-2 text-[13px] text-[var(--ink-secondary)]">稍后</button>
    </aside>
  );
}

export const BetaUpdateConfirmModal: React.FC<{
  onCancel: () => void;
  onConfirm: () => void;
}> = ({ onCancel, onConfirm }) => (
  <div
    className="fixed inset-0 z-[1200] flex items-center justify-center bg-black/56 p-4"
    onClick={onCancel}
  >
    <div
      role="dialog"
      aria-modal="true"
      aria-labelledby="beta-update-confirm-title"
      className="w-[384px] max-w-full overflow-hidden rounded-[14px] shadow-2xl"
      style={{
        backgroundColor: "var(--card-surface)",
        border: "0.5px solid var(--hairline)",
      }}
      onClick={(e) => e.stopPropagation()}
    >
      <div className="lindo-hairline-b flex h-[46px] items-center justify-between gap-2 px-4">
        <div className="flex min-w-0 items-baseline gap-2">
          <span
            id="beta-update-confirm-title"
            className="truncate text-[14.5px] font-semibold"
            style={{ color: "var(--ink-primary)" }}
          >
            体验 Beta 测试版
          </span>
          <span className="shrink-0 text-[12px] tabular-nums" style={{ color: "var(--ink-tertiary)" }}>
            v{getEffectiveDesktopAppVersion()}
          </span>
        </div>
        <div className="flex shrink-0 items-center gap-0.5">
          <CopyFeature id="beta" />
          <button
            type="button"
            title="关闭"
            aria-label="关闭"
            onClick={onCancel}
            className="lindo-interactive lindo-feature-icon"
          >
            <LinDoIcons.Close size={16} />
          </button>
        </div>
      </div>

      <div className="px-4 py-3.5">
        <p className="text-[13px] leading-[1.62]" style={{ color: "var(--ink-secondary)" }}>
          抢先体验尚未正式发布的新功能与问题修复。测试版仅在此手动检查获取，不会触发全局更新打扰；正式版发布后可随时平滑覆盖升级，不影响现有账号与本地数据。
        </p>

        <div className="lindo-settings-actions">
          <button type="button" onClick={onCancel} className="lindo-settings-button">
            取消
          </button>
          <button type="button" onClick={onConfirm} className="lindo-settings-button is-primary">
            检查 Beta 版本
          </button>
        </div>
      </div>
    </div>
  </div>
);

export const DesktopUpdateModal: React.FC<{
  info: DesktopUpdateInfo;
  isBeta?: boolean;
  installing: boolean;
  progress: UpdateProgressPayload | null;
  error: string | null;
  onStartInstall: () => void;
  onClose: () => void;
}> = ({ info, isBeta = false, installing, progress, error, onStartInstall, onClose }) => {
  const cleanNotes = useMemo(() => sanitizeDesktopUpdateNotes(info.notes || []), [info.notes]);
  const pct = Math.max(2, Math.min(100, progress?.percent ?? 2));
  const fallbackReleaseUrl =
    info.dmgUrl || info.zipUrl || "https://github.com/lucaslus/LinDo/releases";

  return (
    <div
      className="fixed inset-0 z-[1200] flex items-center justify-center bg-black/56 p-4"
      onClick={() => {
        if (!installing) onClose();
      }}
    >
      <div
        role="dialog"
        aria-modal="true"
        aria-labelledby="desktop-update-title"
        className="w-[384px] max-w-full overflow-hidden rounded-[14px] shadow-2xl"
        style={{
          backgroundColor: "var(--card-surface)",
          border: "0.5px solid var(--hairline)",
        }}
        onClick={(e) => e.stopPropagation()}
      >
        <div className="lindo-hairline-b flex h-[46px] items-center justify-between gap-2 px-4">
          <div
            id="desktop-update-title"
            className="flex min-w-0 items-center gap-2 text-[14.5px] font-semibold"
            style={{ color: "var(--ink-primary)" }}
          >
            <span className="truncate">
              {isBeta ? `Beta 测试版 v${info.latestVersion}` : `发现新版本 v${info.latestVersion}`}
            </span>
            {isBeta && (
              <span
                className="shrink-0 rounded px-1.5 py-0.5 text-[10px] font-semibold leading-none"
                style={{
                  backgroundColor: "var(--active-chip-bg)",
                  color: "var(--active-chip-text)",
                }}
              >
                BETA
              </span>
            )}
          </div>
          <div className="flex shrink-0 items-center gap-0.5">
            <button
              type="button"
              title="在浏览器查看发布页"
              aria-label="在浏览器查看发布页"
              onClick={() => openUrl(fallbackReleaseUrl)}
              className="lindo-interactive lindo-feature-icon"
            >
              <LinDoIcons.ExternalLink size={15} />
            </button>
            <button
              type="button"
              title="关闭"
              aria-label="关闭"
              disabled={installing}
              onClick={onClose}
              className="lindo-interactive lindo-feature-icon disabled:opacity-35 disabled:cursor-default"
            >
              <LinDoIcons.Close size={16} />
            </button>
          </div>
        </div>

        <div className="px-4 py-3.5">
          <div className="text-[12px] tabular-nums" style={{ color: "var(--ink-tertiary)" }}>
            当前版本 v{info.currentVersion}
          </div>

          {cleanNotes.length > 0 && (
            <div
              className="lindo-scroll mt-2.5 max-h-[168px] space-y-1.5 pt-2.5 text-[13px] leading-[1.58]"
              style={{
                borderTop: "0.5px solid var(--hairline-soft)",
                color: "var(--ink-secondary)",
              }}
            >
              {cleanNotes.map((line, idx) => (
                <div key={idx} className="flex items-start gap-2">
                  <span
                    className="mt-[8px] h-1 w-1 shrink-0 rounded-full"
                    style={{ backgroundColor: "var(--ink-tertiary)" }}
                  />
                  <span>{line}</span>
                </div>
              ))}
            </div>
          )}

          {installing && (
            <div className="mt-3.5 space-y-1.5">
              <div className="flex items-center justify-between text-[12px]">
                <span className="truncate" style={{ color: "var(--ink-secondary)" }}>
                  {pct >= 96
                    ? "正在校验与安装…"
                    : isBeta
                      ? "正在下载 Beta 测试版…"
                      : "正在下载更新…"}
                </span>
                <span
                  className="ml-2 shrink-0 font-medium tabular-nums"
                  style={{ color: "var(--ink-primary)" }}
                >
                  {pct}%
                </span>
              </div>
              <div
                className="h-[3px] w-full overflow-hidden rounded-full"
                style={{ backgroundColor: "var(--subtle-surface)" }}
              >
                <div
                  className="h-full rounded-full transition-[width] duration-150 ease-out"
                  style={{
                    width: `${pct}%`,
                    backgroundColor: "var(--brand-gold)",
                  }}
                />
              </div>
            </div>
          )}

          {error && (
            <div
              className="mt-3 rounded-lg px-3 py-2 text-[12px] leading-relaxed"
              style={{
                backgroundColor: "var(--error-bg)",
                color: "var(--error-fg)",
              }}
            >
              <div>{error}</div>
              <div className="mt-1.5 flex flex-wrap items-center gap-3">
                <button
                  type="button"
                  onClick={() => openUrl(fallbackReleaseUrl)}
                  className="text-[12px] font-medium hover:underline cursor-pointer"
                  style={{ color: "var(--brand-gold)" }}
                >
                  使用浏览器下载安装包
                </button>
                <button
                  type="button"
                  onClick={() => {
                    void copyTextSafely(fallbackReleaseUrl);
                  }}
                  className="text-[12px] font-medium hover:underline cursor-pointer"
                  style={{ color: "var(--ink-secondary)" }}
                >
                  复制下载链接
                </button>
              </div>
            </div>
          )}

          {installing ? (
            <div className="mt-4 flex justify-end">
              <span
                className="inline-flex h-[33px] items-center rounded-lg px-3.5 text-[12.5px] font-medium"
                style={{
                  backgroundColor: "var(--subtle-surface)",
                  color: "var(--ink-tertiary)",
                }}
              >
                正在更新…
              </span>
            </div>
          ) : (
            <div className="lindo-settings-actions">
              <button type="button" onClick={onClose} className="lindo-settings-button">
                稍后
              </button>
              <button
                type="button"
                onClick={onStartInstall}
                className="lindo-settings-button is-primary"
              >
                {isBeta ? "下载 Beta" : "下载更新"}
              </button>
            </div>
          )}
        </div>
      </div>
    </div>
  );
};

/* ==================== 外链安全风险分级确认弹窗（对齐官方 Web Theme #128） ==================== */
export const ExternalLinkSafetyModal: React.FC<{
  assessment: ExternalUrlAssessment;
  onConfirm: (rememberHost: boolean) => void;
  onCancel: () => void;
}> = ({ assessment, onConfirm, onCancel }) => {
  const [rememberHost, setRememberHost] = useState(false);
  const [copied, setCopied] = useState(false);
  const isRisky = assessment.tier === "RISKY";

  return (
    <div
      className="fixed inset-0 z-50 flex items-center justify-center bg-black/62 p-4"
      onClick={onCancel}
    >
      <div
        className="w-[440px] max-w-full rounded-2xl p-5 shadow-2xl"
        style={{
          backgroundColor: "var(--card-surface)",
          border: "0.5px solid var(--hairline)",
        }}
        onClick={(e) => e.stopPropagation()}
      >
        <div className="flex items-start justify-between gap-3">
          <div className="flex items-center gap-2.5">
            <div
              className="flex h-9 w-9 shrink-0 items-center justify-center rounded-xl"
              style={{
                backgroundColor: isRisky
                  ? "rgba(245, 158, 11, 0.14)"
                  : "var(--subtle-surface)",
                color: isRisky ? "#F59E0B" : "var(--ink-primary)",
              }}
            >
              {isRisky ? <LinDoIcons.AlertTriangle size={19} /> : <LinDoIcons.Globe size={19} />}
            </div>
            <div>
              <div className="text-[15px] font-semibold" style={{ color: "var(--ink-primary)" }}>
                {isRisky ? "注意外部链接风险" : "即将离开 LINUX DO"}
              </div>
              <div className="mt-0.5 text-[12px]" style={{ color: "var(--ink-tertiary)" }}>
                目标域名：
                <span className="ml-1 font-semibold" style={{ color: "var(--ink-primary)" }}>
                  {assessment.hostname || "外部站点"}
                </span>
              </div>
            </div>
          </div>
          <button
            type="button"
            onClick={onCancel}
            className="lindo-interactive flex h-7 w-7 items-center justify-center rounded-full"
            style={{ color: "var(--ink-secondary)" }}
          >
            <LinDoIcons.Close size={15} />
          </button>
        </div>

        {isRisky && assessment.riskReason && (
          <div
            className="mt-3.5 rounded-xl px-3 py-2.5 text-[12.2px] leading-relaxed"
            style={{
              backgroundColor: "rgba(245, 158, 11, 0.10)",
              border: "0.5px solid rgba(245, 158, 11, 0.35)",
              color: "var(--ink-primary)",
            }}
          >
            {assessment.riskReason}
          </div>
        )}

        <div
          className="mt-3.5 flex items-start justify-between gap-2 rounded-xl px-3 py-2.5"
          style={{
            backgroundColor: "var(--subtle-surface)",
            border: "0.5px solid var(--hairline)",
          }}
        >
          <div
            className="lindo-selectable max-h-[76px] flex-1 overflow-y-auto break-all font-mono text-[11.8px] leading-relaxed"
            style={{ color: "var(--ink-secondary)" }}
          >
            {assessment.normalizedUrl}
          </div>
          <button
            type="button"
            onClick={() => {
              void copyTextSafely(assessment.normalizedUrl);
              setCopied(true);
              setTimeout(() => setCopied(false), 1600);
            }}
            className="lindo-interactive flex h-6 shrink-0 items-center gap-1 rounded-md px-2 text-[11.5px]"
            style={{ color: copied ? "var(--brand-gold)" : "var(--ink-secondary)" }}
          >
            {copied ? <LinDoIcons.Check size={12.5} /> : <LinDoIcons.Copy size={12.5} />}
            <span>{copied ? "已复制" : "复制"}</span>
          </button>
        </div>

        {assessment.canRememberHost && !isRisky && (
          <label
            className="mt-3.5 flex cursor-pointer items-center gap-2 text-[12.3px] select-none"
            style={{ color: "var(--ink-secondary)" }}
          >
            <input
              type="checkbox"
              checked={rememberHost}
              onChange={(e) => setRememberHost(e.target.checked)}
              className="h-3.5 w-3.5 rounded accent-amber-400 cursor-pointer"
            />
            <span>信任 {assessment.hostname}，下次直接打开</span>
          </label>
        )}

        <div className="mt-5 flex items-center justify-end gap-2">
          <button
            type="button"
            onClick={onCancel}
            className="lindo-interactive rounded-full px-4 py-1.5 text-[12.5px] font-medium"
            style={{ color: "var(--ink-secondary)" }}
          >
            取消
          </button>
          <button
            type="button"
            onClick={() => onConfirm(rememberHost)}
            className="inline-flex items-center gap-1.5 rounded-full px-4 py-1.5 text-[12.8px] font-semibold cursor-pointer"
            style={{
              backgroundColor: "var(--publish-btn-bg)",
              color: "var(--publish-btn-fg)",
            }}
          >
            <span>继续访问</span>
            <LinDoIcons.ExternalLink size={14} />
          </button>
        </div>
      </div>
    </div>
  );
};

/* ==================== 13. 原生全站徽章墙弹窗（发现页直开，不再跳 WebView） ==================== */
export const SiteBadgesModal: React.FC<{
  lastVerifiedAtMs?: number | null;
  onTriggerVerify?: () => void;
  onInspectBadge: (badge: GrantedBadge) => void;
  onClose: () => void;
}> = ({ lastVerifiedAtMs, onTriggerVerify, onInspectBadge, onClose }) => {
  const [badges, setBadges] = useState<GrantedBadge[]>([]);
  const queryInput = useImeSearchInput("");
  const query = useDeferredValue(queryInput.committedValue);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<SubLoadErrorState | null>(null);
  const [retryNonce, setRetryNonce] = useState(0);
  const lastHandledVerifyAtRef = useRef<number | null>(lastVerifiedAtMs ?? null);

  useEffect(() => {
    let alive = true;
    setLoading(true);
    setError(null);
    fetchSiteBadges()
      .then((list) => {
        if (alive) setBadges(mapSiteBadgeList(list, false));
      })
      .catch((e: any) => {
        if (alive) setError(classifyVerifyRecoveryError(e, "加载全站徽章失败"));
      })
      .finally(() => {
        if (alive) setLoading(false);
      });
    return () => {
      alive = false;
    };
  }, [retryNonce]);

  useEffect(() => {
    if (!lastVerifiedAtMs || lastVerifiedAtMs === lastHandledVerifyAtRef.current) return;
    lastHandledVerifyAtRef.current = lastVerifiedAtMs;
    if (error) {
      setRetryNonce((n) => n + 1);
    }
  }, [lastVerifiedAtMs, error]);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (isImeComposingEvent(e)) return;
      if (e.key === "Escape") {
        e.preventDefault();
        onClose();
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [onClose]);

  const filtered = useMemo(() => {
    const q = query.trim().toLowerCase();
    if (!q) return badges;
    return badges.filter(
      (b) =>
        b.name.toLowerCase().includes(q) ||
        (b.description || "").toLowerCase().includes(q)
    );
  }, [badges, query]);

  return (
    <div
      className="fixed inset-0 z-50 flex items-center justify-center bg-black/58 p-5"
      onMouseDown={(e) => {
        if (e.target === e.currentTarget) onClose();
      }}
    >
      <div
        className="flex h-[min(640px,84vh)] w-[min(820px,92vw)] flex-col overflow-hidden rounded-2xl shadow-2xl"
        style={{
          backgroundColor: "var(--card-surface)",
          border: "0.5px solid var(--hairline)",
        }}
        onMouseDown={(e) => e.stopPropagation()}
      >
        <header className="lindo-hairline-b flex h-[50px] shrink-0 items-center justify-between gap-3 px-5">
          <div className="flex items-center gap-2">
            <LinDoIcons.Trophy size={16.5} style={{ color: "var(--brand-gold)" }} />
            <span className="text-[15px] font-semibold" style={{ color: "var(--ink-primary)" }}>
              全站徽章墙
            </span>
            {!loading && (
              <span className="text-[12px] tabular-nums" style={{ color: "var(--ink-tertiary)" }}>
                {filtered.length} 枚
              </span>
            )}
          </div>
          <div className="flex items-center gap-2">
            <div
              className="flex h-8 w-52 items-center gap-1.5 rounded-lg px-2.5"
              style={{
                backgroundColor: "var(--subtle-surface)",
                border: "0.5px solid var(--hairline)",
              }}
            >
              <LinDoIcons.Search size={13.5} style={{ color: "var(--ink-tertiary)" }} />
              <input
                type="text"
                {...queryInput.inputProps}
                placeholder="筛选徽章名称..."
                className="flex-1 bg-transparent text-[12.5px] outline-none"
                style={{ color: "var(--ink-primary)" }}
              />
            </div>
            <button
              type="button"
              onClick={onClose}
              className="lindo-interactive flex h-7 w-7 items-center justify-center rounded-full"
              style={{ color: "var(--ink-secondary)" }}
            >
              <LinDoIcons.Close size={15} />
            </button>
          </div>
        </header>

        <div className="lindo-scroll flex-1 min-h-0 p-5">
          {loading ? (
            <div className="grid grid-cols-2 gap-3 sm:grid-cols-3">
              {Array.from({ length: 9 }).map((_, i) => (
                <div key={i} className="lindo-shimmer h-20 rounded-xl" />
              ))}
            </div>
          ) : error ? (
            <div className="flex flex-col items-center justify-center py-12 text-center">
              <p className="text-[13px]" style={{ color: "var(--error-fg)" }}>
                {error.message}
              </p>
              <div className="mt-3 flex items-center gap-2">
                {resolveVerifyRecoveryLabel(error) && onTriggerVerify && (
                  <button
                    type="button"
                    onClick={onTriggerVerify}
                    className="rounded-full px-4 py-1 text-[12px] font-semibold cursor-pointer"
                    style={{
                      backgroundColor: "var(--publish-btn-bg)",
                      color: "var(--publish-btn-fg)",
                    }}
                  >
                    {resolveVerifyRecoveryLabel(error)}
                  </button>
                )}
                <button
                  type="button"
                  onClick={() => setRetryNonce((n) => n + 1)}
                  className="rounded-full px-4 py-1 text-[12px] font-semibold cursor-pointer"
                  style={
                    resolveVerifyRecoveryLabel(error) && onTriggerVerify
                      ? {
                          backgroundColor: "var(--subtle-surface)",
                          color: "var(--ink-primary)",
                          border: "0.5px solid var(--hairline)",
                        }
                      : {
                          backgroundColor: "var(--publish-btn-bg)",
                          color: "var(--publish-btn-fg)",
                        }
                  }
                >
                  重试
                </button>
              </div>
            </div>
          ) : filtered.length === 0 ? (
            <div className="py-12 text-center text-[13px]" style={{ color: "var(--ink-tertiary)" }}>
              未找到匹配的徽章
            </div>
          ) : (
            <div className="grid grid-cols-2 gap-2.5 sm:grid-cols-3">
              {filtered.map((b) => (
                <button
                  key={b.id}
                  type="button"
                  onClick={() => onInspectBadge(b)}
                  className="lindo-interactive flex items-start gap-2.5 rounded-xl p-3 text-left"
                  style={{
                    backgroundColor: "var(--subtle-surface)",
                    border: "0.5px solid var(--hairline)",
                  }}
                >
                  <span className="mt-0.5 shrink-0">
                    <OfficialBadgeIcon badge={b} size={22} />
                  </span>
                  <div className="min-w-0 flex-1">
                    <div className="truncate text-[13px] font-semibold" style={{ color: "var(--ink-primary)" }}>
                      {b.name}
                    </div>
                    {b.description && (
                      <div
                        className="mt-0.5 line-clamp-2 text-[11.5px] leading-snug"
                        style={{ color: "var(--ink-secondary)" }}
                      >
                        {b.description.replace(/<[^>]+>/g, "")}
                      </div>
                    )}
                    {b.grantCount != null && b.grantCount > 0 && (
                      <div className="mt-1 text-[10.8px] tabular-nums" style={{ color: "var(--ink-tertiary)" }}>
                        {formatCompactCount(b.grantCount)} 人已获得
                      </div>
                    )}
                  </div>
                </button>
              ))}
            </div>
          )}
        </div>
      </div>
    </div>
  );
};
