import XCTest
import SwiftUI
@testable import LindoUI

final class LindoUITests: XCTestCase {
    override func tearDown() {
        LindoThemePackRegistry.clearCustom()
        LindoIconRegistry.clearCustom()
        LindoCommunityRegistry.clearCustomRules()
        super.tearDown()
    }

    func testAll157CanonicalIconsParseIntoValidNonEmptyCGPaths() {
        XCTAssertEqual(LindoIcons.allNames.count, 157)
        for name in LindoIcons.allNames {
            guard let spec = LindoIconRegistry.resolve(name: name) else {
                XCTFail("Missing canonical icon \(name)")
                continue
            }
            XCTAssertGreaterThan(spec.viewBoxW, 0, "Invalid viewBoxW for \(name)")
            XCTAssertGreaterThan(spec.viewBoxH, 0, "Invalid viewBoxH for \(name)")
            XCTAssertFalse(spec.paths.isEmpty, "Icon \(name) has empty paths")
            for p in spec.paths {
                let cgPath = LindoSVGPathParser.cgPath(from: p.d)
                XCTAssertFalse(cgPath.isEmpty, "Parsed CGPath is empty for icon \(name)")
                let bounds = cgPath.boundingBoxOfPath
                XCTAssertFalse(bounds.isNull, "Bounding box is null for icon \(name)")
                XCTAssertTrue(bounds.width.isFinite && bounds.height.isFinite, "Non-finite bounds for \(name)")
            }
        }
    }

    func testThemeResolutionVerifyNeverRedAndNonlinearFontScale() {
        let darkGold = LindoTokens.resolvePalette(isDark: true, preset: .lindoDefault, brandTheme: .officialGold, isLightweight: false)
        XCTAssertEqual(darkGold.verifyTint, Color(lindoHex: 0xFCD34D))
        XCTAssertEqual(darkGold.verifyBg, Color(lindoHex: 0x1B202B))
        XCTAssertNotEqual(darkGold.verifyTint, darkGold.semantic.danger)
        XCTAssertNotEqual(darkGold.verifyBg, darkGold.semantic.dangerBg)

        // P0-1 Redline: ALL 7 brand themes (including IDEAL_RED) MUST NEVER turn verifyTint/verifyBg red in light or dark mode
        for brand in LindoBrandTheme.allCases {
            for isDark in [false, true] {
                for preset in LindoColorPreset.allCases {
                    let pal = LindoTokens.resolvePalette(isDark: isDark, preset: preset, brandTheme: brand, isLightweight: false)
                    let expectedVerify = isDark ? Color(lindoHex: 0xFCD34D) : Color(lindoHex: 0x92400E)
                    let expectedVerifyBg = isDark ? Color(lindoHex: 0x1B202B) : Color(lindoHex: 0xE5E7EB)
                    XCTAssertEqual(pal.verifyTint, expectedVerify, "Unexpected verifyTint for \(brand.rawValue) isDark=\(isDark)")
                    XCTAssertEqual(pal.verifyBg, expectedVerifyBg, "Unexpected verifyBg for \(brand.rawValue) isDark=\(isDark)")
                    XCTAssertNotEqual(pal.verifyTint, pal.semantic.danger, "verifyTint must never match danger for \(brand.rawValue)")
                    if brand == .idealRed {
                        XCTAssertNotEqual(pal.verifyTint, pal.accent, "IDEAL_RED verifyTint must be decoupled from red accent")
                    }
                }
            }
        }
        XCTAssertNotEqual(LindoTokens.onDarkInk, LindoTokens.onLightInk)
        XCTAssertFalse(LindoThemeState().isAttachedToThemeRoot)
        XCTAssertTrue(LindoThemeState(isAttachedToThemeRoot: true).isAttachedToThemeRoot)
        let nanSafeState = LindoThemeState(fontScale: .nan, dynamicTypeMultiplier: .nan)
        XCTAssertEqual(nanSafeState.fontScale, 1.0)
        XCTAssertEqual(nanSafeState.effectiveReadingScale, 1.0)

        let lw = LindoTokens.resolvePalette(isDark: false, preset: .lindoDefault, brandTheme: .geekBlue, isLightweight: true)
        XCTAssertEqual(lw.radius.xs, 0)
        XCTAssertEqual(lw.radius.sm, 0)
        XCTAssertEqual(lw.radius.md, 6)

        let maxScales = computeLindoTieredFontScales(1.28)
        XCTAssertEqual(maxScales.reading, 1.28, accuracy: 0.001)
        XCTAssertEqual(maxScales.meta, 1.14, accuracy: 0.001)
        XCTAssertEqual(maxScales.chrome, 1.07, accuracy: 0.001)
    }

