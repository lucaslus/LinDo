#!/usr/bin/env node
/**
 * Lindo UI — Canonical Vector Icon Builder
 *
 * Reads the repository's 157 canonical vector icons (`shared/icons/lindo-icons.json`
 * or standalone `lindo-ui/tokens/icons.catalog.json`) and emits self-contained,
 * strongly-typed icon tables for:
 *   1. Local SSOT catalog:   tokens/icons.catalog.json
 *   2. Web / React:          packages/web-react/src/tokens/icons.ts
 *   3. Android / KMP Compose: packages/compose/src/commonMain/kotlin/do_/linux/lindoui/tokens/LindoIcons.kt
 *   4. HarmonyOS NEXT ArkUI: packages/harmony-arkui/src/main/ets/tokens/LindoIcons.ets
 *   5. iOS / macOS SwiftUI:  packages/ios-swiftui/Sources/LindoUI/Tokens/LindoIcons.swift
 */

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(__dirname, "..");
const CHECK_MODE = process.argv.includes("--check");

const upstreamPath = path.resolve(ROOT, "../shared/icons/lindo-icons.json");
const localCatalogPath = path.join(ROOT, "tokens/icons.catalog.json");

let rawCatalog;
if (fs.existsSync(upstreamPath)) {
  rawCatalog = JSON.parse(fs.readFileSync(upstreamPath, "utf8"));
} else if (fs.existsSync(localCatalogPath)) {
  rawCatalog = JSON.parse(fs.readFileSync(localCatalogPath, "utf8"));
} else {
  throw new Error("Neither upstream shared/icons/lindo-icons.json nor tokens/icons.catalog.json found.");
}

const sortedNames = Object.keys(rawCatalog).sort();
const normalized = {};
for (const name of sortedNames) {
  normalized[name] = rawCatalog[name];
}

const catalogJson = JSON.stringify(normalized, null, 2) + "\n";

/* =========================================================================
 * 1. Web / React TypeScript Icons
 * ========================================================================= */
const tsLines = [
  "// GENERATED FILE — DO NOT EDIT DIRECTLY. Run `npm run icons:build` inside `lindo-ui/`.",
  "",
  "export interface LindoIconPathSpec {",
  "  readonly d: string;",
  "  readonly fill?: string;",
  "  readonly fillOpacity?: number;",
  "  readonly fillRule?: \"evenodd\" | \"nonzero\";",
  "  readonly clipRule?: \"evenodd\" | \"nonzero\";",
  "  readonly stroke?: string;",
  "  readonly strokeWidth?: number;",
  "  readonly strokeLinecap?: \"round\" | \"butt\" | \"square\";",
  "  readonly strokeLinejoin?: \"round\" | \"miter\" | \"bevel\";",
  "  readonly transform?: string;",
  "}",
  "",
  "export interface LindoIconSpec {",
  "  readonly viewBox: string;",
  "  readonly category: string;",
  "  readonly paths: readonly LindoIconPathSpec[];",
  "}",
  "",
  `export const LINDO_ICON_NAMES = ${JSON.stringify(sortedNames)} as const;`,
  "",
  "export type LindoIconName = (typeof LINDO_ICON_NAMES)[number];",
  "",
  `export const LINDO_ICONS: Record<LindoIconName, LindoIconSpec> = ${JSON.stringify(normalized)} as const;`,
  "",
];
const tsContent = tsLines.join("\n");

// Tree-shakeable per-icon ESM module (import individual icons + LindoIconSvg via `@lindo/ui-react/icons`
// without pulling the full 157-icon `LINDO_ICONS` lookup table into your bundle).
const treeShakeLines = [
  "// GENERATED FILE — DO NOT EDIT DIRECTLY. Run `npm run icons:build` inside `lindo-ui/`.",
  "// Individual tree-shakeable icon specs & zero-table renderer:",
  "//   import { LindoIconSvg, HomeIcon } from '@lindo/ui-react/icons';",
  'import type { LindoIconSpec } from "./icons";',
  'export { LindoIconSvg, type LindoIconSvgProps } from "../foundations/LindoIconSvg";',
  'export type { LindoIconPathSpec, LindoIconSpec } from "./icons";',
  "",
];
for (const name of sortedNames) {
  treeShakeLines.push(`export const ${name}Icon: LindoIconSpec = ${JSON.stringify(normalized[name])} as const;`);
}
treeShakeLines.push("");
const treeShakeContent = treeShakeLines.join("\n");

