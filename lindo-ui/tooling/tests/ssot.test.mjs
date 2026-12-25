import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

import { compileAllTokenOutputs, parseColor as parseTokenColor, resolveSemanticExpr } from "../build-tokens.mjs";
import { compileThemePacks, parseColor as parsePackColor } from "../build-theme-packs.mjs";
import { assertHex6, compileCommunityTokens } from "../build-community.mjs";
import { isRedColor } from "../color-utils.mjs";
import {
  checkCrossPlatformPropParity,
  checkVerifyNeverRed,
  extractArkStructPropsFromSource,
  extractKotlinParamsFromSource,
  extractSwiftInitParamsFromSource,
  findUnregisteredWebExports,
  runGuard,
  scanArkSource,
  scanComposeSource,
  scanSwiftSource,
  scanWebSource,
} from "../check-design-guard.mjs";
import { extractTsPropsFromSource } from "../enrich-registry.mjs";
import { validateAllSsotSchemas, validateDataWithSchema, validateJsonFileWithSchema } from "../validate-schema.mjs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(__dirname, "../..");

test("SSOT semantic $ref and literal mutations penetrate all 4 platform outputs", () => {
  const palette = validateJsonFileWithSchema(path.join(ROOT, "tokens/palette.tokens.json"));
  const semantic = validateJsonFileWithSchema(path.join(ROOT, "tokens/semantic.tokens.json"));
  const foundation = validateJsonFileWithSchema(path.join(ROOT, "tokens/foundation.tokens.json"));

  const mutated = structuredClone(semantic);
  mutated.dark.verifyTint = "#22C55E";
  mutated.dark.verifyBg = "$cardSurface";
  mutated.light.unreadBadgeBg = "$publishBg";

  const outputs = compileAllTokenOutputs(palette, mutated, foundation);
  const byRel = Object.fromEntries(outputs.map((o) => [o.rel, o.content]));

  // 1. Web CSS
  assert.match(byRel["packages/web-react/src/tokens/tokens.css"], /--lindo-verify-tint:\s*#22C55E;/);
  assert.match(byRel["packages/web-react/src/tokens/tokens.css"], /--lindo-verify-bg:\s*var\(--lindo-card-surface\);/);
  assert.match(byRel["packages/web-react/src/tokens/tokens.css"], /--lindo-unread-badge-bg:\s*var\(--lindo-publish-bg\);/);

  // 2. Web TS
  assert.match(byRel["packages/web-react/src/tokens/tokens.ts"], /verifyTint:\s*"#22C55E"/);
  assert.match(byRel["packages/web-react/src/tokens/tokens.ts"], /verifyBg:\s*surface\.cardSurface/);
  assert.match(byRel["packages/web-react/src/tokens/tokens.ts"], /unreadBadgeBg:\s*brandTone\.publishBg/);

  // 3. Android Compose Kotlin
  assert.match(byRel["packages/compose/src/commonMain/kotlin/do_/linux/lindoui/tokens/LindoTokens.kt"], /verifyTint = Color\(0xFF22C55E\)/);
  assert.match(byRel["packages/compose/src/commonMain/kotlin/do_/linux/lindoui/tokens/LindoTokens.kt"], /verifyBg = surface\.cardSurface/);
  assert.match(byRel["packages/compose/src/commonMain/kotlin/do_/linux/lindoui/tokens/LindoTokens.kt"], /unreadBadgeBg = publishBg/);

  // 4. Harmony ArkTS
  assert.match(byRel["packages/harmony-arkui/src/main/ets/tokens/LindoTokens.ets"], /'#22C55E'/);
  assert.match(byRel["packages/harmony-arkui/src/main/ets/tokens/LindoTokens.ets"], /surface\.cardSurface/);
  assert.match(byRel["packages/harmony-arkui/src/main/ets/tokens/LindoTokens.ets"], /publishBg/);

  // 5. iOS SwiftUI
  assert.match(byRel["packages/ios-swiftui/Sources/LindoUI/Tokens/LindoTokens.swift"], /verifyTint: Color\(lindoHex: 0x22C55E\)/);
  assert.match(byRel["packages/ios-swiftui/Sources/LindoUI/Tokens/LindoTokens.swift"], /verifyBg: surface\.cardSurface/);
  assert.match(byRel["packages/ios-swiftui/Sources/LindoUI/Tokens/LindoTokens.swift"], /unreadBadgeBg: publishBg/);

  // 6. SSOT loading motion tokens & Blocker #1 zIndex ladder penetrate platform outputs
  assert.match(byRel["packages/web-react/src/tokens/tokens.css"], /--lindo-motion-spinner:\s*720ms;/);
  assert.match(byRel["packages/web-react/src/tokens/tokens.css"], /--lindo-motion-refresh:\s*760ms;/);
  assert.match(byRel["packages/web-react/src/tokens/tokens.css"], /--lindo-motion-skeleton:\s*900ms;/);
  assert.match(byRel["packages/web-react/src/tokens/tokens.css"], /--lindo-motion-brand-pulse:\s*1400ms;/);
  assert.match(byRel["packages/web-react/src/tokens/tokens.css"], /--lindo-z-modal:\s*1200;/);
  assert.match(byRel["packages/web-react/src/tokens/tokens.css"], /--lindo-z-window-controls:\s*1300;/);
  assert.match(byRel["packages/web-react/src/tokens/tokens.css"], /--lindo-z-lightbox:\s*1400;/);
  assert.match(byRel["packages/web-react/src/tokens/tokens.css"], /--lindo-z-toast:\s*1500;/);
  assert.match(byRel["packages/web-react/src/tokens/tokens.ts"], /"windowControls":\s*1300/);
  assert.match(byRel["packages/web-react/src/tokens/tokens.ts"], /"toast":\s*1500/);
  assert.match(byRel["packages/web-react/src/tokens/tokens.ts"], /"spinnerMs":\s*720/);
  assert.match(byRel["packages/compose/src/commonMain/kotlin/do_/linux/lindoui/tokens/LindoTokens.kt"], /const val MotionRefreshSpinMs = 760/);
  assert.match(byRel["packages/harmony-arkui/src/main/ets/tokens/LindoTokens.ets"], /MOTION_BRAND_PULSE_MS: number = 1400/);
  assert.match(byRel["packages/ios-swiftui/Sources/LindoUI/Tokens/LindoTokens.swift"], /motionBrandPulseSeconds: Double = 1\.40/);

  // 7. Dedicated onDarkInk / onLightInk tokens penetrate all 4 platforms
  assert.match(byRel["packages/web-react/src/tokens/tokens.css"], /--lindo-on-dark-ink:\s*#F8FAFC;/);
  assert.match(byRel["packages/web-react/src/tokens/tokens.css"], /--lindo-on-light-ink:\s*#111827;/);
  assert.match(byRel["packages/web-react/src/tokens/tokens.ts"], /export const LINDO_ON_DARK_INK = "#F8FAFC"/);
  assert.match(byRel["packages/web-react/src/tokens/tokens.ts"], /export const LINDO_ON_LIGHT_INK = "#111827"/);
  assert.match(byRel["packages/compose/src/commonMain/kotlin/do_/linux/lindoui/tokens/LindoTokens.kt"], /val OnDarkInk = Color\(0xFFF8FAFC\)/);
  assert.match(byRel["packages/compose/src/commonMain/kotlin/do_/linux/lindoui/tokens/LindoTokens.kt"], /val OnLightInk = Color\(0xFF111827\)/);
  assert.match(byRel["packages/harmony-arkui/src/main/ets/tokens/LindoTokens.ets"], /static readonly ON_DARK_INK: string = '#F8FAFC';/);
  assert.match(byRel["packages/harmony-arkui/src/main/ets/tokens/LindoTokens.ets"], /static readonly ON_LIGHT_INK: string = '#111827';/);
  assert.match(byRel["packages/ios-swiftui/Sources/LindoUI/Tokens/LindoTokens.swift"], /public static let onDarkInk = Color\(lindoHex: 0xF8FAFC\)/);
  assert.match(byRel["packages/ios-swiftui/Sources/LindoUI/Tokens/LindoTokens.swift"], /public static let onLightInk = Color\(lindoHex: 0x111827\)/);
});

test("B-2: SSOT color parsers and semantic $ref resolver fail closed including prototype chain keys", () => {
  for (const protoKey of ["$constructor", "$toString", "$valueOf", "$__proto__", "$hasOwnProperty", "$unknownSurface"]) {
    assert.throws(() => resolveSemanticExpr(protoKey, "css"), /Unresolvable semantic \$ref/, `Expected ${protoKey} to fail closed`);
    assert.throws(() => resolveSemanticExpr(protoKey, "ts"), /Unresolvable semantic \$ref/);
    assert.throws(() => resolveSemanticExpr(protoKey, "kt"), /Unresolvable semantic \$ref/);
    assert.throws(() => resolveSemanticExpr(protoKey, "ark"), /Unresolvable semantic \$ref/);
    assert.throws(() => resolveSemanticExpr(protoKey, "swift"), /Unresolvable semantic \$ref/);
  }
  assert.throws(() => parseTokenColor("not-a-color"), /Unsupported color literal/);
  assert.throws(() => parseTokenColor("rgba(300, 0, 0, 1)"), /Out-of-range/);
  assert.throws(() => parsePackColor("red"), /Unsupported color literal/);
  assert.throws(() => parsePackColor("#123"), /Unsupported color literal/);
  assert.throws(() => assertHex6("#GGGGGG"), /Invalid #RRGGBB/);
  assert.throws(() => assertHex6("rgba(0,0,0,1)"), /Invalid #RRGGBB/);
});

test("P0-1 & B-3: Verify-Never-Red RGBA guard scans all 7 brands (incl. IDEAL_RED), rgba, 8-digit hex & ThemePacks", () => {
  const palette = validateJsonFileWithSchema(path.join(ROOT, "tokens/palette.tokens.json"));
  const semantic = validateJsonFileWithSchema(path.join(ROOT, "tokens/semantic.tokens.json"));

  // Current SSOT semantic verifyTint must NOT be bound to $accent (otherwise IDEAL_RED turns verify banners red!)
  assert.notEqual(semantic.light.verifyTint, "$accent");
  assert.notEqual(semantic.dark.verifyTint, "$accent");
  assert.equal(checkVerifyNeverRed(semantic, palette, []).length, 0);

  // Re-binding verifyTint back to $accent MUST fail closed because of built-in IDEAL_RED!
  const mutAccent = structuredClone(semantic);
  mutAccent.dark.verifyTint = "$accent";
  const accentFailures = checkVerifyNeverRed(mutAccent, palette, []);
  assert.ok(
    accentFailures.some((f) => f.includes("IDEAL_RED")),
    "Binding verifyTint to $accent must fail Verify-Never-Red on IDEAL_RED"
  );

  // Direct RGBA & 8-digit hex (#AARRGGBB) red detection
  assert.equal(isRedColor("#EF4444"), true);
  assert.equal(isRedColor("#CCEF4444"), true);
  assert.equal(isRedColor("rgba(239, 68, 68, 0.85)"), true);
  assert.equal(isRedColor("rgba(220, 38, 38, 0.09)"), true);
  assert.equal(isRedColor("#F59E0B"), false); // warm gold
  assert.equal(isRedColor("#92400E"), false); // light verify amber (>= 5.45:1 WCAG AA across all light surfaces)
  assert.equal(isRedColor("#FCD34D"), false); // dark verify gold
  assert.equal(isRedColor("#9E472A"), false); // terracotta winter_hearth

  // 1. rgba(...) bypass attempt
  const mutRgba = structuredClone(semantic);
  mutRgba.dark.verifyTint = "rgba(239, 68, 68, 0.9)";
  assert.ok(checkVerifyNeverRed(mutRgba, palette, []).length > 0);

  // 2. 8-digit hex bypass attempt
  const mutHex8 = structuredClone(semantic);
  mutHex8.light.verifyBg = "#33DC2626";
  assert.ok(checkVerifyNeverRed(mutHex8, palette, []).length > 0);

  // 3. ThemePack explicit red verifyTint override fails closed
  const redVerifyPack = {
    id: "evil_red_pack",
    label: "Evil Red",
    semantic: { dark: { verifyTint: "#EF4444" } },
  };
  assert.ok(
    checkVerifyNeverRed(semantic, palette, [redVerifyPack]).some((f) => f.includes("evil_red_pack")),
    "ThemePack red verifyTint must trigger Verify-Never-Red violation"
  );
});

test("B-1: Brace-balanced TS props extractor handles nested types & all 99 registered components have non-empty props", () => {
  const sample = `
    export interface SampleProps<T extends string> {
      /** Trigger render prop with nested object type */
      trigger: (props: {
        ref: React.RefObject<HTMLButtonElement | null>;
        onClick: () => void;
      }) => React.ReactNode;
      items: readonly T[];
      align?: "start" | "end";
      className?: string;
    }
  `;
  assert.deepEqual(extractTsPropsFromSource(sample, "Sample"), ["trigger", "items", "align?"]);

  const registry = JSON.parse(fs.readFileSync(path.join(ROOT, "specs/component-registry.json"), "utf8"));
  assert.equal(registry.components.length, 99);
  for (const c of registry.components) {
    assert.ok(Array.isArray(c.props) && c.props.length > 0, `Component ${c.id} has empty props[]`);
    for (const p of ["webReact", "compose", "harmonyArkui", "iosSwiftui"]) {
      assert.ok(c.platforms[p].sourcePath, `Component ${c.id} missing sourcePath for ${p}`);
      assert.ok(fs.existsSync(path.join(ROOT, c.platforms[p].sourcePath)), `Missing file ${c.platforms[p].sourcePath}`);
    }
  }
});

test("JSON Schemas reject malformed payloads, unknown keywords, and enforce sibling constraints with $ref", () => {
  const validated = validateAllSsotSchemas(ROOT);
  assert.ok(validated.length >= 10, `Expected >= 10 validated SSOT JSON files, got ${validated.length}`);

  const semSchema = JSON.parse(fs.readFileSync(path.join(ROOT, "tokens/schemas/semantic.tokens.schema.json"), "utf8"));
  assert.throws(() => validateDataWithSchema({ version: "1.0.0" }, semSchema), /missing required property "light"/);

  // Unknown keyword fail-closed (even inside unvisited $defs branch!)
  assert.throws(
    () => validateDataWithSchema("abc", { type: "string", bogusKeyword: true }),
    /unsupported schema keyword "bogusKeyword"/
  );
  assert.throws(
    () =>
      validateDataWithSchema("abc", {
        type: "string",
        $defs: { unusedBranch: { type: "number", hiddenUnsupported: 42 } },
      }),
    /unsupported schema keyword "hiddenUnsupported"/
  );

  // Circular $ref must fail closed without stack overflow
  const cyclicSchema = {
    $defs: {
      loopA: { $ref: "#/$defs/loopB" },
      loopB: { $ref: "#/$defs/loopA" },
    },
    $ref: "#/$defs/loopA",
  };
  assert.throws(() => validateDataWithSchema("x", cyclicSchema), /circular schema \$ref/);

  // Sibling keyword alongside $ref must still be enforced
  const refWithSibling = {
    $defs: { base: { type: "string" } },
    $ref: "#/$defs/base",
    minLength: 5,
  };
  assert.throws(() => validateDataWithSchema("abc", refWithSibling), /minLength 5/);
  assert.equal(validateDataWithSchema("abcdef", refWithSibling), true);
});

test("build-theme-packs preserves brand.swatch, brand.logoDo, semantic, radius, extensions on all 4 platforms", () => {
  const samplePack = {
    id: "test_pack",
    label: "测试主题包",
    kind: "custom",
    brand: {
      swatch: "#11AA22",
      logoDo: "#334455",
      dark: { accent: "#66CCFF" },
    },
    semantic: {
      dark: { danger: "#FF5566", likeFg: "#FF7788" },
    },
    radius: { xs: 4, md: 12 },
    extensions: { atmosphereTint: "rgba(10, 20, 30, 0.1)" },
  };
  const outputs = compileThemePacks([samplePack]);
  const byRel = Object.fromEntries(outputs.map((o) => [o.rel, o.content]));

  assert.match(byRel["packages/compose/src/commonMain/kotlin/do_/linux/lindoui/tokens/LindoThemePacks.kt"], /brandSwatch = Color\(0xFF11AA22\)/);
  assert.match(byRel["packages/compose/src/commonMain/kotlin/do_/linux/lindoui/tokens/LindoThemePacks.kt"], /brandLogoDo = Color\(0xFF334455\)/);
  assert.match(byRel["packages/compose/src/commonMain/kotlin/do_/linux/lindoui/tokens/LindoThemePacks.kt"], /danger = Color\(0xFFFF5566\)/);
  assert.match(byRel["packages/compose/src/commonMain/kotlin/do_/linux/lindoui/tokens/LindoThemePacks.kt"], /md = 12\.dp/);

  assert.match(byRel["packages/harmony-arkui/src/main/ets/tokens/LindoThemePacks.ets"], /brandSwatch: "#11AA22"/);
  assert.match(byRel["packages/harmony-arkui/src/main/ets/tokens/LindoThemePacks.ets"], /brandLogoDo: "#334455"/);
  assert.match(byRel["packages/harmony-arkui/src/main/ets/tokens/LindoThemePacks.ets"], /danger: "#FF5566"/);
  assert.match(byRel["packages/harmony-arkui/src/main/ets/tokens/LindoThemePacks.ets"], /md: 12/);

  assert.match(byRel["packages/ios-swiftui/Sources/LindoUI/Tokens/LindoThemePacks.swift"], /brandSwatch: Color\(lindoHex: 0x11AA22\)/);
  assert.match(byRel["packages/ios-swiftui/Sources/LindoUI/Tokens/LindoThemePacks.swift"], /brandLogoDo: Color\(lindoHex: 0x334455\)/);
  assert.match(byRel["packages/ios-swiftui/Sources/LindoUI/Tokens/LindoThemePacks.swift"], /danger: Color\(lindoHex: 0xFF5566\)/);
  assert.match(byRel["packages/ios-swiftui/Sources/LindoUI/Tokens/LindoThemePacks.swift"], /md: 12/);
});

test("build-community emits all 8 ArkTS constants, lowercase holographicTitles, and Web resetLindoCustomRules", () => {
  const src = validateJsonFileWithSchema(path.join(ROOT, "tokens/community.tokens.json"));
  const outputs = compileCommunityTokens(src);
  const byRel = Object.fromEntries(outputs.map((o) => [o.rel, o.content]));

  const ark = byRel["packages/harmony-arkui/src/main/ets/tokens/LindoCommunityTokens.ets"];
  for (const name of [
    "LINDO_DEFAULT_CATEGORY_ICON_NAME",
    "LINDO_DEFAULT_CATEGORY_COLOR",
    "LINDO_DEFAULT_TAG_ICON_NAME",
    "LINDO_HOLOGRAPHIC_GRADIENT_DARK",
    "LINDO_HOLOGRAPHIC_GRADIENT_LIGHT",
    "LINDO_BADGE_GOLD_COLOR",
    "LINDO_BADGE_SILVER_COLOR",
    "LINDO_BADGE_BRONZE_COLOR",
  ]) {
    assert.ok(ark.includes(`export const ${name}`), `Missing ArkTS constant ${name}`);
  }
  assert.match(byRel["packages/web-react/src/tokens/community.ts"], /export function resetLindoCustomRules\(\)/);
});

test("B-4: Web @lindo/ui-react/icons AND main-entry fixed-icon components truly tree-shake without bundling LINDO_ICONS", async () => {
  const pkg = JSON.parse(fs.readFileSync(path.join(ROOT, "packages/web-react/package.json"), "utf8"));
  assert.deepEqual(
    pkg.sideEffects,
    ["*.css"],
    'packages/web-react/package.json must declare "sideEffects": ["*.css"] so stylesheets are preserved while JS tree-shakes'
  );

  // Real bundler tree-shake check using Vite from workspace package
  const viteEntry = [
    path.join(ROOT, "packages/web-react/node_modules/vite/dist/node/index.js"),
    path.join(ROOT, "playground/node_modules/vite/dist/node/index.js"),
    path.join(ROOT, "node_modules/vite/dist/node/index.js"),
  ].find((p) => fs.existsSync(p));
  assert.ok(viteEntry, "vite must be installed in workspace to verify tree-shaking");
  const { build } = await import(viteEntry);
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "lindo-ui-treeshake-"));
  const iconEntryPath = path.join(tmpDir, "icon-entry.ts");
  const mainEntryPath = path.join(tmpDir, "main-entry.ts");
  fs.writeFileSync(
    iconEntryPath,
    `import { LindoIconSvg, HomeIcon } from ${JSON.stringify(path.join(ROOT, "packages/web-react/src/tokens/iconSpecs.ts"))};\nexport const Demo = () => LindoIconSvg({ spec: HomeIcon, size: 16 });\n`,
    "utf8"
  );
  fs.writeFileSync(
    mainEntryPath,
    `import {
      LindoSwitch,
      LindoCheckbox,
      LindoBottomSheet,
      LindoSelect,
      LindoImageLightbox,
      LindoToastHost,
      LindoSelectionQuoteBar,
      LindoPageTopBar,
      LindoAppIconTile,
      LindoRefreshButton,
      LindoRadioGroup,
      LindoThemeSwatchPicker,
      LindoFloorActionBar,
      LindoLoadStateFooter,
      LindoPageLoader,
      LindoLoadFailure,
      LindoProgressBar,
      LindoUploadStatusBar,
      LindoFullScreenPage,
      LindoFloorScrubberRail,
      LindoPollCard,
      LindoInlineQuoteCard,
      LindoChatBubble,
      LindoChatComposerBar,
      LindoNewItemsPill,
      LindoTypographyPanel,
      LindoTocPanel,
      LindoRevisionDiffView,
      LindoSuggestionStrip,
      LindoDataTable,
      LindoAccordion,
      LindoPostHeaderLine,
      LindoInTopicFindBar,
      LindoFloatingEdgeFab,
      LindoPinnedTopicsBar,
      LindoEarlierRepliesDivider,
      LindoPullRefreshContainer,
      LindoDateRangeBar,
      LindoTopicMapStrip,
      LindoReactionPicker,
      LindoFileAttachmentCard,
      LindoInlineConfirmBar,
      LindoActivityRow,
      LindoShortcutGuide,
      LindoButtonBase,
      LindoIconSvgButton,
    } from ${JSON.stringify(path.join(ROOT, "packages/web-react/src/index.ts"))};
    export {
      LindoSwitch,
      LindoCheckbox,
      LindoBottomSheet,
      LindoSelect,
      LindoImageLightbox,
      LindoToastHost,
      LindoSelectionQuoteBar,
      LindoPageTopBar,
      LindoAppIconTile,
      LindoRefreshButton,
      LindoRadioGroup,
      LindoThemeSwatchPicker,
      LindoFloorActionBar,
      LindoLoadStateFooter,
      LindoPageLoader,
      LindoLoadFailure,
      LindoProgressBar,
      LindoUploadStatusBar,
      LindoFullScreenPage,
      LindoFloorScrubberRail,
      LindoPollCard,
      LindoInlineQuoteCard,
      LindoChatBubble,
      LindoChatComposerBar,
      LindoNewItemsPill,
      LindoTypographyPanel,
      LindoTocPanel,
      LindoRevisionDiffView,
      LindoSuggestionStrip,
      LindoDataTable,
      LindoAccordion,
      LindoPostHeaderLine,
      LindoInTopicFindBar,
      LindoFloatingEdgeFab,
      LindoPinnedTopicsBar,
      LindoEarlierRepliesDivider,
      LindoPullRefreshContainer,
      LindoDateRangeBar,
      LindoTopicMapStrip,
      LindoReactionPicker,
      LindoFileAttachmentCard,
      LindoInlineConfirmBar,
      LindoActivityRow,
      LindoShortcutGuide,
      LindoButtonBase,
      LindoIconSvgButton,
    };\n`,
    "utf8"
  );
  try {
    // 1. Isolated @lindo/ui-react/icons entry < 2 KB
    const iconOutput = await build({
      root: path.join(ROOT, "packages/web-react"),
      configFile: false,
      logLevel: "silent",
      build: {
        write: false,
        minify: true,
        lib: { entry: iconEntryPath, formats: ["es"], fileName: "icon-bundle" },
        rollupOptions: { external: ["react", "react-dom", "react/jsx-runtime"] },
      },
    });
    const iconChunk = (Array.isArray(iconOutput) ? iconOutput[0] : iconOutput).output[0];
    const iconBytes = Buffer.byteLength(iconChunk.code, "utf8");
    assert.ok(iconBytes < 2048, `Single-icon tree-shaken bundle should be < 2 KB, got ${iconBytes} bytes`);
    assert.ok(!iconChunk.code.includes("LINDO_ICONS"), "Tree-shaken bundle must not contain full LINDO_ICONS table");
    assert.ok(!iconChunk.code.includes("BoostRocket"), "Tree-shaken bundle must not contain unreferenced icons");

    // 2. Main @lindo/ui-react entry importing 17 fixed-icon components MUST NOT bundle LINDO_ICONS (68.6 KB)
    const mainOutput = await build({
      root: path.join(ROOT, "packages/web-react"),
      configFile: false,
      logLevel: "silent",
      build: {
        write: false,
        minify: true,
        lib: { entry: mainEntryPath, formats: ["es"], fileName: "main-bundle" },
        rollupOptions: { external: ["react", "react-dom", "react/jsx-runtime"] },
      },
    });
    const mainChunk = (Array.isArray(mainOutput) ? mainOutput[0] : mainOutput).output[0];
    assert.ok(!mainChunk.code.includes("LINDO_ICONS"), "Main-entry fixed-icon components must not bundle full LINDO_ICONS");
    assert.ok(!mainChunk.code.includes("FaPiggyBank"), "Main-entry fixed-icon components must not bundle unrelated FontAwesome icons");
    assert.ok(!mainChunk.code.includes("AppleLogo"), "Main-entry fixed-icon components must not bundle unrelated platform icons");
  } finally {
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
});

test("check-design-guard catches redlines across all 4 platforms, handles multi-line JSX with =>, and passes repo cleanly", () => {
  // Multi-line JSX with `=>` inside attributes must NOT prematurely end tag scanning
  const multiLineSafeToggle = [
    "<input",
    '  type="checkbox"',
    "  onChange={(e) => handle(e.target.checked)}",
    '  className="sr-only"',
    "/>",
  ].join("\n");
  assert.equal(scanWebSource("packages/web-react/src/forms/LindoToggle.tsx", multiLineSafeToggle).length, 0);

  const bypassAttempt = [
    'const x = <span className="sr-only">label</span>;',
    'const bad = <input type="checkbox" onChange={(e) => toggle(e)} checked />;',
  ].join("\n");
  const webViolations = scanWebSource("packages/web-react/src/forms/Fake.tsx", bypassAttempt);
  assert.equal(webViolations.length, 1);
  assert.equal(webViolations[0].code, "RAW_CHECKBOX_INPUT");
  assert.equal(webViolations[0].line, 2);

  const webGlassAndColor = [
    'const a = <div className="min-h-[34px] max-h-[620px]" />;',
    'const b = <div className="backdrop-blur-md bg-red-500 animate-bounce h-[34px]" style={{ color: "var(--on-accent)" }} />;',
  ].join("\n");
  const v2 = scanWebSource("packages/web-react/src/overlays/LindoModalShell.tsx", webGlassAndColor);
  const codes = new Set(v2.map((v) => v.code));
  assert.ok(codes.has("GLASS_BLUR_OUTSIDE_ALLOWLIST"));
  assert.ok(codes.has("BANNED_TW_RED_BG"));
  assert.ok(codes.has("BANNED_ANIMATE_BOUNCE"));
  assert.ok(codes.has("FIXED_HEIGHT_BLACK_HOLE"));
  assert.ok(codes.has("ILLEGAL_CSS_VAR_ON_ACCENT"));
  assert.ok(v2.every((v) => v.line === 2));

  const composeV = scanComposeSource(
    "packages/compose/src/commonMain/overlays/LindoStatusFeedback.kt",
    "val x = 1\nval cp = java.lang.Character.codePointAt(s, 0)\nAlertDialog()\nLindoStatusKind.VERIFY -> palette.semantic.danger\nModifier.blur(8.dp)"
  );
  assert.ok(composeV.some((v) => v.code === "COMPOSE_COMMONMAIN_JVM_ONLY" && v.line === 2));
  assert.ok(composeV.some((v) => v.code === "COMPOSE_RAW_MATERIAL_OVERLAY" && v.line === 3));
  assert.ok(composeV.some((v) => v.code === "COMPOSE_VERIFY_RED_FORBIDDEN" && v.line === 4));
  assert.ok(composeV.some((v) => v.code === "COMPOSE_BLUR_OUTSIDE_ALLOWLIST" && v.line === 5));

  const arkV = scanArkSource(
    "packages/harmony-arkui/src/main/ets/overlays/Fake.ets",
    "const x: any = 1;\n.backgroundBlurStyle(BlurStyle.Thin)\n.height(620)\nAlertDialog.show({ message: 'x' })\n.backdropBlur(12)"
  );
  assert.ok(arkV.some((v) => v.code === "ARKTS_FORBIDDEN_ANY" && v.line === 1));
  assert.ok(arkV.some((v) => v.code === "ARKUI_BLUR_OUTSIDE_ALLOWLIST" && v.line === 2));
  assert.ok(arkV.some((v) => v.code === "ARKUI_FIXED_HEIGHT_BLACK_HOLE" && v.line === 3));
  assert.ok(arkV.some((v) => v.code === "ARKUI_RAW_SYSTEM_DIALOG" && v.line === 4));
  assert.ok(arkV.some((v) => v.code === "ARKUI_BLUR_OUTSIDE_ALLOWLIST" && v.line === 5));

  // R4-01: Verify banner CTA button MUST NOT use brand-accent primary on any platform
  assert.ok(
    scanWebSource(
      "packages/web-react/src/overlays/LindoStatusFeedback.tsx",
      'const btn = <LindoButtonBase variant={kind === "verify" ? "primary" : "tonal"} />;'
    ).some((v) => v.code === "WEB_VERIFY_CTA_PRIMARY_FORBIDDEN")
  );
  assert.ok(
    scanComposeSource(
      "packages/compose/src/commonMain/overlays/LindoStatusFeedback.kt",
      "variant = if (kind == LindoStatusKind.VERIFY) LindoButtonVariant.PRIMARY else LindoButtonVariant.TONAL"
    ).some((v) => v.code === "COMPOSE_VERIFY_CTA_PRIMARY_FORBIDDEN")
  );
  assert.ok(
    scanArkSource(
      "packages/harmony-arkui/src/main/ets/overlays/LindoStatusFeedback.ets",
      "variant: this.kind === 'verify' ? 'primary' : 'tonal'"
    ).some((v) => v.code === "ARKUI_VERIFY_CTA_PRIMARY_FORBIDDEN")
  );
  assert.ok(
    scanSwiftSource(
      "packages/ios-swiftui/Sources/LindoUI/Overlays/LindoStatusFeedback.swift",
      "variant: kind == .verify ? .primary : .tonal"
    ).some((v) => v.code === "SWIFTUI_VERIFY_CTA_PRIMARY_FORBIDDEN")
  );

  const swiftV = scanSwiftSource(
    "packages/ios-swiftui/Sources/LindoUI/Overlays/LindoStatusFeedback.swift",
    "let c = Color(lindoHex: 0x0EA5E9)\n.background(.ultraThinMaterial)\ncase .verify: return p.semantic.danger\n.alert(\"x\", isPresented: $b) {}\nToggle(\"x\", isOn: $b)"
  );
  assert.ok(swiftV.some((v) => v.code === "BANNED_HEX_0EA5E9" && v.line === 1));
  assert.ok(swiftV.some((v) => v.code === "SWIFTUI_HARDCODED_HEX_OUTSIDE_TOKENS" && v.line === 1));
  assert.ok(swiftV.some((v) => v.code === "SWIFTUI_MATERIAL_OUTSIDE_ALLOWLIST" && v.line === 2));
  assert.ok(swiftV.some((v) => v.code === "SWIFTUI_VERIFY_RED_FORBIDDEN" && v.line === 3));
  assert.ok(swiftV.some((v) => v.code === "SWIFTUI_RAW_SYSTEM_DIALOG" && v.line === 4));
  assert.ok(swiftV.some((v) => v.code === "SWIFTUI_RAW_TOGGLE" && v.line === 5));

  // Anti-R1–R5 dedicated guard rules across all 4 platforms
  const webIconsLeak = scanWebSource(
    "packages/web-react/src/primitives/LindoProgressBar.tsx",
    'import { LINDO_ICONS } from "../tokens/icons";\nconst x = LINDO_ICONS.Check;'
  );
  assert.ok(webIconsLeak.some((v) => v.code === "WEB_LINDO_ICONS_OUTSIDE_ALLOWLIST"));
  assert.equal(
    scanWebSource("packages/web-react/src/foundations/LindoIcon.tsx", 'import { LINDO_ICONS } from "../tokens/icons";').length,
    0
  );

  const webUploadBad = scanWebSource(
    "packages/web-react/src/overlays/LindoUploadStatusBar.tsx",
    'const tone = status === "needsVerify" ? "var(--lindo-danger)" : "ok";\nconst v = status === "needsVerify" ? "primary" : "tonal";'
  );
  assert.ok(webUploadBad.some((v) => v.code === "WEB_UPLOAD_VERIFY_RED_FORBIDDEN"));
  assert.ok(webUploadBad.some((v) => v.code === "WEB_UPLOAD_VERIFY_CTA_PRIMARY_FORBIDDEN"));

  const composeDdBad = scanComposeSource(
    "packages/compose/src/commonMain/overlays/LindoPopoverMenu.kt",
    "DropdownMenu(expanded = open, onDismissRequest = onDismiss) {}"
  );
  assert.ok(composeDdBad.some((v) => v.code === "COMPOSE_DROPDOWN_MISSING_STYLE"));
  const composeDdOk = scanComposeSource(
    "packages/compose/src/commonMain/overlays/LindoPopoverMenu.kt",
    "DropdownMenu(expanded = open, onDismissRequest = onDismiss, shape = shape, containerColor = palette.surface.elevatedSurface) {}"
  );
  assert.equal(composeDdOk.length, 0);

  const arkR4Bad = scanArkSource(
    "packages/harmony-arkui/src/main/ets/overlays/LindoUploadStatusBar.ets",
    [
      "@Prop badOpt?: boolean = false;",
      "const t = setInterval(() => {}, 100);",
      ".bindSheet($$this.open, this.body(), { detents: [SheetSize.MEDIUM], backgroundColor: '#000' })",
      ".responseRegion({ x: -12, y: -8, width: 44, height: 44 })",
      "case 'needsVerify': return p.semantic.danger;",
      "const v = status === 'needsVerify' ? 'primary' : 'tonal';",
    ].join("\n")
  );
  assert.ok(arkR4Bad.some((v) => v.code === "ARKUI_OPTIONAL_PROP_SYNTAX" && v.line === 1));
  assert.ok(arkR4Bad.some((v) => v.code === "ARKUI_SET_INTERVAL_FORBIDDEN" && v.line === 2));
  assert.ok(arkR4Bad.some((v) => v.code === "ARKUI_BINDSHEET_MISSING_BLUR_NONE" && v.line === 3));
  assert.ok(arkR4Bad.some((v) => v.code === "ARKUI_NEGATIVE_X_RESPONSE_REGION" && v.line === 4));
  assert.ok(arkR4Bad.some((v) => v.code === "ARKUI_UPLOAD_VERIFY_RED_FORBIDDEN" && v.line === 5));
  assert.ok(arkR4Bad.some((v) => v.code === "ARKUI_UPLOAD_VERIFY_CTA_PRIMARY_FORBIDDEN" && v.line === 6));

  const swiftR5Bad = scanSwiftSource(
    "packages/ios-swiftui/Sources/LindoUI/Overlays/LindoUploadStatusBar.swift",
    [
      "let erased = AnyView(EmptyView())",
      'Text("hi").accessibilityIdentifier("")',
      'Text("hi").accessibilityIdentifier(accessibilityId ?? "")',
      "case .needsVerify: return p.semantic.danger",
      "let v = status == .needsVerify ? .primary : .tonal",
    ].join("\n")
  );
  assert.ok(swiftR5Bad.some((v) => v.code === "SWIFTUI_FORBIDDEN_ANYVIEW" && v.line === 1));
  assert.ok(swiftR5Bad.some((v) => v.code === "SWIFTUI_EMPTY_ACCESSIBILITY_ID" && v.line === 2));
  assert.ok(swiftR5Bad.some((v) => v.code === "SWIFTUI_EMPTY_ACCESSIBILITY_ID" && v.line === 3));
  assert.ok(swiftR5Bad.some((v) => v.code === "SWIFTUI_UPLOAD_VERIFY_RED_FORBIDDEN" && v.line === 4));
  assert.ok(swiftR5Bad.some((v) => v.code === "SWIFTUI_UPLOAD_VERIFY_CTA_PRIMARY_FORBIDDEN" && v.line === 5));

  const fullGuard = runGuard(ROOT);
  assert.equal(fullGuard.ok, true, `Full repo guard failed: ${JSON.stringify(fullGuard.violations)}`);

  // Reverse-discovery check catches any unregistered exported Lindo* component in web-react/src/index.ts
  const fakeBarrel = `
    export { LindoButton, LindoMysteryUnregistered, type LindoMysteryProps } from "./x";
    export { LindoIconSvg, LindoButton as Button } from "./y";
  `;
  const unregistered = findUnregisteredWebExports(fakeBarrel, {
    components: [{ platforms: { webReact: { symbol: "LindoButton" } } }],
  });
  assert.deepEqual(
    unregistered.map((u) => u.symbol),
    ["LindoMysteryUnregistered"]
  );
});

test("Cross-platform param extractors and prop-parity checker catch single-platform drift accurately", () => {
  const ktParams = extractKotlinParamsFromSource(
    `
    @Composable
    fun LindoDemo(value: String, tier: LindoTier = LindoTier.EXTERNAL, onQuickSubmit: ((String) -> Unit)? = null) {}
    @Composable
    fun LindoDemo(value: TextFieldValue, extraSlot: (@Composable () -> Unit)? = null) {}
    `,
    "LindoDemo"
  );
  assert.ok(ktParams.has("tier"));
  assert.ok(ktParams.has("onQuickSubmit"));
  assert.ok(ktParams.has("extraSlot"));

  const arkProps = extractArkStructPropsFromSource(
    `
    @Component
    export struct LindoDemo {
      @Consume('lindoTheme') theme: LindoThemeState;
      @Prop tier: LindoExternalLinkTier = 'external';
      @Prop @Watch('onReset') resetKey: number = 0;
      @State private hidden: boolean = false;
      @BuilderParam trailingSlot: () => void = emptyBuilder;
      onQuickSubmit?: (v: string) => void = undefined;
      build() {}
    }
    `,
    "LindoDemo"
  );
  assert.ok(arkProps.has("tier"));
  assert.ok(arkProps.has("resetKey"));
  assert.ok(arkProps.has("trailingSlot"));
  assert.ok(arkProps.has("onQuickSubmit"));
  assert.ok(!arkProps.has("hidden"));

  const swiftParams = extractSwiftInitParamsFromSource(
    `
    public struct LindoDemo<Trailing: View>: View {
      public let tier: LindoExternalLinkTier
      public init(tier: LindoExternalLinkTier = .external, @ViewBuilder trailing: () -> Trailing) {
        self.tier = tier
      }
    }
    public extension LindoDemo where Trailing == EmptyView {
      public init(tier: LindoExternalLinkTier = .external, keepSpinOnReduceMotion: Bool = true) {
        self.tier = tier
      }
    }
    `,
    "LindoDemo"
  );
  assert.ok(swiftParams.has("tier"));
  assert.ok(swiftParams.has("trailing"));
  assert.ok(swiftParams.has("keepSpinOnReduceMotion"));

  // Verify checkCrossPlatformPropParity detects a missing prop on one platform in a temp workspace
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "lindo-ui-parity-"));
  try {
    fs.writeFileSync(path.join(tmpDir, "demo.tsx"), "export interface LindoDemoProps { tier?: string; }\nexport function LindoDemo() {}", "utf8");
    fs.writeFileSync(path.join(tmpDir, "demo.kt"), "@Composable fun LindoDemo(risky: Boolean = false) {}", "utf8");
    fs.writeFileSync(path.join(tmpDir, "demo.ets"), "@Component export struct LindoDemo { @Prop tier: string = 'external'; build() {} }", "utf8");
    fs.writeFileSync(path.join(tmpDir, "demo.swift"), "public struct LindoDemo { public init(tier: String = \"external\") {} }", "utf8");

    const fakeRegistry = {
      components: [
        {
          id: "LD-DEMO",
          props: ["tier?"],
          platforms: {
            webReact: { symbol: "LindoDemo", sourcePath: "demo.tsx" },
            compose: { symbol: "LindoDemo", sourcePath: "demo.kt" },
            harmonyArkui: { symbol: "LindoDemo", sourcePath: "demo.ets" },
            iosSwiftui: { symbol: "LindoDemo", sourcePath: "demo.swift" },
          },
        },
      ],
    };
    const fakeContracts = [
      {
        id: "LD-DEMO",
        props: [{ name: "tier", webReact: ["tier"], compose: ["tier"], harmonyArkui: ["tier"], iosSwiftui: ["tier"] }],
      },
    ];
    const drift = checkCrossPlatformPropParity(tmpDir, fakeRegistry, fakeContracts);
    assert.equal(drift.length, 1);
    assert.equal(drift[0].code, "CROSS_PLATFORM_PROP_DRIFT");
    assert.match(drift[0].message, /compose LindoDemo.*missing contracted prop "tier"/);
  } finally {
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
});