    func testExtensibleThemePacksAndRuntimeRegistration() {
        XCTAssertGreaterThanOrEqual(LindoThemePacks.builtIn.count, 3)

        let state = LindoThemeState(isDark: true, themePackId: "winter_hearth")
        XCTAssertEqual(state.themePack?.id, "winter_hearth")
        XCTAssertEqual(state.extensions["surfaceTag"], "SEASONAL")
        XCTAssertEqual(state.palette.verifyTint, Color(lindoHex: 0xFCD34D))
        XCTAssertEqual(state.palette.verifyBg, Color(lindoHex: 0x1B202B))

        let springPack = LindoThemePack(
            id: "spring_lantern",
            label: "新春暖灯",
            description: "Runtime custom seasonal pack",
            kind: "seasonal",
            darkSurface: LindoSurfaceOverrides(canvas: Color(lindoHex: 0x191314)),
            darkBrand: LindoBrandAccentOverrides(accent: Color(lindoHex: 0xF59E0B)),
            extensions: ["surfaceTag": "SPRING"]
        )
        LindoThemePackRegistry.register(springPack)
        let customState = LindoThemeState(isDark: true, themePackId: "spring_lantern")
        XCTAssertEqual(customState.extensions["surfaceTag"], "SPRING")
        XCTAssertEqual(customState.palette.accent, Color(lindoHex: 0xF59E0B))
    }

    func testCustomIconAndCommunityRegistries() {
        let customIcon = LindoIconVectorSpec(
            name: "CustomLantern",
            viewBoxW: 24,
            viewBoxH: 24,
            paths: [LindoIconPathSpec(d: "M12 2 L12 22", hasStroke: true)]
        )
        LindoIconRegistry.register(customIcon)
        XCTAssertEqual(LindoIconRegistry.resolve(name: "CustomLantern")?.name, "CustomLantern")
        XCTAssertTrue(LindoIconRegistry.listNames().contains("CustomLantern"))

        let dev = LindoCommunityRegistry.resolveCategoryVisual("开发调优, Swift")
        XCTAssertEqual(dev.iconName, "FaCode")
        XCTAssertFalse(dev.restricted)
        XCTAssertEqual(dev.displayLabel, "开发调优 · Swift")

        let deepSea = LindoCommunityRegistry.resolveCategoryVisual("深海幽域")
        XCTAssertEqual(deepSea.iconName, "FaWater")
        XCTAssertTrue(deepSea.restricted)

        let lv2 = LindoCommunityRegistry.resolveCategoryVisual("内部板块 Lv2")
        XCTAssertTrue(lv2.restricted)

        let aiTag = LindoCommunityRegistry.resolveTagVisual("#ClaudeCode")
        XCTAssertEqual(aiTag?.iconName, "FaRobot")

        XCTAssertTrue(isLindoSquareAvatarUser("@Neo"))
        XCTAssertFalse(isLindoSquareAvatarUser("lucas"))
        XCTAssertEqual(resolveLindoAvatarGlow(username: "@neo"), .blue)
        XCTAssertEqual(resolveLindoAvatarGlow(username: "alice", primaryGroupName: "g-merchant"), .gold)
        XCTAssertEqual(resolveLindoAvatarGlow(username: "alice", primaryGroupName: "member"), .none)
        XCTAssertTrue(isLindoHolographicTitle("种子用户"))
        XCTAssertFalse(isLindoHolographicTitle("普通用户"))

        LindoCommunityRegistry.registerTags([
            LindoTagVisualRule(id: "ios-native", iconName: "AppleLogo", color: Color(lindoHex: 0x60A5FA), exact: ["iOS原生"], contains: [], exactLower: ["swiftui"])
        ])
        XCTAssertEqual(LindoCommunityRegistry.resolveTagVisual("iOS原生")?.iconName, "AppleLogo")
        XCTAssertEqual(LindoCommunityRegistry.resolveTagVisual("SwiftUI")?.iconName, "AppleLogo")
    }