/* =========================================================================
 * 2. Android / KMP Jetpack Compose ImageVector Icons
 * ========================================================================= */
function ktStr(s) {
  return JSON.stringify(s);
}

function parseViewBox(vb) {
  const parts = String(vb || "0 0 24 24").trim().split(/\s+/).map(Number);
  return { w: parts[2] || 24, h: parts[3] || 24 };
}

function parseTranslate(tr) {
  if (!tr) return null;
  const m = String(tr).match(/translate\(\s*([+-]?\d+(?:\.\d+)?)\s*(?:,|\s)\s*([+-]?\d+(?:\.\d+)?)\s*\)/i);
  if (!m) return null;
  return { tx: Number(m[1]), ty: Number(m[2]) };
}

function mapCap(cap) {
  if (cap === "square") return "StrokeCap.Square";
  if (cap === "butt") return "StrokeCap.Butt";
  return "StrokeCap.Round";
}

function mapJoin(join) {
  if (join === "bevel") return "StrokeJoin.Bevel";
  if (join === "miter") return "StrokeJoin.Miter";
  return "StrokeJoin.Round";
}

function generateComposeIconsKt() {
  const lines = [
    "// GENERATED FILE — DO NOT EDIT DIRECTLY. Run `npm run icons:build` inside `lindo-ui/`.",
    "package do_.linux.lindoui.tokens",
    "",
    "import androidx.compose.ui.graphics.Color",
    "import androidx.compose.ui.graphics.PathFillType",
    "import androidx.compose.ui.graphics.SolidColor",
    "import androidx.compose.ui.graphics.StrokeCap",
    "import androidx.compose.ui.graphics.StrokeJoin",
    "import androidx.compose.ui.graphics.vector.ImageVector",
    "import androidx.compose.ui.graphics.vector.addPathNodes",
    "import androidx.compose.ui.graphics.vector.group",
    "import androidx.compose.ui.unit.dp",
    "",
    "private data class LindoRawPath(",
    "    val d: String,",
    "    val hasFill: Boolean = false,",
    "    val fillAlpha: Float = 1f,",
    "    val evenOdd: Boolean = false,",
    "    val hasStroke: Boolean = false,",
    "    val strokeWidth: Float = 1.8f,",
    "    val strokeCap: StrokeCap = StrokeCap.Round,",
    "    val strokeJoin: StrokeJoin = StrokeJoin.Round,",
    "    val tx: Float = 0f,",
    "    val ty: Float = 0f,",
    ")",
    "",
    "private fun buildLindoVector(name: String, vw: Float, vh: Float, paths: List<LindoRawPath>): ImageVector {",
    "    return ImageVector.Builder(",
    "        name = name,",
    "        defaultWidth = 24.dp,",
    "        defaultHeight = 24.dp,",
    "        viewportWidth = vw,",
    "        viewportHeight = vh,",
    "    ).apply {",
    "        for (p in paths) {",
    "            val nodes = addPathNodes(p.d)",
    "            val fillBrush = if (p.hasFill) SolidColor(Color.Black.copy(alpha = p.fillAlpha)) else null",
    "            val strokeBrush = if (p.hasStroke) SolidColor(Color.Black) else null",
    "            val fillType = if (p.evenOdd) PathFillType.EvenOdd else PathFillType.NonZero",
    "            if (p.tx != 0f || p.ty != 0f) {",
    "                group(translationX = p.tx, translationY = p.ty) {",
    "                    addPath(",
    "                        pathData = nodes,",
    "                        pathFillType = fillType,",
    "                        fill = fillBrush,",
    "                        stroke = strokeBrush,",
    "                        strokeLineWidth = p.strokeWidth,",
    "                        strokeLineCap = p.strokeCap,",
    "                        strokeLineJoin = p.strokeJoin,",
    "                    )",
    "                }",
    "            } else {",
    "                addPath(",
    "                    pathData = nodes,",
    "                    pathFillType = fillType,",
    "                    fill = fillBrush,",
    "                    stroke = strokeBrush,",
    "                    strokeLineWidth = p.strokeWidth,",
    "                    strokeLineCap = p.strokeCap,",
    "                    strokeLineJoin = p.strokeJoin,",
    "                )",
    "            }",
    "        }",
    "    }.build()",
    "}",
    "",
    "/**",
    ` * Lindo UI Canonical Vector Icon Catalog (${sortedNames.length} icons, synced 1:1 with tokens/icons.catalog.json).`,
    " * Every icon is lazily constructed on first access for zero cold-start overhead.",
    " */",
    "object LindoIcons {",
    `    val allNames: List<String> = listOf(${sortedNames.map(ktStr).join(", ")})`,
    "",
  ];

  for (const name of sortedNames) {
    const def = normalized[name];
    const { w, h } = parseViewBox(def.viewBox);
    const pathExprs = def.paths.map((p) => {
      const hasFill = p.fill !== undefined && p.fill !== "none";
      const hasStroke = p.stroke !== undefined && p.stroke !== "none";
      const args = [`d = ${ktStr(p.d)}`];
      if (hasFill) args.push("hasFill = true");
      if (p.fillOpacity !== undefined && p.fillOpacity !== 1) args.push(`fillAlpha = ${p.fillOpacity}f`);
      if (p.fillRule === "evenodd") args.push("evenOdd = true");
      if (hasStroke) args.push("hasStroke = true");
      if (p.strokeWidth !== undefined && p.strokeWidth !== 1.8) args.push(`strokeWidth = ${p.strokeWidth}f`);
      if (p.strokeLinecap && p.strokeLinecap !== "round") args.push(`strokeCap = ${mapCap(p.strokeLinecap)}`);
      if (p.strokeLinejoin && p.strokeLinejoin !== "round") args.push(`strokeJoin = ${mapJoin(p.strokeLinejoin)}`);
      const tr = parseTranslate(p.transform);
      if (tr) {
        if (tr.tx !== 0) args.push(`tx = ${tr.tx}f`);
        if (tr.ty !== 0) args.push(`ty = ${tr.ty}f`);
      }
      return `LindoRawPath(${args.join(", ")})`;
    });
    lines.push(`    val ${name}: ImageVector by lazy { buildLindoVector(${ktStr(name)}, ${w}f, ${h}f, listOf(${pathExprs.join(", ")})) }`);
  }

  lines.push("");
  lines.push("    fun byName(name: String): ImageVector? = when (name) {");
  for (const name of sortedNames) {
    lines.push(`        ${ktStr(name)} -> ${name}`);
  }
  lines.push("        else -> null");
  lines.push("    }");
  lines.push("}");
  lines.push("");
  return lines.join("\n");
}

