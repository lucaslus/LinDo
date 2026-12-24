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

test("Index.ets exports all 61 registered harmonyArkui component symbols", () => {
  const registry = JSON.parse(fs.readFileSync(path.join(LINDO_UI_ROOT, "specs/component-registry.json"), "utf8"));
  const indexContent = fs.readFileSync(path.join(HAR_ROOT, "Index.ets"), "utf8");
  assert.equal(registry.components.length, 61);
  for (const comp of registry.components) {
    const sym = comp.platforms.harmonyArkui.symbol;
    const re = new RegExp(`\\b${sym}\\b`);
    assert.ok(re.test(indexContent), `Index.ets missing exported symbol ${sym} (${comp.id})`);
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
