import React, { useState } from "react";
import { LindoIcon } from "../foundations/LindoIcon";
import { useLindoTheme } from "../foundations/LindoThemeProvider";
import {
  isLindoSquareAvatarUser,
  LINDO_SITE_IDENTITY,
  resolveLindoAvatarGlow,
} from "../tokens/community";
import type { LindoIconName } from "../tokens/icons";
import { cn } from "../utils/cn";

export type LindoAvatarSize = "xs" | "sm" | "md" | "lg" | "xl";

const SIZE_MAP: Record<LindoAvatarSize, number> = {
  xs: 20,
  sm: 28,
  md: 36,
  lg: 48,
  xl: 64,
};

export interface LindoAvatarFlair {
  readonly label?: string;
  readonly imageUrl?: string;
  readonly icon?: LindoIconName;
  readonly bgColor?: string;
  readonly fgColor?: string;
}

export interface LindoAvatarProps {
  src?: string;
  /** Optional animated GIF/WebP URL; auto-paused in lightweight mode, reduceMotion, or when `pauseAnimation` is true. */
  animatedSrc?: string;
  /** Display name (used for alt & fallback letter initial). */
  name: string;
  /** Optional forum handle used to resolve LINUX DO site rules (e.g. `@neo` square + ice-blue aura). */
  username?: string;
  /** Optional primary group (e.g. `g-merchant` -> merchant gold aura). */
  primaryGroupName?: string;
  /** Automatically apply LINUX DO site rules for shape & glow (default true). */
  autoSiteRules?: boolean;
  /** Explicit pixel size override or preset token (`xs=20, sm=28, md=36, lg=48, xl=64`). */
  size?: LindoAvatarSize | number;
  /** `"circle"` (default), `"rounded"` (xs), or `"square"` (10% radius like `@neo`). */
  shape?: "circle" | "rounded" | "square";
  /** Explicit glow override (`"blue"` / `"gold"` / `"none"`). */
  glow?: "none" | "blue" | "gold";
  /** Optional account ring (`"accent"` / `"subtle"` — replaces GoogleAccountRingAvatar). */
  ring?: "none" | "accent" | "subtle";
  /** Structured group flair badge or custom node (auto-hidden below 28px or in lightweight mode). */
  flair?: LindoAvatarFlair | React.ReactNode;
  /** Optional inline status indicator (e.g. emoji or custom node) when flair is absent. */
  statusEmoji?: React.ReactNode;
  online?: boolean;
  pauseAnimation?: boolean;
  onClick?: () => void;
  className?: string;
}

function isStructuredFlair(val: LindoAvatarProps["flair"]): val is LindoAvatarFlair {
  return Boolean(val && typeof val === "object" && !React.isValidElement(val));
}

function flairDiameter(avatarPx: number): number {
  if (avatarPx >= 64) return 26;
  if (avatarPx >= 48) return 20;
  if (avatarPx >= 36) return 17;
  return 14;
}

/**
 * Canonical Lindo SmartAvatar (`LD-AVATAR`, consolidated from Desktop `AvatarWithFlair` 36x & Compose `SmartAvatar` 31x):
 * - Dual-layer static + animated GIF/WebP (pauses automatically in lightweight/reduceMotion/scrolling)
 * - Optional LINUX DO site rules (`@neo` 10% square + ice-blue aura; `g-merchant` gold aura)
 * - Proportional group flair overlay (hidden in lightweight mode or `< 28px`)
 * - Graceful letter-initial fallback with zero broken images
 */