const ktContent = generateComposeIconsKt();

/* =========================================================================
 * 3. HarmonyOS NEXT Strict ArkTS Icon Catalog (`LindoIcons.ets`)
 * ========================================================================= */
function generateHarmonyIconsEts() {
  const lines = [
    "// GENERATED FILE — DO NOT EDIT DIRECTLY. Run `npm run icons:build` inside `lindo-ui/`.",
    "",
    "export interface LindoIconPathSpec {",
    "  readonly d: string;",
    "  readonly hasFill: boolean;",
    "  readonly fillOpacity: number;",
    "  readonly evenOdd: boolean;",
    "  readonly hasStroke: boolean;",
    "  readonly strokeWidth: number;",
    "  readonly tx: number;",
    "  readonly ty: number;",
    "}",
    "",
    "export interface LindoIconVectorSpec {",
    "  readonly name: string;",
    "  readonly viewBoxW: number;",
    "  readonly viewBoxH: number;",
    "  readonly paths: LindoIconPathSpec[];",
    "}",
    "",
    `export const LINDO_ICON_NAMES: string[] = [${sortedNames.map((n) => JSON.stringify(n)).join(", ")}];`,
    "",
    "function buildIconSpec(name: string, viewBoxW: number, viewBoxH: number, paths: LindoIconPathSpec[]): LindoIconVectorSpec {",
    "  return { name: name, viewBoxW: viewBoxW, viewBoxH: viewBoxH, paths: paths };",
    "}",
    "",
    "const ICON_SPEC_CACHE: Map<string, LindoIconVectorSpec> = new Map<string, LindoIconVectorSpec>();",
    "",
    "function createBuiltinIconSpec(name: string): LindoIconVectorSpec | undefined {",
    "  switch (name) {",
  ];

  for (const name of sortedNames) {
    const def = normalized[name];
    const { w, h } = parseViewBox(def.viewBox);
    const paths = def.paths.map((p) => {
      const hasFill = p.fill !== undefined && p.fill !== "none";
      const fillOpacity = p.fillOpacity !== undefined ? p.fillOpacity : 1;
      const evenOdd = p.fillRule === "evenodd";
      const hasStroke = p.stroke !== undefined && p.stroke !== "none";
      const strokeWidth = p.strokeWidth !== undefined ? p.strokeWidth : 1.8;
      const tr = parseTranslate(p.transform);
      const tx = tr ? tr.tx : 0;
      const ty = tr ? tr.ty : 0;
      return `{ d: ${JSON.stringify(p.d)}, hasFill: ${hasFill}, fillOpacity: ${fillOpacity}, evenOdd: ${evenOdd}, hasStroke: ${hasStroke}, strokeWidth: ${strokeWidth}, tx: ${tx}, ty: ${ty} }`;
    });
    lines.push(`    case ${JSON.stringify(name)}: return buildIconSpec(${JSON.stringify(name)}, ${w}, ${h}, [${paths.join(", ")}]);`);
  }

  lines.push("    default: return undefined;");
  lines.push("  }");
  lines.push("}");
  lines.push("");
  lines.push("export function getLindoBuiltinIconSpec(name: string): LindoIconVectorSpec | undefined {");
  lines.push("  const cached: LindoIconVectorSpec | undefined = ICON_SPEC_CACHE.get(name);");
  lines.push("  if (cached !== undefined) {");
  lines.push("    return cached;");
  lines.push("  }");
  lines.push("  const created: LindoIconVectorSpec | undefined = createBuiltinIconSpec(name);");
  lines.push("  if (created !== undefined) {");
  lines.push("    ICON_SPEC_CACHE.set(name, created);");
  lines.push("  }");
  lines.push("  return created;");
  lines.push("}");
  lines.push("");
  return lines.join("\n");
}

