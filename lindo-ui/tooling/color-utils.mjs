/**
 * Lindo UI — Canonical Shared Color Parser, WCAG Contrast & Red-Hue Guard
 *
 * Single source of truth for color parsing across all SSOT compilers & guards:
 *   - tooling/build-tokens.mjs
 *   - tooling/build-theme-packs.mjs
 *   - tooling/build-community.mjs
 *   - tooling/check-design-guard.mjs
 *
 * Strictly fail-closed on unsupported or out-of-range color literals.
 *
 * 8-digit hex byte-order specification:
 *   This codebase uses `#AARRGGBB` (Android / Jetpack Compose / ArkUI native convention),
 *   NOT CSS `#RRGGBBAA`. For translucent Web/CSS colors in SSOT tokens, always prefer
 *   `rgba(r, g, b, a)` so Web CSS and native compilers stay unambiguous.
 */

/** Explicit 8-digit hex byte order used by `parseColor` (`#AARRGGBB`, NOT CSS `#RRGGBBAA`). */
export const HEX8_BYTE_ORDER = "AARRGGBB";

/**
 * Strictly parse `#RRGGBB`, `#AARRGGBB` (alpha-first, native mobile convention — NOT CSS `#RRGGBBAA`),
 * or `rgb(a)(r, g, b[, a])`.
 * Throws an Error on any malformed or out-of-range input (fail-closed).
 */
export function parseColor(raw, context = "color") {
  if (typeof raw !== "string") {
    throw new Error(`Invalid ${context}: expected string, got ${typeof raw}`);
  }
  const s = raw.trim();
  if (/^#[0-9A-Fa-f]{6}$/.test(s)) {
    const hex = s.slice(1);
    return {
      r: parseInt(hex.slice(0, 2), 16),
      g: parseInt(hex.slice(2, 4), 16),
      b: parseInt(hex.slice(4, 6), 16),
      a: 1,
    };
  }
  if (/^#[0-9A-Fa-f]{8}$/.test(s)) {
    const hex = s.slice(1);
    return {
      a: parseInt(hex.slice(0, 2), 16) / 255,
      r: parseInt(hex.slice(2, 4), 16),
      g: parseInt(hex.slice(4, 6), 16),
      b: parseInt(hex.slice(6, 8), 16),
    };
  }
  const m = s.match(/^rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)(?:\s*,\s*(\d*\.?\d+))?\s*\)$/i);
  if (m) {
    const r = Number(m[1]);
    const g = Number(m[2]);
    const b = Number(m[3]);
    const a = m[4] !== undefined ? Number(m[4]) : 1;
    if (r > 255 || g > 255 || b > 255 || !Number.isFinite(a) || a < 0 || a > 1) {
      throw new Error(`Out-of-range color component in ${context}: ${raw}`);
    }
    return { r, g, b, a };
  }
  throw new Error(`Unsupported color literal in ${context}: ${JSON.stringify(raw)}`);
}

/** Strictly validate `#RRGGBB` 6-digit hex literal. Fail-closed on invalid input. */
export function assertHex6(raw, context = "color") {
  if (typeof raw !== "string" || !/^#[0-9A-Fa-f]{6}$/.test(raw.trim())) {
    throw new Error(`Invalid #RRGGBB hex color for ${context}: ${JSON.stringify(raw)}`);
  }
  return raw.trim().toUpperCase();
}

export function toHex2(n) {
  return Math.max(0, Math.min(255, Math.round(n)))
    .toString(16)
    .toUpperCase()
    .padStart(2, "0");
}

export function toKotlinColor(raw, context = "color") {
  const { r, g, b, a } = parseColor(raw, context);
  return `Color(0x${toHex2(a * 255)}${toHex2(r)}${toHex2(g)}${toHex2(b)})`;
}

export function toArkColor(raw, context = "color") {
  const { r, g, b, a } = parseColor(raw, context);
  if (a >= 0.999) return `'#${toHex2(r)}${toHex2(g)}${toHex2(b)}'`;
  return `'#${toHex2(a * 255)}${toHex2(r)}${toHex2(g)}${toHex2(b)}'`;
}

export function toSwiftColor(raw, context = "color") {
  const { r, g, b, a } = parseColor(raw, context);
  const hex = `0x${toHex2(r)}${toHex2(g)}${toHex2(b)}`;
  if (a >= 0.999) return `Color(lindoHex: ${hex})`;
  return `Color(lindoHex: ${hex}, opacity: ${Number(a.toFixed(3))})`;
}

/** Convert RGBA (0..255, a 0..1) into HSL (h: 0..360, s: 0..1, l: 0..1). */
export function rgbaToHsl({ r, g, b }) {
  const rn = r / 255;
  const gn = g / 255;
  const bn = b / 255;
  const max = Math.max(rn, gn, bn);
  const min = Math.min(rn, gn, bn);
  const delta = max - min;
  const l = (max + min) / 2;
  if (delta === 0) return { h: 0, s: 0, l };
  const s = delta / (1 - Math.abs(2 * l - 1));
  let h;
  if (max === rn) {
    h = 60 * (((gn - bn) / delta) % 6);
  } else if (max === gn) {
    h = 60 * ((bn - rn) / delta + 2);
  } else {
    h = 60 * ((rn - gn) / delta + 4);
  }
  if (h < 0) h += 360;
  return { h, s, l };
}

/**
 * Canonical RGBA-normalized red-danger classifier for Redline #4 (Verify-Never-Red).
 * Accepts either a parsed RGBA object or any valid color literal (`#RRGGBB`, `#AARRGGBB`, `rgb(...)`, `rgba(...)`).
 * Flags crimson/scarlet/danger-red hues (`h <= 12° || h >= 338°`, saturated & visible) while permitting
 * warm gold, amber, terracotta (`h >= 14°`), and neutral grays.
 */
export function isRedColor(input) {
  const rgba = typeof input === "string" ? parseColor(input, "verify-never-red") : input;
  if (!rgba || typeof rgba.r !== "number" || typeof rgba.g !== "number" || typeof rgba.b !== "number") {
    return false;
  }
  const alpha = typeof rgba.a === "number" ? rgba.a : 1;
  if (alpha < 0.05) return false;
  const { h, s, l } = rgbaToHsl(rgba);
  return s >= 0.35 && l >= 0.14 && l <= 0.86 && (h <= 12 || h >= 338);
}

/** Compute WCAG 2.1 relative luminance for an RGB color (0..255). */
export function relativeLuminance({ r, g, b }) {
  const channel = (v) => {
    const c = v / 255;
    return c <= 0.03928 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
  };
  return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b);
}

/** Compute WCAG 2.1 contrast ratio between two opaque color strings or RGBA objects. */
export function contrastRatio(fg, bg) {
  const fgRgba = typeof fg === "string" ? parseColor(fg, "contrast fg") : fg;
  const bgRgba = typeof bg === "string" ? parseColor(bg, "contrast bg") : bg;
  const l1 = relativeLuminance(fgRgba);
  const l2 = relativeLuminance(bgRgba);
  const lighter = Math.max(l1, l2);
  const darker = Math.min(l1, l2);
  return (lighter + 0.05) / (darker + 0.05);
}