export function LindoAvatar({
  src,
  animatedSrc,
  name,
  username,
  primaryGroupName,
  autoSiteRules,
  size = "md",
  shape,
  glow,
  ring = "none",
  flair,
  statusEmoji,
  online = false,
  pauseAnimation = false,
  onClick,
  className,
}: LindoAvatarProps): React.ReactElement {
  const { density, reduceMotion, components } = useLindoTheme();
  const effectiveAutoSiteRules = autoSiteRules ?? components.avatar?.autoSiteRules ?? true;
  const isLightweight = density === "lightweight";
  const [staticFailed, setStaticFailed] = useState(false);
  const [animatedReady, setAnimatedReady] = useState(false);

  const px = typeof size === "number" ? size : SIZE_MAP[size];
  const handle = username ?? name;
  const resolvedSquare = shape
    ? shape === "square"
    : effectiveAutoSiteRules && isLindoSquareAvatarUser(handle);
  const resolvedGlow: "none" | "blue" | "gold" = isLightweight
    ? "none"
    : glow ?? (effectiveAutoSiteRules ? resolveLindoAvatarGlow(handle, primaryGroupName) : "none");

  const radius = isLightweight
    ? "0px"
    : shape === "rounded"
      ? "var(--lindo-radius-xs)"
      : resolvedSquare
        ? `${Math.max(3, Math.round(px * 0.14))}px`
        : "var(--lindo-radius-pill)";

  const glowColor =
    resolvedGlow === "blue"
      ? LINDO_SITE_IDENTITY.glowColors.blue
      : resolvedGlow === "gold"
        ? LINDO_SITE_IDENTITY.glowColors.gold
        : null;

  const boxShadow = glowColor
    ? `0 0 0 1.25px color-mix(in srgb, ${glowColor} 65%, transparent), 0 0 ${Math.max(6, Math.round(px * 0.24))}px color-mix(in srgb, ${glowColor} 38%, transparent)`
    : ring === "accent"
      ? "0 0 0 1.5px var(--lindo-canvas), 0 0 0 3px var(--lindo-accent)"
      : ring === "subtle"
        ? "0 0 0 1.5px var(--lindo-canvas), 0 0 0 2.5px var(--lindo-hairline)"
        : undefined;

  const canAnimate = Boolean(animatedSrc && !isLightweight && !reduceMotion && !pauseAnimation);
  const initial = (name.trim().charAt(0) || "?").toUpperCase();
  const showFlair = Boolean(flair && !isLightweight && px >= 28);
  const fSize = flairDiameter(px);

  const flairNode = showFlair
    ? isStructuredFlair(flair)
      ? (
        <span
          title={flair.label}
          aria-label={flair.label}
          className="inline-flex items-center justify-center overflow-hidden shrink-0"
          style={{
            width: `${fSize}px`,
            height: `${fSize}px`,
            borderRadius: "var(--lindo-radius-pill)",
            backgroundColor: flair.bgColor ?? "var(--lindo-elevated-surface)",
            color: flair.fgColor ?? "var(--lindo-ink-primary)",
            border: "1px solid var(--lindo-canvas)",
          }}
        >
          {flair.imageUrl ? (
            <img
              src={flair.imageUrl}
              alt={flair.label ?? ""}
              className="w-full h-full object-contain"
              style={{ padding: flair.bgColor ? "2px" : "0px" }}
            />
          ) : flair.icon ? (
            <LindoIcon name={flair.icon} size={Math.max(9, Math.round(fSize * 0.62))} />
          ) : null}
        </span>
      )
      : flair
    : null;

  const inner = (
    <>
      <span
        className="relative inline-flex items-center justify-center w-full h-full overflow-hidden"
        style={{
          borderRadius: radius,
          backgroundColor: "var(--lindo-subtle-surface)",
          color: "var(--lindo-ink-secondary)",
          border: glowColor ? "none" : "var(--lindo-hairline-width) solid var(--lindo-hairline)",
          fontSize: `${Math.max(10, Math.round(px * 0.42))}px`,
        }}
      >
        {src && !staticFailed ? (
          <img
            src={src}
            alt={name}
            onError={() => setStaticFailed(true)}
            className="w-full h-full object-cover"
            style={{ opacity: canAnimate && animatedReady ? 0 : 1 }}
          />
        ) : (
          <span aria-label={name}>{initial}</span>
        )}
        {canAnimate && animatedSrc && (
          <img
            src={animatedSrc}
            alt={name}
            onLoad={() => setAnimatedReady(true)}
            onError={() => setAnimatedReady(false)}
            className="absolute inset-0 w-full h-full object-cover"
            style={{ opacity: animatedReady ? 1 : 0 }}
          />
        )}
      </span>

      {flairNode && (
        <span className="absolute -right-0.5 -bottom-0.5 inline-flex items-center justify-center pointer-events-none">
          {flairNode}
        </span>
      )}
      {!flairNode && statusEmoji && px >= 24 && (
        <span
          className="absolute -right-1 -bottom-0.5 inline-flex items-center justify-center leading-none pointer-events-none"
          style={{ fontSize: `${Math.max(10, Math.round(px * 0.34))}px` }}
        >
          {statusEmoji}
        </span>
      )}
      {!flairNode && !statusEmoji && online && (
        <span
          aria-label="在线"
          className="absolute right-0 bottom-0"
          style={{
            width: `${Math.max(7, Math.round(px * 0.24))}px`,
            height: `${Math.max(7, Math.round(px * 0.24))}px`,
            borderRadius: "var(--lindo-radius-pill)",
            backgroundColor: "var(--lindo-success)",
            border: "1.5px solid var(--lindo-canvas)",
          }}
        />
      )}
    </>
  );

  const sharedStyle: React.CSSProperties = {
    width: `${px}px`,
    height: `${px}px`,
    borderRadius: radius,
    boxShadow,
  };

  if (onClick) {
    return (
      <button
        type="button"
        onClick={onClick}
        aria-label={name}
        data-lindo-avatar-glow={resolvedGlow}
        data-lindo-avatar-shape={isLightweight ? "lightweight" : resolvedSquare ? "square" : shape ?? "circle"}
        className={cn(
          "relative inline-flex items-center justify-center shrink-0 p-0 border-0 bg-transparent select-none font-semibold cursor-pointer lindo-focus-ring",
          className
        )}
        style={sharedStyle}
      >
        {inner}
      </button>
    );
  }

  return (
    <span
      data-lindo-avatar-glow={resolvedGlow}
      data-lindo-avatar-shape={isLightweight ? "lightweight" : resolvedSquare ? "square" : shape ?? "circle"}
      className={cn(
        "relative inline-flex items-center justify-center shrink-0 select-none font-semibold",
        className
      )}
      style={sharedStyle}
    >
      {inner}
    </span>
  );
}