    func testBoostValidationAndDirectTopicUrlDetection() {
        let valid = computeLindoBoostStats("🚀 前排支持 :rocket:")
        XCTAssertTrue(valid.canSubmit)
        XCTAssertEqual(valid.emojiCount, 2)
        XCTAssertFalse(valid.exceedsLength)

        let tooManyEmojis = computeLindoBoostStats("🚀🎉👍❤️🔥👏")
        XCTAssertEqual(tooManyEmojis.emojiCount, 6)
        XCTAssertTrue(tooManyEmojis.exceedsEmojiLimit)
        XCTAssertFalse(tooManyEmojis.canSubmit)

        let tooLong = computeLindoBoostStats("一二三四五六七八九十十一十二十三十四")
        XCTAssertTrue(tooLong.exceedsLength)
        XCTAssertFalse(tooLong.canSubmit)

        let link = detectLindoTopicLink("https://linux.do/t/topic/3374964/12?u=lucas")
        XCTAssertEqual(link?.topicId, 3374964)
        XCTAssertEqual(link?.postNumber, 12)
        XCTAssertNil(detectLindoTopicLink("normal search query"))
    }

    @MainActor
    func testAll61CanonicalSwiftUISymbolsInstantiateCleanly() {
        let _ = LindoThemeRoot {
            VStack {
                LindoIcon("Home")
                LindoBrandMark(showWordmark: true)
                LindoDivider()
                LindoButton("确认", variant: .primary) {}
                LindoIconButton(iconName: "Search", label: "搜索") {}
                LindoBadge(kind: .trustLevel, level: 3)
                LindoChip("SwiftUI", selected: true)
                LindoAvatar(name: "neo", username: "neo")
                LindoSpinner()
                LindoSkeleton()
                LindoKbd("⌘K")
                LindoCategoryBadge("开发调优")
                LindoTagChip("ClaudeCode")
                LindoUserTitleTag("种子用户")
                LindoGrantedBadge("热心助人", tier: .gold, count: 2)
                LindoRefreshButton(refreshing: false) {}
                LindoCopyAction(text: "https://linux.do")
            }
        }
        let _ = LindoInput(value: .constant("hello"), label: "标题")
        let _ = LindoSearchInput(value: .constant(""))
        let _ = LindoTextArea(value: .constant(""))
        let _ = LindoSwitch(isOn: .constant(true), label: "深色模式")
        let _ = LindoCheckbox(checked: .constant(true), label: "信任域名")
        let _ = LindoSegmentedControl(options: [LindoSegmentOption(value: "a", label: "综合")], selected: .constant("a"))
        let _ = LindoRadioGroup(options: [LindoRadioOption(value: "a", label: "仅主帖")], selected: .constant("a"))
        let _ = LindoDiscreteSlider(steps: [LindoDiscreteStep(value: 1.0, label: "标准")], value: 1.0) { _ in }
        let _ = LindoSelect(options: [LindoSelectOption(value: "a", label: "默认")], selected: .constant("a"))
        let _ = LindoDatePicker(valueIso: .constant("2026-12-24"))
        let _ = LindoThemeSwatchPicker(selected: .constant(.officialGold))
        let _ = LindoListRow(title: "列表行")
        let _ = LindoSectionHeader("外观设置")
        let _ = LindoExpandableSettingRow("字号") { EmptyView() }
        let _ = LindoSwitchSettingRow("极简轻量模式", isOn: .constant(false))
        let _ = LindoTabs(items: [LindoTabItem(value: "latest", label: "最新")], selected: .constant("latest"))
        let _ = LindoSplitPane(list: { EmptyView() }, detail: { EmptyView() })
        let _ = LindoFloatingGlassBar { EmptyView() }
        let _ = LindoPageTopBar(title: "设置")
        let _ = LindoSettingActionRow("账号安全")
        let _ = LindoMetricStrip(items: [LindoMetricItem(id: "1", label: "阅读", value: "120")])
        let _ = LindoReorderableList(items: [LindoReorderableItem(id: "1", label: "最新")]) { _ in }
        let _ = LindoAppIconTile(label: "朝阳琥珀", selected: true)
        let _ = LindoModalShell(open: false, onDismiss: {}) { EmptyView() }
        let _ = LindoBottomSheet(isPresented: .constant(false)) { EmptyView() }
        let _ = LindoPopoverMenu(isPresented: .constant(false), items: []) { EmptyView() }
        let _ = LindoTooltip("快捷搜索", shortcut: "⌘K")
        let _ = LindoConfirmDialog(open: false, onDismiss: {}, onConfirm: {}, title: "删除")
        let _ = LindoStatusBanner(kind: .verify, title: "正在进行安全确认")
        let _ = LindoToastHost(toasts: [LindoToastItem(id: "1", message: "已复制", tone: .success)])
        let _ = LindoOverlayStack<EmptyView>(slots: [])
        let _ = LindoEmptyState("暂无内容")
        let _ = LindoLoadStateFooter(state: .end)
        let _ = LindoLoadFailure()
        let _ = LindoExternalLinkDialog(open: false, url: "https://example.com", onConfirm: { _ in }, onCancel: {})
        let _ = LindoCommandSearch(open: false, onDismiss: {}, query: .constant(""), onSubmitSearch: { _, _, _ in })
        let _ = LindoRankingList(items: [LindoRankingItem(id: "1", rank: 1, title: "热门话题")])
        let _ = LindoContentBlock(kind: .code, language: "swift", copyText: "let x = 1") { Text("let x = 1") }
        let _ = LindoSelectionQuoteBar(onQuote: {})
        let _ = LindoFloorActionBar(likeCount: 3, liked: true)
        let _ = LindoTopicRow(title: "Lindo UI SwiftUI 实测")
        let _ = LindoImageLightbox(open: false, onDismiss: {}) { EmptyView() }
        let _ = LindoBoostPill(item: LindoBoostItem(id: "1", username: "lucas", content: "🚀 支持"))
        let _ = LindoBoostStrip(items: [])
        let _ = LindoBoostComposer(onSubmit: { _ in })
    }

