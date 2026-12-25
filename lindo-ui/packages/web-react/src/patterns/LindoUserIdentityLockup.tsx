import React, { useEffect, useRef, useState } from "react";
import { LindoIconSvg } from "../foundations/LindoIconSvg";
import { LindoAvatar, type LindoAvatarFlair } from "../primitives/LindoAvatar";
import { LindoBadge } from "../primitives/LindoBadge";
import { LindoUserTitleTag } from "../primitives/LindoCommunityPrimitives";
import { CheckIcon, CopyIcon } from "../tokens/iconSpecs";
import { cn } from "../utils/cn";

export type LindoUserLockupVariant = "hero" | "compact" | "inline";

export interface LindoUserIdentityLockupProps {
  displayName: string;
  /** Forum handle with or without leading `@` (rendered normalized as `@username` without double `@@`). */
  username: string;
  avatarSrc?: string;
  avatarSlot?: React.ReactNode;
  avatarFlair?: LindoAvatarFlair | React.ReactNode;
  primaryGroupName?: string;
  trustLevel?: number;
  titleTag?: string;
  merchantGroupTitle?: boolean;
  variant?: LindoUserLockupVariant;
  /** Enables tap-to-copy on `@username` with transient check feedback. */
  copyableHandle?: boolean;
  onCopyHandle?: (handle: string) => void;
  /** Whole-lockup or primary identity click handler (never nests interactive ARIA elements). */
  onClick?: () => void;
  actions?: React.ReactNode;
  testId?: string;
  className?: string;
}

const AVATAR_PX_BY_VARIANT: Record<LindoUserLockupVariant, number> = {
  hero: 56,
  compact: 44,
  inline: 28,
};

/**
 * Unified user identity header lockup (`LD-USER-LOCKUP`, directly fixes `LD-222`):
 * - Uses wrapping flow (`flex-wrap`) with full priority for `@username` so trust level badges (`Lv.N`)
 *   and title tags wrap cleanly to a new line on narrow screens instead of truncating `@Cornfield6...`.
 * - Guarantees zero nested interactive ARIA elements even when `onClick`, `copyableHandle`, and `actions` co-exist.
 * - Zero `LINDO_ICONS` import.
 */