const etsContent = generateHarmonyIconsEts();

/* =========================================================================
 * 4. iOS / macOS SwiftUI Icon Catalog (`LindoIcons.swift`)
 * ========================================================================= */
function generateSwiftIcons() {
  const lines = [
    "// GENERATED FILE — DO NOT EDIT DIRECTLY. Run `npm run icons:build` inside `lindo-ui/`.",
    "import CoreGraphics",
    "import Foundation",
    "",
    "public struct LindoIconPathSpec: Sendable, Hashable {",
    "    public let d: String",
    "    public let hasFill: Bool",
    "    public let fillOpacity: Double",
    "    public let evenOdd: Bool",
    "    public let hasStroke: Bool",
    "    public let strokeWidth: CGFloat",
    "    public let tx: CGFloat",
    "    public let ty: CGFloat",
    "",
    "    public init(",
    "        d: String,",
    "        hasFill: Bool = false,",
    "        fillOpacity: Double = 1.0,",
    "        evenOdd: Bool = false,",
    "        hasStroke: Bool = false,",
    "        strokeWidth: CGFloat = 1.8,",
    "        tx: CGFloat = 0,",
    "        ty: CGFloat = 0",
    "    ) {",
    "        self.d = d",
    "        self.hasFill = hasFill",
    "        self.fillOpacity = fillOpacity",
    "        self.evenOdd = evenOdd",
    "        self.hasStroke = hasStroke",
    "        self.strokeWidth = strokeWidth",
    "        self.tx = tx",
    "        self.ty = ty",
    "    }",
    "}",
    "",
    "public struct LindoIconVectorSpec: Sendable, Hashable {",
    "    public let name: String",
    "    public let viewBoxW: CGFloat",
    "    public let viewBoxH: CGFloat",
    "    public let paths: [LindoIconPathSpec]",
    "",
    "    public init(name: String, viewBoxW: CGFloat = 24, viewBoxH: CGFloat = 24, paths: [LindoIconPathSpec]) {",
    "        self.name = name",
    "        self.viewBoxW = viewBoxW",
    "        self.viewBoxH = viewBoxH",
    "        self.paths = paths",
    "    }",
    "}",
    "",
    `public enum LindoIcons {`,
    `    public static let allNames: [String] = [${sortedNames.map((n) => JSON.stringify(n)).join(", ")}]`,
    "",
    "    public static func builtinSpec(named name: String) -> LindoIconVectorSpec? {",
    "        switch name {",
  ];

  for (const name of sortedNames) {
    const def = normalized[name];
    const { w, h } = parseViewBox(def.viewBox);
    const paths = def.paths.map((p) => {
      const hasFill = p.fill !== undefined && p.fill !== "none";
      const fillOpacity = p.fillOpacity !== undefined ? p.fillOpacity : 1;
      const evenOdd = p.fillRule === "evenodd";
      const hasStroke = p.stroke !== undefined && p.stroke !== "none";
      const strokeWidth = p.strokeWidth !== undefined ? p.strokeWidth : 1.8;
      const tr = parseTranslate(p.transform);
      const tx = tr ? tr.tx : 0;
      const ty = tr ? tr.ty : 0;
      return `LindoIconPathSpec(d: ${JSON.stringify(p.d)}, hasFill: ${hasFill}, fillOpacity: ${fillOpacity}, evenOdd: ${evenOdd}, hasStroke: ${hasStroke}, strokeWidth: ${strokeWidth}, tx: ${tx}, ty: ${ty})`;
    });
    lines.push(`        case ${JSON.stringify(name)}: return LindoIconVectorSpec(name: ${JSON.stringify(name)}, viewBoxW: ${w}, viewBoxH: ${h}, paths: [${paths.join(", ")}])`);
  }

  lines.push("        default: return nil");
  lines.push("        }");
  lines.push("    }");
  lines.push("}");
  lines.push("");
  return lines.join("\n");
}