    func testSwiftP1AndP2Regressions_Equatable_FullThemePackParity_BoundedLRUCache_AndModalControls() {
        // 1. LindoThemeState and LindoPalette Equatable conformance
        let s1 = LindoThemeState(isDark: true, preset: .lindoDefault, brandTheme: .officialGold)
        let s2 = LindoThemeState(isDark: true, preset: .lindoDefault, brandTheme: .officialGold)
        let s3 = LindoThemeState(isDark: false, preset: .lindoDefault, brandTheme: .officialGold)
        XCTAssertEqual(s1, s2)
        XCTAssertNotEqual(s1, s3)
        XCTAssertEqual(s1.palette, s2.palette)

        // 2. Full ThemePack fields (brandSwatch, brandLogoDo, darkSemantic, radius) apply cleanly
        let fullPack = LindoThemePack(
            id: "full_parity_ios",
            label: "全字段",
            brandSwatch: Color(lindoHex: 0x11AA22),
            brandLogoDo: Color(lindoHex: 0x334455),
            darkBrand: LindoBrandAccentOverrides(accent: Color(lindoHex: 0x66CCFF)),
            darkSemantic: LindoSemanticOverrides(danger: Color(lindoHex: 0xFF5566)),
            radius: LindoRadiusOverrides(xs: 4, md: 12)
        )
        let applied = LindoTokens.resolvePalette(isDark: true).applying(fullPack)
        XCTAssertEqual(applied.swatch, Color(lindoHex: 0x11AA22))
        XCTAssertEqual(applied.logoDo, Color(lindoHex: 0x334455))
        XCTAssertEqual(applied.accent, Color(lindoHex: 0x66CCFF))
        XCTAssertEqual(applied.verifyTint, Color(lindoHex: 0xFCD34D))
        XCTAssertEqual(applied.semantic.danger, Color(lindoHex: 0xFF5566))
        XCTAssertEqual(applied.radius.xs, 4)
        XCTAssertEqual(applied.radius.md, 12)

        // 3. Bounded LRU cache eviction on LindoSVGPathParser (never exceeds 512)
        LindoSVGPathParser.clearCache()
        XCTAssertEqual(LindoSVGPathParser.cachedCount, 0)
        for i in 0..<560 {
            _ = LindoSVGPathParser.cgPath(from: "M0 \(i) L10 \(i)")
        }
        XCTAssertLessThanOrEqual(LindoSVGPathParser.cachedCount, 512)

        // 4. Zero-AnyView LindoTypedOverlaySlot, onDark icon button tone, and closeOnEscape modal parameter compile & initialize
        let modal = LindoModalShell(open: true, onDismiss: {}, title: "Esc测试", closeOnEscape: true) { Text("ok") }
        XCTAssertEqual(modal.closeOnEscape, true)
        let onDarkBtn = LindoIconButton(iconName: "Close", label: "关闭预览", tone: .onDark) {}
        XCTAssertEqual(onDarkBtn.tone, .onDark)
        let typedStack = LindoOverlayStack(typedSlots: [
            LindoTypedOverlaySlot(id: "t1", priority: 10) { Text("slot") }
        ])
        XCTAssertNotNil(typedStack)
    }

