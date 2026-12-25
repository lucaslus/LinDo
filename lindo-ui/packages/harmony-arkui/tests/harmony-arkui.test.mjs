import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import os from "node:os";
import { createRequire } from "node:module";
import { fileURLToPath, pathToFileURL } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const HAR_ROOT = path.resolve(__dirname, "..");
const LINDO_UI_ROOT = path.resolve(HAR_ROOT, "../..");
const require = createRequire(path.join(LINDO_UI_ROOT, "packages/web-react/package.json"));
const ts = require("typescript");

/**
 * Transpiles pure ArkTS domain/token modules (.ets) to ESM in a temp directory
 * so we execute real HarmonyOS ArkTS logic directly in Node behavioral tests.
 */
function loadEtsModules() {
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "lindo-arkui-test-"));
  const files = [
    "tokens/LindoTokens.ets",
    "tokens/LindoCommunityTokens.ets",
    "tokens/LindoThemePacks.ets",
    "tokens/LindoIcons.ets",
    "foundations/LindoExtensibility.ets",
  ];
  for (const rel of files) {
    const srcPath = path.join(HAR_ROOT, "src/main/ets", rel);
    const src = fs.readFileSync(srcPath, "utf8");
    const out = ts.transpileModule(src, {
      compilerOptions: {
        module: ts.ModuleKind.ES2022,
        target: ts.ScriptTarget.ES2022,
      },
    }).outputText;
    // Rewrite relative imports to include .mjs
    const patched = out.replace(/from\s+(['"])(\.\.?\/[^'"]+)\1/g, (_, q, p) => `from ${q}${p}.mjs${q}`);
    const outPath = path.join(tmpDir, rel.replace(/\.ets$/, ".mjs"));
    fs.mkdirSync(path.dirname(outPath), { recursive: true });
    fs.writeFileSync(outPath, patched, "utf8");
  }
  return tmpDir;
}

const TMP_OUT = loadEtsModules();
const Tokens = await import(pathToFileURL(path.join(TMP_OUT, "tokens/LindoTokens.mjs")).href);
const Community = await import(pathToFileURL(path.join(TMP_OUT, "tokens/LindoCommunityTokens.mjs")).href);
const ThemePacks = await import(pathToFileURL(path.join(TMP_OUT, "tokens/LindoThemePacks.mjs")).href);
const Icons = await import(pathToFileURL(path.join(TMP_OUT, "tokens/LindoIcons.mjs")).href);
const Ext = await import(pathToFileURL(path.join(TMP_OUT, "foundations/LindoExtensibility.mjs")).href);

test.after(() => {
  fs.rmSync(TMP_OUT, { recursive: true, force: true });
});

test("Index.ets exports all registered harmonyArkui component symbols plus Wave 1, Wave 2 & Wave 3 exports", () => {
  const registry = JSON.parse(fs.readFileSync(path.join(LINDO_UI_ROOT, "specs/component-registry.json"), "utf8"));
  const indexContent = fs.readFileSync(path.join(HAR_ROOT, "Index.ets"), "utf8");
  assert.ok(registry.components.length >= 99, `expected >= 99 registered components, got ${registry.components.length}`);
  for (const comp of registry.components) {
    const sym = comp.platforms.harmonyArkui.symbol;
    const re = new RegExp(`\\b${sym}\\b`);
    assert.ok(re.test(indexContent), `Index.ets missing exported symbol ${sym} (${comp.id})`);
  }
  const requiredExports = [
    // Wave 1 P0 & types
    "LindoProgressBar",
    "LindoProgressTone",
    "LindoFormatToolbar",
    "LindoFormatAction",
    "LindoFormatToolbarLayout",
    "LindoUploadStatusBar",
    "LindoUploadStatus",
    "LindoFullScreenPage",
    "LindoBottomNavBar",
    "LindoBottomNavItem",
    "LindoBottomNavCenterAction",
    "LindoUserIdentityLockup",
    "LindoUserLockupVariant",
    "LindoExternalLinkTier",
    "LindoCalloutTone",
    "LindoModalPadding",
    "LindoLoadFailureVariant",
    "LindoLightboxImage",
    "LindoToastPosition",
    "LindoDatePickerMode",
    "LindoSegmentLayout",
    "LindoSectionDensity",
    "LindoTabBadgeStyle",
    "LindoFloorBarSize",
    "LindoTopicWatchingLevel",
    // Wave 2 P1 (16 components + models/enums)
    "LindoFloorScrubberRail",
    "LindoFloorScrubberVariant",
    "LindoOpenTabsBar",
    "LindoOpenTabItem",
    "LindoPollCard",
    "LindoPollOption",
    "LindoEmojiPicker",
    "LindoEmojiItem",
    "LindoEmojiGroup",
    "LindoInlineQuoteCard",
    "LindoChatBubble",
    "LindoChatReplyPreview",
    "LindoChatMessageStatus",
    "LindoChatComposerBar",
    "LindoNewItemsPill",
    "LindoNewItemsDirection",
    "LindoNewItemsTone",
    "LindoTagMultiInput",
    "LindoTypographyPanel",
    "LindoReaderFontFamily",
    "LindoReaderWidth",
    "LindoReaderPaperTheme",
    "LindoTocPanel",
    "LindoTocHeading",
    "LindoRevisionDiffView",
    "LindoDiffSegmentKind",
    "LindoDiffSegment",
    "LindoSuggestionStrip",
    "LindoSuggestionKind",
    "LindoSuggestionPresentation",
    "LindoSuggestionItem",
    "LindoDataTable",
    "LindoTableAlign",
    "LindoTableColumn",
    "LindoTableRow",
    "LindoAccordion",
    "LindoAccordionItem",
    "LindoPostHeaderLine",
    // Wave 3 P2 (15 components + models/enums)
    "LindoTokens",
    "LindoInTopicFindBar",
    "LindoSideRail",
    "LindoSideRailLayout",
    "LindoSideRailItem",
    "LindoFloatingEdgeFab",
    "LindoFabEdge",
    "LindoPinnedTopicsBar",
    "LindoPinnedTopicItem",
    "LindoEarlierRepliesDivider",
    "LindoEarlierRepliesState",
    "LindoPullRefreshContainer",
    "LindoDateRangeBar",
    "LindoDateRangePreset",
    "LindoTopicMapStrip",
    "LindoTopicParticipant",
    "LindoTopicPopularLink",
    "LindoActionSheet",
    "LindoActionSheetItem",
    "LindoActionSheetItemKind",
    "LindoReactionPicker",
    "LindoReactionOption",
    "LindoFileAttachmentCard",
    "LindoAttachmentKind",
    "LindoAttachmentState",
    "LindoInlineConfirmBar",
    "LindoActivityRow",
    "LindoQuickEntryTile",
    "LindoShortcutGuide",
    "LindoShortcutEntry",
    "LindoShortcutGroup"
  ];
  for (const sym of requiredExports) {
    const re = new RegExp(`\\b${sym}\\b`);
    assert.ok(re.test(indexContent), `Index.ets missing export ${sym}`);
  }
});

test("LindoIcons provides all 157 canonical icons and LindoIconRegistry resolves custom overrides", () => {
  assert.equal(Icons.LINDO_ICON_NAMES.length, 157);
  for (const name of ["Home", "Search", "ShieldCheck", "BoostRocket", "FaCode", "FaLock", "FaRobot"]) {
    const spec = Icons.getLindoBuiltinIconSpec(name);
    assert.ok(spec, `Missing icon ${name}`);
    assert.ok(spec.paths.length > 0, `Icon ${name} has no vector paths`);
    assert.ok(spec.viewBoxW > 0 && spec.viewBoxH > 0);
  }
  Ext.LindoIconRegistry.register({
    name: "CustomLantern",
    viewBoxW: 24,
    viewBoxH: 24,
    paths: [{ d: "M12 2 L12 22", hasFill: false, fillOpacity: 1, evenOdd: false, hasStroke: true, strokeWidth: 2, tx: 0, ty: 0 }],
  });
  assert.equal(Ext.LindoIconRegistry.resolve("CustomLantern")?.name, "CustomLantern");
  assert.ok(Ext.LindoIconRegistry.listNames().includes("CustomLantern"));
  Ext.LindoIconRegistry.clearCustom();
  assert.equal(Ext.LindoIconRegistry.resolve("CustomLantern"), undefined);
});

test("Theme resolution obeys Verify-Never-Red (even under IDEAL_RED) and nonlinear Reading/Meta/Chrome font scale", () => {
  const darkGold = Tokens.resolveLindoPalette(true, "lindo_default", "OFFICIAL_GOLD", false);
  assert.equal(darkGold.verifyTint, "#FCD34D");
  assert.equal(darkGold.verifyBg, "#1B202B");
  assert.notEqual(darkGold.verifyTint, darkGold.semantic.danger);
  assert.notEqual(darkGold.verifyBg, darkGold.semantic.dangerBg);

  // P0-1 Redline #4: IDEAL_RED brand MUST NEVER turn verifyTint red!
  const idealRedDark = Tokens.resolveLindoPalette(true, "lindo_default", "IDEAL_RED", false);
  assert.equal(idealRedDark.accent, "#F87171");
  assert.equal(idealRedDark.verifyTint, "#FCD34D");
  assert.notEqual(idealRedDark.verifyTint, idealRedDark.semantic.danger);
  const idealRedLight = Tokens.resolveLindoPalette(false, "lindo_default", "IDEAL_RED", false);
  assert.equal(idealRedLight.accent, "#B91C1C");
  assert.equal(idealRedLight.verifyTint, "#92400E");
  assert.notEqual(idealRedLight.verifyTint, idealRedLight.semantic.danger);

  const lwLight = Tokens.resolveLindoPalette(false, "lindo_default", "GEEK_BLUE", true);
  assert.equal(lwLight.radius.xs, 0);
  assert.equal(lwLight.radius.sm, 0);
  assert.equal(lwLight.radius.md, 6);

  const maxScales = Tokens.computeLindoTieredFontScales(1.28);
  assert.equal(maxScales.reading, 1.28);
  assert.ok(Math.abs(maxScales.meta - 1.14) < 0.001);
  assert.ok(Math.abs(maxScales.chrome - 1.07) < 0.001);
});

test("Extensible ThemePack registry merges built-in and custom seasonal packs safely", () => {
  assert.ok(ThemePacks.LINDO_BUILTIN_THEME_PACKS.length >= 3);
  const baseDark = Tokens.resolveLindoPalette(true, "lindo_default", "OFFICIAL_GOLD", false);
  const winter = Ext.LindoThemePackRegistry.findById("winter_hearth");
  assert.ok(winter);
  const applied = ThemePacks.applyLindoThemePack(baseDark, winter);
  assert.equal(applied.surface.canvas, "#14181C");
  assert.equal(applied.accent, "#F3B67A");
  // Verify invariant preserved after applying seasonal pack (stays fixed non-red #FCD34D)
  assert.equal(applied.verifyTint, "#FCD34D");
  assert.equal(applied.verifyBg, "#1B202B");
  assert.equal(Ext.LindoThemePackRegistry.extensionValue(winter, "surfaceTag"), "SEASONAL");
  assert.equal(Ext.parseLindoPageLoaderStyle(Ext.LindoThemePackRegistry.extensionValue(winter, "loadingStyle")), "ember-snow");
  assert.equal(
    Ext.parseLindoPageLoaderStyle(Ext.LindoThemePackRegistry.extensionValue(Ext.LindoThemePackRegistry.findById("warm_paper"), "loadingStyle")),
    "ink-pulse"
  );
  assert.equal(
    Ext.parseLindoPageLoaderStyle(Ext.LindoThemePackRegistry.extensionValue(Ext.LindoThemePackRegistry.findById("oled_midnight"), "loadingStyle")),
    "hairline-orbit"
  );
  assert.equal(Ext.parseLindoPageLoaderStyle("lantern-glow"), "lantern-glow");
  assert.equal(Ext.parseLindoPageLoaderStyle("invalid"), undefined);

  // Runtime registration of future Spring Festival theme pack
  Ext.LindoThemePackRegistry.register({
    id: "spring_lantern",
    label: "新春暖灯",
    description: "Runtime custom seasonal pack",
    kind: "seasonal",
    darkSurface: { canvas: "#191314" },
    darkBrand: { accent: "#F59E0B" },
    extensions: [{ key: "surfaceTag", value: "SPRING" }],
  });
  const customPack = Ext.LindoThemePackRegistry.findById("spring_lantern");
  assert.ok(customPack);
  const appliedCustom = ThemePacks.applyLindoThemePack(baseDark, customPack);
  assert.equal(appliedCustom.surface.canvas, "#191314");
  assert.equal(appliedCustom.accent, "#F59E0B");
  Ext.LindoThemePackRegistry.clearCustom();
});

test("LINUX DO community visual rules: categories, tags, @neo square/glow, merchant gold, holographic titles", () => {
  assert.equal(Community.LINDO_CATEGORY_RULES.length, 22);
  assert.equal(Community.LINDO_TAG_RULES.length, 18);

  const dev = Ext.resolveLindoCategoryVisual("开发调优, Rust");
  assert.equal(dev.iconName, "FaCode");
  assert.equal(dev.restricted, false);
  assert.equal(dev.displayLabel, "开发调优 · Rust");

  const deepSea = Ext.resolveLindoCategoryVisual("深海幽域");
  assert.equal(deepSea.iconName, "FaWater");
  assert.equal(deepSea.restricted, true);

  const lv3 = Ext.resolveLindoCategoryVisual("日常讨论 Lv3");
  assert.equal(lv3.restricted, true);

  const aiTag = Ext.resolveLindoTagVisual("#ClaudeCode");
  assert.equal(aiTag?.iconName, "FaRobot");

  // Site identity rules
  assert.equal(Ext.isLindoSquareAvatarUser("@Neo"), true);
  assert.equal(Ext.isLindoSquareAvatarUser("lucas"), false);
  assert.equal(Ext.resolveLindoAvatarGlow("@neo"), "blue");
  assert.equal(Ext.resolveLindoAvatarGlow("alice", "g-merchant"), "gold");
  assert.equal(Ext.resolveLindoAvatarGlow("alice", "regular"), "none");
  assert.equal(Ext.isLindoHolographicTitle("种子用户"), true);
  assert.equal(Ext.isLindoHolographicTitle("普通成员"), false);

  // Runtime community rule extension
  Ext.LindoCommunityRegistry.registerTagRule({
    id: "harmony-custom",
    iconName: "Rocket",
    color: "#38BDF8",
    exact: ["鸿蒙原生"],
    contains: [],
    exactLower: [],
  });
  assert.equal(Ext.resolveLindoTagVisual("鸿蒙原生")?.iconName, "Rocket");
  Ext.LindoCommunityRegistry.clearCustomRules();
});

test("Boost validator enforces 16 visible chars / 5 emojis (Unicode + Discourse :shortcode:) & direct topic URL detection", () => {
  const ok = Ext.computeLindoBoostStats("🚀 前排支持 :rocket:");
  assert.equal(ok.canSubmit, true);
  assert.equal(ok.emojiCount, 2);
  assert.equal(ok.exceedsLength, false);

  const tooManyEmojis = Ext.computeLindoBoostStats("🚀🎉👍❤️🔥👏");
  assert.equal(tooManyEmojis.emojiCount, 6);
  assert.equal(tooManyEmojis.exceedsEmojiLimit, true);
  assert.equal(tooManyEmojis.canSubmit, false);

  const tooLong = Ext.computeLindoBoostStats("一二三四五六七八九十十一十二十三十四");
  assert.equal(tooLong.exceedsLength, true);
  assert.equal(tooLong.canSubmit, false);

  const link = Ext.detectLindoTopicLink("https://linux.do/t/topic/3374964/12?u=lucas");
  assert.deepEqual(link, {
    topicId: 3374964,
    postNumber: 12,
    url: "https://linux.do/t/topic/3374964/12?u=lucas",
  });
  assert.equal(Ext.detectLindoTopicLink("not a url"), undefined);
});

test("Harmony P1 regressions: 8 community SSOT constants, full ThemePack parity, @Watch redraw, async pasteboard & stable ForEach keys", () => {
  // 1. All 8 previously missing community constants exist and holographicTitles are lowercase-normalized
  assert.equal(Community.LINDO_DEFAULT_CATEGORY_ICON_NAME, "FaCode");
  assert.equal(Community.LINDO_DEFAULT_CATEGORY_COLOR, "#32C3C3");
  assert.equal(Community.LINDO_DEFAULT_TAG_ICON_NAME, "FaTag");
  assert.ok(Array.isArray(Community.LINDO_HOLOGRAPHIC_GRADIENT_DARK) && Community.LINDO_HOLOGRAPHIC_GRADIENT_DARK.length >= 2);
  assert.ok(Array.isArray(Community.LINDO_HOLOGRAPHIC_GRADIENT_LIGHT) && Community.LINDO_HOLOGRAPHIC_GRADIENT_LIGHT.length >= 2);
  assert.equal(Community.LINDO_BADGE_GOLD_COLOR, "#E7C300");
  assert.equal(Community.LINDO_BADGE_SILVER_COLOR, "#C0C0C0");
  assert.equal(Community.LINDO_BADGE_BRONZE_COLOR, "#CD7F32");
  for (const title of Community.LINDO_HOLOGRAPHIC_TITLES) {
    assert.equal(title, title.toLowerCase());
  }

  // 2. Full ThemePack fields (brandSwatch, brandLogoDo, darkSemantic, radius) apply cleanly
  const baseDark = Tokens.resolveLindoPalette(true, "lindo_default", "OFFICIAL_GOLD", false);
  const applied = ThemePacks.applyLindoThemePack(baseDark, {
    id: "full_parity",
    label: "全字段",
    description: "",
    kind: "custom",
    brandSwatch: "#11AA22",
    brandLogoDo: "#334455",
    darkBrand: { accent: "#66CCFF" },
    darkSemantic: { danger: "#FF5566" },
    radius: { xs: 4, md: 12 },
    extensions: [],
  });
  assert.equal(applied.swatch, "#11AA22");
  assert.equal(applied.logoDo, "#334455");
  assert.equal(applied.accent, "#66CCFF");
  assert.equal(applied.verifyTint, "#FCD34D");
  assert.equal(applied.semantic.danger, "#FF5566");
  assert.equal(applied.radius.xs, 4);
  assert.equal(applied.radius.md, 12);

  // 3. Static behavioral guarantees on ArkUI components
  const foundations = fs.readFileSync(path.join(HAR_ROOT, "src/main/ets/foundations/LindoFoundations.ets"), "utf8");
  const watchCount = (foundations.match(/@Consume\('lindoTheme'\)\s+@Watch\('redraw'\)\s+theme:/g) || []).length;
  assert.equal(watchCount, 2, "Both LindoIcon and LindoBrandMark must attach @Watch('redraw') to @Consume('lindoTheme')");
  assert.ok(
    !/@Prop\s+@Watch\('redraw'\)\s+sizeVp/.test(foundations),
    "sizeVp must not attach @Watch('redraw') — onAreaChange handles single-frame post-layout redraw"
  );

  const commPrim = fs.readFileSync(path.join(HAR_ROOT, "src/main/ets/primitives/LindoCommunityPrimitives.ets"), "utf8");
  assert.match(commPrim, /await\s+sysBoard\.setData\(/, "LindoCopyAction must await pasteboard.setData before reporting copied");
});

test("P0-2 & P2: ohosTest import path resolves to Index.ets, Stage config complete, and subscriber broadcast isolates errors", () => {
  // 1. P0-2: verify ohosTest files, import resolution, @ohos/hypium dependency, and build-profile target
  const ohosTestFile = path.join(HAR_ROOT, "src/ohosTest/ets/test/LindoUi.test.ets");
  const listTestFile = path.join(HAR_ROOT, "src/ohosTest/ets/test/List.test.ets");
  const moduleJsonFile = path.join(HAR_ROOT, "src/ohosTest/module.json5");
  assert.ok(fs.existsSync(ohosTestFile), "LindoUi.test.ets missing");
  assert.ok(fs.existsSync(listTestFile), "List.test.ets missing");
  assert.ok(fs.existsSync(moduleJsonFile), "src/ohosTest/module.json5 missing");

  const ohosTestSrc = fs.readFileSync(ohosTestFile, "utf8");
  const importMatch = ohosTestSrc.match(/from\s+['"]([^'"]*Index)['"]/);
  assert.ok(importMatch, "LindoUi.test.ets must import Index");
  const resolvedIndex = path.resolve(path.dirname(ohosTestFile), `${importMatch[1]}.ets`);
  assert.equal(resolvedIndex, path.join(HAR_ROOT, "Index.ets"), "ohosTest Index import must resolve to HAR root Index.ets");
  assert.ok(fs.existsSync(resolvedIndex), `Resolved Index path does not exist: ${resolvedIndex}`);

  // Transpile ohosTest cleanly with TypeScript to confirm zero syntax issues
  const transpiled = ts.transpileModule(ohosTestSrc, {
    compilerOptions: { module: ts.ModuleKind.ES2022, target: ts.ScriptTarget.ES2022 },
    reportDiagnostics: true,
  });
  assert.equal((transpiled.diagnostics ?? []).length, 0, "LindoUi.test.ets must transpile with zero diagnostics");

  const ohPkg = JSON.parse(fs.readFileSync(path.join(HAR_ROOT, "oh-package.json5"), "utf8"));
  assert.ok(ohPkg.devDependencies?.["@ohos/hypium"], "oh-package.json5 must declare @ohos/hypium devDependency");
  const buildProfile = JSON.parse(fs.readFileSync(path.join(HAR_ROOT, "build-profile.json5"), "utf8"));
  assert.ok(
    buildProfile.targets.some((t) => t.name === "ohosTest"),
    "build-profile.json5 must declare ohosTest target"
  );

  // 2. P2: LindoIconRegistry.notifyChanged isolates throwing subscriber so subsequent subscribers still fire
  let secondFired = false;
  const badListener = () => {
    throw new Error("boom");
  };
  const goodListener = () => {
    secondFired = true;
  };
  Ext.LindoIconRegistry.subscribe(badListener);
  Ext.LindoIconRegistry.subscribe(goodListener);
  try {
    Ext.LindoIconRegistry.register({
      name: "IsolationProbeIcon",
      viewBoxW: 24,
      viewBoxH: 24,
      paths: [{ d: "M4 12 L20 12", hasFill: false, fillOpacity: 1, evenOdd: false, hasStroke: true, strokeWidth: 2, tx: 0, ty: 0 }],
    });
    assert.equal(secondFired, true, "Exception in one icon subscriber must not block other subscribers");
  } finally {
    Ext.LindoIconRegistry.unsubscribe(badListener);
    Ext.LindoIconRegistry.unsubscribe(goodListener);
    Ext.LindoIconRegistry.clearCustom();
  }
});

test("Harmony Batch B regressions: LindoSharedMotionTicker shares single interval & LindoIconRegistry notifies subscribers", () => {
  Ext.LindoSharedMotionTicker.reset();
  assert.equal(Ext.LindoSharedMotionTicker.hasActivePulseTimer(), false);
  assert.equal(Ext.LindoSharedMotionTicker.hasActiveSpinTimer(), false);

  const p1 = () => {};
  const p2 = () => {};
  const s1 = () => {};
  Ext.LindoSharedMotionTicker.subscribePulse(p1);
  Ext.LindoSharedMotionTicker.subscribePulse(p2);
  assert.equal(Ext.LindoSharedMotionTicker.pulseSubscriberCount(), 2);
  assert.equal(Ext.LindoSharedMotionTicker.hasActivePulseTimer(), true);

  Ext.LindoSharedMotionTicker.unsubscribePulse(p1);
  assert.equal(Ext.LindoSharedMotionTicker.pulseSubscriberCount(), 1);
  assert.equal(Ext.LindoSharedMotionTicker.hasActivePulseTimer(), true);

  Ext.LindoSharedMotionTicker.unsubscribePulse(p2);
  assert.equal(Ext.LindoSharedMotionTicker.pulseSubscriberCount(), 0);
  assert.equal(Ext.LindoSharedMotionTicker.hasActivePulseTimer(), false);

  Ext.LindoSharedMotionTicker.subscribeSpin(s1);
  assert.equal(Ext.LindoSharedMotionTicker.spinSubscriberCount(), 1);
  assert.equal(Ext.LindoSharedMotionTicker.hasActiveSpinTimer(), true);
  Ext.LindoSharedMotionTicker.unsubscribeSpin(s1);
  assert.equal(Ext.LindoSharedMotionTicker.hasActiveSpinTimer(), false);

  // LindoIconRegistry notifies subscribed icons on custom registration / unregistration
  let notifyCount = 0;
  const onIconChange = () => { notifyCount += 1; };
  Ext.LindoIconRegistry.subscribe(onIconChange);
  try {
    Ext.LindoIconRegistry.register({
      name: "LiveTestIcon",
      viewBoxW: 24,
      viewBoxH: 24,
      paths: [{ d: "M4 12 L20 12", hasFill: false, fillOpacity: 1, evenOdd: false, hasStroke: true, strokeWidth: 2, tx: 0, ty: 0 }],
    });
    assert.equal(notifyCount, 1);
    Ext.LindoIconRegistry.unregister("LiveTestIcon");
    assert.equal(notifyCount, 2);
  } finally {
    Ext.LindoIconRegistry.unsubscribe(onIconChange);
    Ext.LindoIconRegistry.clearCustom();
    Ext.LindoSharedMotionTicker.reset();
  }
});

test("Loading motion tokens, component defaults, shared brand-pulse ticker & LindoPageLoader exports work cleanly", () => {
  assert.equal(Tokens.LindoMetrics.MOTION_SPINNER_MS, 720);
  assert.equal(Tokens.LindoMetrics.MOTION_REFRESH_SPIN_MS, 760);
  assert.equal(Tokens.LindoMetrics.MOTION_SKELETON_PULSE_MS, 900);
  assert.equal(Tokens.LindoMetrics.MOTION_BRAND_PULSE_MS, 1400);

  assert.equal(Ext.DEFAULT_LINDO_COMPONENT_DEFAULTS.loadingAnimated, true);
  assert.equal(Ext.DEFAULT_LINDO_COMPONENT_DEFAULTS.pageLoaderVariant, "brand");
  assert.equal(Ext.DEFAULT_LINDO_COMPONENT_DEFAULTS.brandVariant, "auto");

  const merged = Ext.mergeLindoComponentDefaults(Ext.DEFAULT_LINDO_COMPONENT_DEFAULTS, {
    loadingAnimated: false,
    pageLoaderVariant: "spinner",
    brandVariant: "obsidian_gold",
  });
  assert.equal(merged.loadingAnimated, false);
  assert.equal(merged.pageLoaderVariant, "spinner");
  assert.equal(merged.brandVariant, "obsidian_gold");

  Ext.LindoSharedMotionTicker.reset();
  const bp1 = () => {};
  const bp2 = () => {};
  Ext.LindoSharedMotionTicker.subscribeBrandPulse(bp1);
  Ext.LindoSharedMotionTicker.subscribeBrandPulse(bp2);
  assert.equal(Ext.LindoSharedMotionTicker.brandPulseSubscriberCount(), 2);
  assert.equal(Ext.LindoSharedMotionTicker.hasActiveBrandPulseTimer(), true);
  Ext.LindoSharedMotionTicker.unsubscribeBrandPulse(bp1);
  assert.equal(Ext.LindoSharedMotionTicker.brandPulseSubscriberCount(), 1);
  Ext.LindoSharedMotionTicker.unsubscribeBrandPulse(bp2);
  assert.equal(Ext.LindoSharedMotionTicker.brandPulseSubscriberCount(), 0);
  assert.equal(Ext.LindoSharedMotionTicker.hasActiveBrandPulseTimer(), false);
  Ext.LindoSharedMotionTicker.reset();
});

test("Wave 1 behavioral contracts: LD-211 refresh spin, 3-tier ExternalLink, ProgressBar, UserLockup, Badge/Date/Split/Lightbox/BottomNav helpers", () => {
  // Blocker #5 (LD-211): functional refresh keeps spinning under reduceMotion unless explicitly opted out
  assert.equal(Ext.resolveLindoRefreshShouldAnimate(true, true, true, true), true);
  assert.equal(Ext.resolveLindoRefreshShouldAnimate(true, true, false, true), false);
  assert.equal(Ext.resolveLindoRefreshShouldAnimate(true, true, false, false), true);
  assert.equal(Ext.resolveLindoRefreshShouldAnimate(false, true, true, false), false);
  assert.equal(Ext.resolveLindoRefreshShouldAnimate(true, false, true, false), false);

  // Blocker #7: 3-tier external link resolution with backwards-compatible risky fallback
  assert.equal(Ext.resolveLindoExternalLinkTier("safe", false), "safe");
  assert.equal(Ext.resolveLindoExternalLinkTier("safe", true), "safe");
  assert.equal(Ext.resolveLindoExternalLinkTier("external", false), "external");
  assert.equal(Ext.resolveLindoExternalLinkTier("external", true), "risky");
  assert.equal(Ext.resolveLindoExternalLinkTier("risky", false), "risky");

  // P0-1: ProgressBar determinate clamping & indeterminate sentinel
  assert.equal(Ext.clampLindoProgress(-1), -1);
  assert.equal(Ext.clampLindoProgress(Number.NaN), -1);
  assert.equal(Ext.clampLindoProgress(0), 0);
  assert.equal(Ext.clampLindoProgress(0.456), 0.456);
  assert.equal(Ext.clampLindoProgress(1.8), 1);
  assert.equal(Ext.formatLindoProgressPercent(-1), "");
  assert.equal(Ext.formatLindoProgressPercent(0.666), "67%");

  // P0-5: BottomNavBar max-5 destination cap
  assert.equal(Ext.sliceLindoBottomNavItems([1, 2, 3, 4, 5, 6, 7]).length, 5);
  assert.deepEqual(Ext.sliceLindoBottomNavItems(["a", "b"]), ["a", "b"]);

  // P0-6 (LD-222): UserIdentityLockup handle normalization (never produces @@)
  assert.equal(Ext.normalizeLindoUserHandle("Cornfield6789"), "@Cornfield6789");
  assert.equal(Ext.normalizeLindoUserHandle("@@lucas"), "@lucas");
  assert.equal(Ext.normalizeLindoUserHandle("   "), "");

  // §3.2 helpers: Badge 99+ cap, Date ±1 day stepper, SplitPane width clamp, Lightbox gallery index clamp
  assert.equal(Ext.formatLindoBadgeCount(0), "0");
  assert.equal(Ext.formatLindoBadgeCount(99), "99");
  assert.equal(Ext.formatLindoBadgeCount(100), "99+");
  assert.equal(Ext.formatLindoBadgeCount(15, 9), "9+");
  assert.equal(Ext.shiftLindoIsoDate("2026-12-25", 1), "2026-12-26");
  assert.equal(Ext.shiftLindoIsoDate("2026-03-01", -1), "2026-02-28");
  assert.equal(Ext.clampLindoSplitWidth(100, 260, 520), 260);
  assert.equal(Ext.clampLindoSplitWidth(600, 260, 520), 520);
  assert.equal(Ext.clampLindoSplitWidth(380.4, 260, 520), 380);
  assert.equal(Ext.clampLindoLightboxIndex(-3, 4), 0);
  assert.equal(Ext.clampLindoLightboxIndex(9, 4), 3);
  assert.equal(Ext.clampLindoLightboxIndex(2, 0), 0);
});

test("Wave 1 Harmony ArkUI anti-regression guardrails across all hand-written .ets files", () => {
  const etsRoot = path.join(HAR_ROOT, "src/main/ets");
  const etsFiles = [];
  const walk = (dir) => {
    for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
      const full = path.join(dir, entry.name);
      if (entry.isDirectory()) {
        if (entry.name !== "tokens") walk(full);
      } else if (entry.name.endsWith(".ets")) {
        etsFiles.push(full);
      }
    }
  };
  walk(etsRoot);
  assert.ok(etsFiles.length >= 25, `expected >= 25 hand-written .ets files, found ${etsFiles.length}`);

  for (const filePath of etsFiles) {
    const rel = path.relative(HAR_ROOT, filePath);
    const base = path.basename(filePath);
    const src = fs.readFileSync(filePath, "utf8");

    assert.ok(!/@Prop\s+(?:@\w+\([^)]*\)\s+)?\w+\s*\?\s*:/.test(src), `Forbidden optional @Prop syntax in ${rel}`);
    assert.ok(!/\.responseRegion\(\{[^}]*\bx\s*:\s*-/.test(src), `Forbidden negative-x responseRegion in ${rel}`);

    if (base !== "LindoExtensibility.ets") {
      assert.ok(!/\bsetInterval\s*\(/.test(src), `Per-instance setInterval forbidden outside LindoSharedMotionTicker (${rel})`);
    }
    if (base !== "LindoNavigation.ets") {
      assert.ok(!/\bBlurStyle\.(?!NONE\b)[A-Z0-9_]+/.test(src), `Non-NONE BlurStyle forbidden outside LindoNavigation.ets (${rel})`);
      assert.ok(!/\.backdropBlur\s*\(/.test(src), `.backdropBlur forbidden outside LindoNavigation.ets (${rel})`);
      assert.ok(!/\.backgroundBlurStyle\s*\(/.test(src), `.backgroundBlurStyle forbidden outside LindoNavigation.ets (${rel})`);
    }
    // Every .bindSheet(...) call must explicitly pass blurStyle: BlurStyle.NONE
    const bindSheetMatches = [...src.matchAll(/\.bindSheet\s*\([\s\S]{0,420}?\}\)/g)];
    for (const m of bindSheetMatches) {
      assert.ok(/blurStyle\s*:\s*BlurStyle\.NONE/.test(m[0]), `bindSheet missing explicit blurStyle: BlurStyle.NONE in ${rel}`);
    }
  }
});

test("Wave 2 behavioral contracts: FloorScrubber, PollCard, TagMultiInput, Accordion, RevisionDiff & Toc helpers", () => {
  // FloorScrubber clamping & ratio mapping
  assert.equal(Ext.clampLindoFloor(0, 50), 1);
  assert.equal(Ext.clampLindoFloor(80, 50), 50);
  assert.equal(Ext.computeLindoScrubFloor(0, 200, 100), 1);
  assert.equal(Ext.computeLindoScrubFloor(200, 200, 100), 100);
  assert.equal(Ext.computeLindoScrubFloor(100, 200, 101), 51);
  assert.equal(Ext.computeLindoScrubFloor(-20, 200, 10), 1);

  // PollCard percentage & min..max submission validation
  assert.equal(Ext.computeLindoPollPercent(1, 4), 25);
  assert.equal(Ext.computeLindoPollPercent(0, 0), 0);
  assert.equal(Ext.computeLindoPollPercent(1, 4, 88.4), 88);
  assert.equal(Ext.canSubmitLindoPoll(0, 1, 2, false, false), false);
  assert.equal(Ext.canSubmitLindoPoll(2, 1, 2, false, false), true);
  assert.equal(Ext.canSubmitLindoPoll(3, 1, 2, false, false), false);
  assert.equal(Ext.canSubmitLindoPoll(1, 1, 2, true, false), false);
  assert.equal(Ext.canSubmitLindoPoll(1, 1, 2, false, true), false);

  // TagMultiInput normalization, dedupe, maxTags, Backspace removal & suggestion filtering
  assert.equal(Ext.normalizeLindoTagCandidate("##Rust "), "Rust");
  assert.deepEqual(Ext.addLindoTag(["rust"], "#RUST", 5), ["rust"]);
  assert.deepEqual(Ext.addLindoTag(["a", "b"], "c", 2), ["a", "b"]);
  assert.deepEqual(Ext.addLindoTag(["a"], "#b", 3), ["a", "b"]);
  assert.deepEqual(Ext.removeLastLindoTag(["a", "b"]), ["a"]);
  assert.deepEqual(Ext.removeLastLindoTag([]), []);
  assert.deepEqual(
    Ext.filterLindoTagSuggestions(["Rust", "ArkTS", "AI", "rust"], ["rust"], "a"),
    ["ArkTS", "AI"]
  );

  // Accordion key toggle (multiple vs single)
  assert.deepEqual(Ext.toggleLindoAccordionKeys(["a"], "b", true), ["a", "b"]);
  assert.deepEqual(Ext.toggleLindoAccordionKeys(["a"], "b", false), ["b"]);
  assert.deepEqual(Ext.toggleLindoAccordionKeys(["a", "b"], "a", true), ["b"]);

  // Revision version & TOC level clamping
  assert.equal(Ext.clampLindoRevisionVersion(0, 5), 1);
  assert.equal(Ext.clampLindoRevisionVersion(8, 5), 5);
  assert.equal(Ext.clampLindoTocLevel(0), 1);
  assert.equal(Ext.clampLindoTocLevel(6), 4);
  assert.equal(Ext.clampLindoTocLevel(3), 3);
});

test("Wave 3 behavioral contracts: FloatingEdgeFab, PullRefresh, DateRangeBar (429-safe), FindBar & ShortcutGuide helpers", () => {
  // FloatingEdgeFab clamping & magnetic snap
  assert.equal(Ext.clampLindoFabYRatio(0.02, 0.15, 0.85), 0.15);
  assert.equal(Ext.clampLindoFabYRatio(0.98, 0.15, 0.85), 0.85);
  assert.equal(Ext.clampLindoFabYRatio(Number.NaN, 0.15, 0.85), 0.78);
  assert.equal(Ext.resolveLindoFabEdgeSnap(90, 400, "right"), "left");
  assert.equal(Ext.resolveLindoFabEdgeSnap(250, 400, "left"), "right");
  assert.equal(Ext.resolveLindoFabEdgeSnap(Number.NaN, 400, "left"), "left");

  // PullRefresh dead-zone, rubber-band damping & threshold arming
  assert.equal(Ext.computeLindoPullRefreshOffset(10, 16, 64), 0);
  assert.equal(Ext.computeLindoPullRefreshOffset(16, 16, 64), 0);
  assert.equal(Ext.computeLindoPullRefreshOffset(80, 16, 64), 64);
  assert.equal(Ext.isLindoPullRefreshArmed(63, 64), false);
  assert.equal(Ext.isLindoPullRefreshArmed(64, 64), true);

  // DateRangeBar strict ISO validation & inverted-range guard
  assert.equal(Ext.isLindoIsoDateValid("2026-12-25"), true);
  assert.equal(Ext.isLindoIsoDateValid("2026-02-30"), false);
  assert.equal(Ext.isLindoIsoDateValid("2024-02-29"), true);
  assert.equal(Ext.isLindoDateRangeInverted("2026-12-26", "2026-12-25"), true);
  assert.equal(Ext.isLindoDateRangeInverted("2026-12-25", "2026-12-25"), false);
  assert.equal(Ext.canApplyLindoDateRange("2026-12-01", "2026-12-25", "", true), true);
  assert.equal(Ext.canApplyLindoDateRange("2026-12-26", "2026-12-25", "", true), false);
  assert.equal(Ext.canApplyLindoDateRange("2026-12-01", "2026-12-25", "429 transient error", true), true);
  assert.equal(Ext.canApplyLindoDateRange("2026-12-01", "2026-12-25", "", false), false);

  // FindBar match counter & ShortcutGuide column clamping
  assert.equal(Ext.formatLindoFindMatchCounter("", 0, 0), "");
  assert.equal(Ext.formatLindoFindMatchCounter("rust", 0, 0), "无匹配");
  assert.equal(Ext.formatLindoFindMatchCounter("rust", 2, 7), "2/7");
  assert.equal(Ext.formatLindoFindMatchCounter("rust", 99, 7), "7/7");
  assert.equal(Ext.clampLindoShortcutColumns(0), 1);
  assert.equal(Ext.clampLindoShortcutColumns(5), 3);
  assert.equal(Ext.clampLindoShortcutColumns(2), 2);

  // Visual fidelity & RC polish tokens / manifest checks
  assert.equal(Tokens.LindoTokens.ON_DARK_INK, "#F8FAFC");
  assert.equal(Tokens.LindoTokens.ON_LIGHT_INK, "#111827");
  const lwDark = Tokens.resolveLindoPalette(true, "lindo_default", "OFFICIAL_GOLD", true);
  assert.equal(lwDark.surface.inkTertiary, "#7E8593");
  const ohPkg = JSON.parse(fs.readFileSync(path.join(HAR_ROOT, "oh-package.json5"), "utf8"));
  assert.equal(ohPkg.version, "0.4.0");
  const commReading = fs.readFileSync(path.join(HAR_ROOT, "src/main/ets/patterns/LindoCommunityReading.ets"), "utf8");
  assert.ok(!/\.key\s*\(/.test(commReading), "LindoCommunityReading must not use test-only .key() on Image");
});
