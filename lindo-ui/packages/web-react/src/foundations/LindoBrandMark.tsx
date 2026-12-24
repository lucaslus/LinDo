import React, { useId } from "react";
import { useLindoTheme } from "./LindoThemeProvider";
import { cn } from "../utils/cn";

export type LindoBrandVariant = "auto" | "amber" | "ceramic";

export interface LindoBrandMarkProps {
  size?: number;
  variant?: LindoBrandVariant;
  showWordmark?: boolean;
  className?: string;
}

/**
 * Brand v4 「Lin · 双叶 Pro」:
 * - Dark default: lin-amber (朝阳琥珀)
 * - Light default: lin-ceramic (曦白琉璃)
 * Home navigation tab must use linear Home icon; keep BrandMark strictly in the top brand slot.
 */
export function LindoBrandMark({
  size = 28,
  variant = "auto",
  showWordmark = false,
  className,
}: LindoBrandMarkProps): React.ReactElement {
  const { mode } = useLindoTheme();
  const uid = useId().replace(/:/g, "");
  const resolved = variant === "auto" ? (mode === "dark" ? "amber" : "ceramic") : variant;
  const isDarkMark = resolved === "amber";

  return (
    <span className={cn("inline-flex items-center gap-2 select-none", className)}>
      <svg
        xmlns="http://www.w3.org/2000/svg"
        width={size}
        height={size}
        viewBox="0 0 100 100"
        aria-label="Lindo"
        role="img"
        className="shrink-0"
      >
        <defs>
          <linearGradient id={`${uid}_bg`} x1="0" y1="0" x2="1" y2="1">
            {isDarkMark ? (
              <>
                <stop offset="0%" stopColor="#1A1E28" />
                <stop offset="55%" stopColor="#0E1016" />
                <stop offset="100%" stopColor="#090A0E" />
              </>
            ) : (
              <>
                <stop offset="0%" stopColor="#FFFFFF" />
                <stop offset="55%" stopColor="#F8F9FC" />
                <stop offset="100%" stopColor="#EEF1F6" />
              </>
            )}
          </linearGradient>
          <linearGradient id={`${uid}_tx`} x1="20" y1="20" x2="80" y2="82" gradientUnits="userSpaceOnUse">
            {isDarkMark ? (
              <>
                <stop offset="0%" stopColor="#FFFFFF" />
                <stop offset="100%" stopColor="#E8EDF5" />
              </>
            ) : (
              <>
                <stop offset="0%" stopColor="#111318" />
                <stop offset="100%" stopColor="#20242E" />
              </>
            )}
          </linearGradient>
          <linearGradient id={`${uid}_i`} x1="34" y1="40" x2="34" y2="66" gradientUnits="userSpaceOnUse">
            <stop offset="0%" stopColor={isDarkMark ? "#FFFBEB" : "#FFD85C"} />
            <stop offset="50%" stopColor={isDarkMark ? "#FFB340" : "#FF9F2A"} />
            <stop offset="100%" stopColor={isDarkMark ? "#F58220" : "#EB7618"} />
          </linearGradient>
          <radialGradient id={`${uid}_orb`} cx="44%" cy="38%" r="60%">
            <stop offset="0%" stopColor={isDarkMark ? "#FFFFFF" : "#FFF8DA"} />
            <stop offset="55%" stopColor={isDarkMark ? "#FFE07D" : "#FFBE42"} />
            <stop offset="100%" stopColor={isDarkMark ? "#F58220" : "#EB7618"} />
          </radialGradient>
          <linearGradient id={`${uid}_lf`} x1="46" y1="36" x2="86" y2="68" gradientUnits="userSpaceOnUse">
            <stop offset="0%" stopColor={isDarkMark ? "#FFE58F" : "#FFDC6B"} />
            <stop offset="55%" stopColor={isDarkMark ? "#FFB340" : "#FFA834"} />
            <stop offset="100%" stopColor={isDarkMark ? "#F07B24" : "#EB7A1E"} />
          </linearGradient>
          <clipPath id={`${uid}_cp`}>
            <rect x="0" y="0" width="100" height="100" rx="22.5" />
          </clipPath>
          <mask id={`${uid}_mk`}>
            <rect width="100" height="100" fill="#FFFFFF" />
            <path
              d="M52.8 46.2 C52.8 45.1 53.7 44.2 54.8 44.2 H59.6 C60.7 44.2 61.6 45.1 61.6 46.2 V49.6 C64.2 45.8 68.4 43.4 73.6 43.4 C81.6 43.4 87.2 49.0 87.2 57.8 V76.2 C87.2 77.3 86.3 78.2 85.2 78.2 H80.6 C79.5 78.2 78.6 77.3 78.6 76.2 V58.4 C78.6 53.6 75.8 50.8 71.6 50.8 C66.8 50.8 63.2 54.2 61.6 59.0 V76.2 C61.6 77.3 60.7 78.2 59.6 78.2 H54.8 C53.7 78.2 52.8 77.3 52.8 76.2 Z"
              fill="#000000"
              stroke="#000000"
              strokeWidth="3.4"
              strokeLinejoin="round"
            />
          </mask>
        </defs>
        <g clipPath={`url(#${uid}_cp)`}>
          <rect width="100" height="100" fill={`url(#${uid}_bg)`} />
          <g transform="translate(50 50) scale(0.86) translate(-50 -50)">
            <path
              d="M12.6 24 C12.6 22.9 13.5 22 14.6 22 H19.2 C20.3 22 21.2 22.9 21.2 24 V67.8 C21.2 69.0 22.2 70.0 23.4 70.0 H40.0 C41.1 70.0 42.0 70.9 42.0 72.0 V76.2 C42.0 77.3 41.1 78.2 40.0 78.2 H14.8 C13.6 78.2 12.6 77.2 12.6 76.0 Z"
              fill={`url(#${uid}_tx)`}
            />
            <path
              d="M47.6 41.6 C47.6 40.4 48.5 39.5 49.7 39.5 H54.0 C55.1 39.5 56.0 40.4 56.0 41.5 V44.5 C59.0 40.2 63.8 37.6 69.8 37.6 C78.6 37.6 84.4 43.6 84.8 53.0 V75.8 C84.8 77.0 83.9 78.0 82.7 78.0 H79.0 V54.0 C79.0 48.6 75.0 45.2 69.2 45.2 C63.2 45.2 58.6 49.0 56.0 54.4 V76.0 C56.0 77.2 55.1 78.2 53.9 78.2 H49.7 C48.5 78.2 47.6 77.2 47.6 76.0 Z"
              fill={`url(#${uid}_lf)`}
              opacity="0.95"
              mask={`url(#${uid}_mk)`}
            />
            <path
              d="M52.8 46.2 C52.8 45.1 53.7 44.2 54.8 44.2 H59.6 C60.7 44.2 61.6 45.1 61.6 46.2 V49.6 C64.2 45.8 68.4 43.4 73.6 43.4 C81.6 43.4 87.2 49.0 87.2 57.8 V76.2 C87.2 77.3 86.3 78.2 85.2 78.2 H80.6 C79.5 78.2 78.6 77.3 78.6 76.2 V58.4 C78.6 53.6 75.8 50.8 71.6 50.8 C66.8 50.8 63.2 54.2 61.6 59.0 V76.2 C61.6 77.3 60.7 78.2 59.6 78.2 H54.8 C53.7 78.2 52.8 77.3 52.8 76.2 Z"
              fill={`url(#${uid}_tx)`}
            />
            <path
              d="M34.3 42.2 C36.564 42.2 38.4 44.036 38.4 46.3 V60.9 C38.4 63.164 36.564 65.0 34.3 65.0 C32.036 65.0 30.2 63.164 30.2 60.9 V46.3 C30.2 44.036 32.036 42.2 34.3 42.2 Z"
              fill={`url(#${uid}_i)`}
            />
            <path
              d="M34.3 21.9 A6.1 6.1 0 1 0 34.3 34.1 A6.1 6.1 0 1 0 34.3 21.9 Z"
              fill={`url(#${uid}_orb)`}
            />
            <circle cx="33.1" cy="26.5" r="1.65" fill="#FFFFFF" opacity={isDarkMark ? 0.65 : 0.55} />
          </g>
          <rect
            x="0.55"
            y="0.55"
            width="98.9"
            height="98.9"
            rx="21.95"
            fill="none"
            stroke={isDarkMark ? "rgba(255,255,255,0.10)" : "rgba(17,19,24,0.08)"}
            strokeWidth="0.9"
          />
        </g>
      </svg>
      {showWordmark && (
        <span
          className="font-semibold tracking-tight leading-none"
          style={{ fontSize: Math.max(15, Math.round(size * 0.68)) }}
        >
          <span style={{ color: "var(--lindo-ink-primary)" }}>Lin</span>
          <span style={{ color: "var(--lindo-logo-do)" }}>Do</span>
        </span>
      )}
    </span>
  );
}