    @MainActor
    func testBatchBRegressions_lifoEscapeStack_dynamicTypeAX5_andBottomSheetOverloads() {
        // 1. LIFO Escape topmost guard across nested overlays + published topToken (only topmost mounts shortcut)
        let stack = LindoOverlayEscapeStack()
        XCTAssertNil(stack.topToken)
        let modalToken = UUID()
        let lightboxToken = UUID()
        stack.push(modalToken)
        XCTAssertTrue(stack.isTopmost(modalToken))
        XCTAssertEqual(stack.topToken, modalToken)

        stack.push(lightboxToken)
        XCTAssertFalse(stack.isTopmost(modalToken), "Background modal must not handle Escape while lightbox is on top")
        XCTAssertTrue(stack.isTopmost(lightboxToken))
        XCTAssertEqual(stack.topToken, lightboxToken)

        stack.pop(lightboxToken)
        XCTAssertTrue(stack.isTopmost(modalToken), "Modal regains topmost Escape after lightbox closes")
        XCTAssertEqual(stack.topToken, modalToken)
        stack.pop(modalToken)
        XCTAssertEqual(stack.depth, 0)
        XCTAssertNil(stack.topToken)

        // 2. Monotonic Dynamic Type AX3/AX4/AX5 progression across reading, meta & chrome (no flattening at AX2)
        let ax3 = lindoDynamicTypeScaleFactor(.accessibility3)
        let ax4 = lindoDynamicTypeScaleFactor(.accessibility4)
        let ax5 = lindoDynamicTypeScaleFactor(.accessibility5)
        XCTAssertGreaterThan(ax3, 1.35)
        XCTAssertGreaterThan(ax4, ax3)
        XCTAssertGreaterThan(ax5, ax4)

        let stateAx3 = LindoThemeState(fontScale: 1.0, dynamicTypeMultiplier: ax3)
        let stateAx5 = LindoThemeState(fontScale: 1.0, dynamicTypeMultiplier: ax5)
        XCTAssertGreaterThan(stateAx5.readingSize(15), stateAx3.readingSize(15))
        XCTAssertGreaterThan(stateAx5.metaSize(12), stateAx3.metaSize(12))
        XCTAssertGreaterThan(stateAx5.chromeSize(14), stateAx3.chromeSize(14))

        // Combined max app fontScale (1.28) + AX5 must continue scaling above AX4 without saturating early
        let maxAppAx4 = LindoThemeState(fontScale: 1.28, dynamicTypeMultiplier: ax4)
        let maxAppAx5 = LindoThemeState(fontScale: 1.28, dynamicTypeMultiplier: ax5)
        XCTAssertGreaterThan(maxAppAx5.readingSize(15), maxAppAx4.readingSize(15))

        // 3. .lindoBottomSheet modifier supports headerActions + footer overloads
        let modifiedView = Text("Host")
            .lindoBottomSheet(
                isPresented: .constant(false),
                title: "导出",
                headerActions: { LindoIconButton(iconName: "Refresh", label: "刷新") {} },
                footer: { LindoButton("确定", variant: .primary) {} },
                content: { Text("Body") }
            )
        XCTAssertNotNil(modifiedView)
    }
}