export function LindoUserIdentityLockup({
  displayName,
  username,
  avatarSrc,
  avatarSlot,
  avatarFlair,
  primaryGroupName,
  trustLevel,
  titleTag,
  merchantGroupTitle = false,
  variant = "compact",
  copyableHandle = false,
  onCopyHandle,
  onClick,
  actions,
  testId,
  className,
}: LindoUserIdentityLockupProps): React.ReactElement {
  const [copied, setCopied] = useState(false);
  const timerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  useEffect(() => {
    return () => {
      if (timerRef.current !== null) {
        clearTimeout(timerRef.current);
        timerRef.current = null;
      }
    };
  }, []);

  const cleanUsername = username.trim().replace(/^@+/, "");
  const handle = cleanUsername ? `@${cleanUsername}` : "";
  const resolvedDisplayName = displayName.trim() || cleanUsername || "用户";
  const avatarPx = AVATAR_PX_BY_VARIANT[variant];
  const hasTrustLevel = typeof trustLevel === "number" && Number.isFinite(trustLevel) && trustLevel >= 0;

  const handleCopy = () => {
    if (!handle) return;
    if (typeof navigator !== "undefined" && typeof navigator.clipboard?.writeText === "function") {
      void navigator.clipboard.writeText(handle).catch(() => {});
    }
    setCopied(true);
    onCopyHandle?.(handle);
    if (timerRef.current !== null) clearTimeout(timerRef.current);
    timerRef.current = setTimeout(() => {
      timerRef.current = null;
      setCopied(false);
    }, 1500);
  };

  const avatarNode = avatarSlot ?? (
    <LindoAvatar
      name={resolvedDisplayName}
      username={cleanUsername || resolvedDisplayName}
      src={avatarSrc}
      primaryGroupName={primaryGroupName}
      flair={avatarFlair}
      size={avatarPx}
    />
  );

  const nameClass =
    variant === "hero"
      ? "lindo-text-title font-bold leading-tight"
      : variant === "inline"
        ? "lindo-text-sub font-semibold leading-snug"
        : "lindo-text-heading font-semibold leading-snug";

  const handleNode = handle ? (
    copyableHandle ? (
      <button
        type="button"
        aria-label={copied ? `已复制 ${handle}` : `复制用户名 ${handle}`}
        title={copied ? "已复制" : `点击复制 ${handle}`}
        data-lindo-handle-copyable="true"
        onClick={handleCopy}
        className="inline-flex items-center gap-1 max-w-full shrink-0 border-0 bg-transparent px-1 py-0.5 -mx-1 text-left cursor-pointer lindo-interactive lindo-focus-ring lindo-touch-target lindo-text-meta break-all"
        style={{
          color: copied ? "var(--lindo-success)" : "var(--lindo-ink-secondary)",
          borderRadius: "var(--lindo-radius-xs)",
        }}
      >
        <span className="break-all">{handle}</span>
        <LindoIconSvg spec={copied ? CheckIcon : CopyIcon} size={12} className="shrink-0" />
      </button>
    ) : (
      <span
        className="max-w-full shrink-0 lindo-text-meta break-all"
        style={{ color: "var(--lindo-ink-secondary)" }}
      >
        {handle}
      </span>
    )
  ) : null;

  const metaFlow = (handleNode || hasTrustLevel || titleTag) ? (
    <span
      data-lindo-lockup-meta="true"
      className="flex flex-wrap items-center gap-x-2 gap-y-1 min-w-0"
    >
      {handleNode}
      {hasTrustLevel && <LindoBadge kind="trustLevel" level={trustLevel} />}
      {titleTag && (
        <LindoUserTitleTag title={titleTag} merchantGroupTitle={merchantGroupTitle} />
      )}
    </span>
  ) : null;

  const hasSiblingInteractive = Boolean(copyableHandle || actions);

  // When whole-lockup `onClick` is used without inner interactive controls, use a clean single native `<button>`
  if (onClick && !hasSiblingInteractive) {
    return (
      <button
        type="button"
        data-testid={testId}
        data-lindo-lockup-variant={variant}
        onClick={onClick}
        className={cn(
          "flex items-center gap-3 w-full min-w-0 text-left border-0 bg-transparent p-1 cursor-pointer lindo-interactive lindo-focus-ring lindo-touch-target",
          className
        )}
        style={{ borderRadius: "var(--lindo-radius-sm)" }}
      >
        <span className="shrink-0">{avatarNode}</span>
        <span className="flex flex-col gap-0.5 min-w-0 flex-1">
          <span className={cn(nameClass, "truncate")} style={{ color: "var(--lindo-ink-primary)" }}>
            {resolvedDisplayName}
          </span>
          {metaFlow}
        </span>
      </button>
    );
  }

  return (
    <div
      data-testid={testId}
      data-lindo-lockup-variant={variant}
      className={cn(
        "flex w-full min-w-0",
        variant === "hero" ? "flex-col gap-3" : "items-center justify-between gap-3",
        className
      )}
    >
      <div className={cn("flex min-w-0 flex-1", variant === "inline" ? "items-center gap-2" : "items-center gap-3")}>
        {onClick ? (
          <button
            type="button"
            aria-label={`查看 ${resolvedDisplayName}`}
            onClick={onClick}
            className="inline-flex items-center justify-center shrink-0 border-0 bg-transparent p-0 cursor-pointer lindo-focus-ring lindo-touch-target"
            style={{ borderRadius: "var(--lindo-radius-pill)" }}
          >
            {avatarNode}
          </button>
        ) : (
          <span className="shrink-0">{avatarNode}</span>
        )}

        <div className="flex flex-col gap-0.5 min-w-0 flex-1">
          {onClick ? (
            <button
              type="button"
              onClick={onClick}
              className={cn(
                nameClass,
                "inline-flex items-center truncate text-left border-0 bg-transparent p-0 cursor-pointer hover:underline lindo-focus-ring lindo-touch-target w-fit max-w-full"
              )}
              style={{ color: "var(--lindo-ink-primary)", borderRadius: "var(--lindo-radius-xs)" }}
            >
              {resolvedDisplayName}
            </button>
          ) : (
            <span className={cn(nameClass, "truncate")} style={{ color: "var(--lindo-ink-primary)" }}>
              {resolvedDisplayName}
            </span>
          )}
          {metaFlow}
        </div>
      </div>

      {actions && (
        <div
          className={cn(
            "flex flex-wrap items-center gap-2 shrink-0",
            variant === "hero" && "w-full"
          )}
        >
          {actions}
        </div>
      )}
    </div>
  );
}