const swiftContent = generateSwiftIcons();

const targets = [
  { rel: "tokens/icons.catalog.json", content: catalogJson },
  { rel: "packages/web-react/src/tokens/icons.ts", content: tsContent },
  { rel: "packages/web-react/src/tokens/iconSpecs.ts", content: treeShakeContent },
  { rel: "packages/compose/src/commonMain/kotlin/do_/linux/lindoui/tokens/LindoIcons.kt", content: ktContent },
  { rel: "packages/harmony-arkui/src/main/ets/tokens/LindoIcons.ets", content: etsContent },
  { rel: "packages/ios-swiftui/Sources/LindoUI/Tokens/LindoIcons.swift", content: swiftContent },
];

const drifted = [];
for (const t of targets) {
  const abs = path.join(ROOT, t.rel);
  if (CHECK_MODE) {
    const existing = fs.existsSync(abs) ? fs.readFileSync(abs, "utf8") : null;
    if (existing !== t.content) drifted.push(t.rel);
  } else {
    fs.mkdirSync(path.dirname(abs), { recursive: true });
    fs.writeFileSync(abs, t.content, "utf8");
    console.log(`[icons] wrote ${t.rel} (${sortedNames.length} icons, ${t.content.length} bytes)`);
  }
}

if (CHECK_MODE) {
  if (drifted.length > 0) {
    console.error(`[icons] DRIFT DETECTED in ${drifted.join(", ")}`);
    process.exit(1);
  }
  console.log(`[icons] OK — ${sortedNames.length} icons synced across local catalog, web-react, compose, harmony-arkui & ios-swiftui.`);
}
