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
    func testAll99CanonicalSwiftUISymbolsInstantiateCleanly() {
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
                LindoProgressBar(progress: 0.5, label: "同步进度", showPercent: true)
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
        let _ = LindoFormatToolbar(items: [LindoFormatAction(id: "bold", label: "加粗", icon: "Bold")], onAction: { _ in })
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
        let _ = LindoFullScreenPage(title: "详情页", onBack: {}) { Text("Body") }
        let _ = LindoBottomNavBar(
            items: [LindoBottomNavItem(key: "home", label: "首页", icon: "Home")],
            activeKey: "home",
            onSelect: { _ in }
        )
        let _ = LindoModalShell(open: false, onDismiss: {}) { EmptyView() }
        let _ = LindoBottomSheet(isPresented: .constant(false)) { EmptyView() }
        let _ = LindoPopoverMenu(isPresented: .constant(false), items: []) { EmptyView() }
        let _ = LindoTooltip("快捷搜索", shortcut: "⌘K")
        let _ = LindoConfirmDialog(open: false, onDismiss: {}, onConfirm: {}, title: "删除")
        let _ = LindoStatusBanner(kind: .verify, title: "正在进行安全确认")
        let _ = LindoUploadStatusBar(status: .uploading, fileName: "demo.png", progress: 0.4)
        let _ = LindoToastHost(toasts: [LindoToastItem(id: "1", message: "已复制", tone: .success)])
        let _ = LindoOverlayStack<EmptyView>(slots: [])
        let _ = LindoEmptyState("暂无内容")
        let _ = LindoLoadStateFooter(state: .end)
        let _ = LindoPageLoader(label: "正在进入社区…")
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
        let _ = LindoUserIdentityLockup(displayName: "Lucas", username: "@lucas", trustLevel: 3)
        // Wave 2 — 16 P1 symbols (68 -> 84)
        let _ = LindoFloorScrubberRail(currentFloor: 3, totalFloors: 20, onJumpToFloor: { _ in })
        let _ = LindoOpenTabsBar(items: [LindoOpenTabItem(id: "t1", title: "最新话题")], activeId: "t1", onSelect: { _ in })
        let _ = LindoPollCard(options: [LindoPollOption(id: "a", label: "选项 A")], selectedIds: [], onToggleOption: { _ in })
        let _ = LindoEmojiPicker(groups: [LindoEmojiGroup(id: "g1", label: "常用", items: [LindoEmojiItem(id: "e1", code: "rocket", unicode: "🚀")])], onSelect: { _ in })
        let _ = LindoInlineQuoteCard(authorName: "neo", excerpt: "原楼摘要")
        let _ = LindoChatBubble(senderName: "neo", timestamp: "12:00") { Text("你好") }
        let _ = LindoChatComposerBar(value: .constant(""), onSend: {})
        let _ = LindoNewItemsPill(label: "回到最新", count: 5, direction: .down, onClick: {})
        let _ = LindoTagMultiInput(tags: .constant(["SwiftUI"]))
        let _ = LindoTypographyPanel(
            fontFamily: .system,
            onFontFamilyChange: { _ in },
            onFontStepChange: { _ in },
            onReadingWidthChange: { _ in },
            onPaperThemeChange: { _ in }
        )
        let _ = LindoTocPanel(headings: [LindoTocHeading(id: "h1", text: "简介", level: 1)], onSelect: { _ in })
        let _ = LindoRevisionDiffView(currentVersion: 1, totalVersions: 2, bodyDiff: [LindoDiffSegment(kind: .added, text: "新增")], onVersionChange: { _ in })
        let _ = LindoSuggestionStrip(items: [LindoSuggestionItem(id: "s1", label: "neo", kind: .mention)], onSelect: { _ in })
        let _ = LindoDataTable(columns: [LindoTableColumn(key: "k", header: "列")], rows: [LindoTableRow(id: "r1", cells: ["值"])])
        let _ = LindoAccordion(items: [LindoAccordionItem(key: "a1", title: "设置分组")])
        let _ = LindoPostHeaderLine(authorName: "neo", floorNumber: 1, timestamp: "刚刚")
        // Wave 3 — 15 P2 symbols (84 -> 99)
        let _ = LindoInTopicFindBar(query: .constant("Swift"), activeMatch: 1, totalMatches: 3, onPrev: {}, onNext: {}, onClose: {})
        let _ = LindoSideRail(items: [LindoSideRailItem(key: "home", label: "首页", icon: "Home")], activeKey: "home", onSelect: { _ in })
        let _ = LindoFloatingEdgeFab(onClick: {})
        let _ = LindoPinnedTopicsBar(items: [LindoPinnedTopicItem(id: "p1", title: "置顶公告")], onSelect: { _ in })
        let _ = LindoEarlierRepliesDivider(state: .idle, remainingCount: 12, onLoadEarlier: {})
        let _ = LindoPullRefreshContainer(refreshing: false, onRefresh: {}) { Text("Feed") }
        let _ = LindoDateRangeBar(afterIso: "2026-12-01", beforeIso: "2026-12-25", onApply: { _, _ in })
        let _ = LindoTopicMapStrip(metrics: [LindoMetricItem(id: "replies", label: "回复", value: "42")])
        let _ = LindoActionSheet(open: false, onDismiss: {}, items: [LindoActionSheetItem(id: "copy", title: "复制链接")])
        let _ = LindoReactionPicker(options: [LindoReactionOption(id: "heart", emoji: "❤️", count: 5)], onSelect: { _ in })
        let _ = LindoFileAttachmentCard(kind: .file, fileName: "spec.pdf", fileSizeLabel: "1.2 MB")
        let _ = LindoInlineConfirmBar(message: "确认删除吗？", onConfirm: {}, onCancel: {})
        let _ = LindoActivityRow(metaText: "5 分钟前", title: "你收到一条新回复", excerpt: "感谢分享")
        let _ = LindoQuickEntryTile(title: "我的收藏", icon: "Bookmark", badgeCount: 4, onClick: {})
        let _ = LindoShortcutGuide(groups: [LindoShortcutGroup(id: "nav", title: "导航", items: [LindoShortcutEntry(id: "f", label: "查找", keys: ["⌘", "F"])])])
    }

    @MainActor
    func testWave3P2Components_All15BehavioralContracts() {
        // P2-1: LindoInTopicFindBar counter formatting & edge cases
        XCTAssertNil(LindoInTopicFindBar.counterText(query: "   ", activeMatch: 0, totalMatches: 0))
        XCTAssertEqual(LindoInTopicFindBar.counterText(query: "swift", activeMatch: 0, totalMatches: 0), "无匹配")
        XCTAssertEqual(LindoInTopicFindBar.counterText(query: "swift", activeMatch: 2, totalMatches: 7), "2/7")
        XCTAssertEqual(LindoInTopicFindBar.counterText(query: "swift", activeMatch: 0, totalMatches: 5), "1/5")
        XCTAssertEqual(LindoInTopicFindBar.counterText(query: "swift", activeMatch: 99, totalMatches: 5), "5/5")
        let findBar = LindoInTopicFindBar(
            open: true,
            query: .constant("Lindo"),
            onQueryChange: { _ in },
            activeMatch: 1,
            totalMatches: 4,
            caseSensitive: true,
            accessibilityId: "lindo.findBar.topic",
            onPrev: {},
            onNext: {},
            onClose: {},
            onToggleCaseSensitive: {}
        )
        XCTAssertTrue(findBar.caseSensitive)
        XCTAssertEqual(findBar.accessibilityId, "lindo.findBar.topic")

        // P2-2: LindoSideRail merged VoiceOver & generic header/footer/flyout slots
        let railUnread = LindoSideRailItem(key: "msg", label: "消息", icon: "Bell", selectedIcon: "BellSelected", badgeCount: 15)
        let railDot = LindoSideRailItem(key: "me", label: "我的", icon: "User", badgeDot: true)
        let railPlain = LindoSideRailItem(key: "home", label: "首页", icon: "Home")
        XCTAssertEqual(LindoSideRail<EmptyView, EmptyView, EmptyView>.accessibilitySummary(for: railUnread), "消息，15 条未读")
        XCTAssertEqual(LindoSideRail<EmptyView, EmptyView, EmptyView>.accessibilitySummary(for: railDot), "我的，有未读消息")
        XCTAssertEqual(LindoSideRail<EmptyView, EmptyView, EmptyView>.accessibilitySummary(for: railPlain), "首页")
        let rail = LindoSideRail(
            items: [railPlain, railUnread, railDot],
            activeKey: "home",
            collapsed: false,
            flyoutOpen: true,
            ariaLabel: "社区侧栏",
            accessibilityId: "lindo.sideRail.main",
            onSelect: { _ in },
            onToggleCollapse: {},
            onCloseFlyout: {},
            header: { LindoBrandMark(size: 20) },
            footer: { LindoIconButton(iconName: "Settings", label: "设置") {} },
            flyoutContent: { Text("浮层内容") }
        )
        XCTAssertTrue(rail.flyoutOpen)
        XCTAssertEqual(rail.ariaLabel, "社区侧栏")

        // P2-3: LindoFloatingEdgeFab clamping, magnetic snap & drag-threshold tap suppression
        XCTAssertEqual(LindoFloatingEdgeFab<EmptyView>.clampedYRatio(0.02, minYRatio: 0.15, maxYRatio: 0.85), 0.15, accuracy: 0.0001)
        XCTAssertEqual(LindoFloatingEdgeFab<EmptyView>.clampedYRatio(0.99, minYRatio: 0.15, maxYRatio: 0.85), 0.85, accuracy: 0.0001)
        XCTAssertEqual(LindoFloatingEdgeFab<EmptyView>.clampedYRatio(.nan, minYRatio: 0.15, maxYRatio: 0.85), 0.78, accuracy: 0.0001)
        XCTAssertEqual(LindoFloatingEdgeFab<EmptyView>.resolvedEdge(centerX: 80, containerWidth: 400), .left)
        XCTAssertEqual(LindoFloatingEdgeFab<EmptyView>.resolvedEdge(centerX: 280, containerWidth: 400), .right)
        XCTAssertEqual(LindoFloatingEdgeFab<EmptyView>.resolvedEdge(centerX: .nan, containerWidth: 400, fallback: .left), .left)
        XCTAssertFalse(LindoFloatingEdgeFab<EmptyView>.isDragDistance(CGSize(width: 3, height: 4)))
        XCTAssertTrue(LindoFloatingEdgeFab<EmptyView>.isDragDistance(CGSize(width: 6, height: 6)))
        let edgeFab = LindoFloatingEdgeFab(
            edge: .left,
            yRatio: 0.5,
            onEdgeChange: { _, _ in },
            onClick: {},
            label: "刷新帖子",
            loading: false,
            draggable: true,
            iconName: "Refresh",
            lightweightFlat: true,
            accessibilityId: "lindo.edgeFab.main"
        ) {
            LindoIcon("Sparkles", size: 18)
        }
        XCTAssertEqual(edgeFab.edge, .left)
        XCTAssertTrue(edgeFab.lightweightFlat)

        // P2-4: LindoPinnedTopicsBar badge text & controlled expansion
        XCTAssertEqual(LindoPinnedTopicsBar.headerBadgeText(count: 3), "3 置顶")
        XCTAssertEqual(LindoPinnedTopicsBar.headerBadgeText(count: -2, pinnedLabel: "公告"), "0 公告")
        let pinnedItem = LindoPinnedTopicItem(id: "t1", title: "置顶规范", unread: true, category: "公告", timeAgo: "2小时前")
        XCTAssertEqual(pinnedItem, LindoPinnedTopicItem(id: "t1", title: "置顶规范", unread: true, category: "公告", timeAgo: "2小时前"))
        let pinnedBar = LindoPinnedTopicsBar(
            items: [pinnedItem],
            onSelect: { _ in },
            expanded: true,
            onExpandedChange: { _ in },
            pinnedLabel: "置顶",
            showDivider: true,
            accessibilityId: "lindo.pinnedBar.feed"
        )
        XCTAssertEqual(pinnedBar.expanded, true)

        // P2-5: LindoEarlierRepliesDivider delay normalization & all states
        XCTAssertEqual(LindoEarlierRepliesDivider.normalizedDelayMs(-50), 0)
        XCTAssertEqual(LindoEarlierRepliesDivider.normalizedDelayMs(140), 140)
        XCTAssertEqual(LindoEarlierRepliesDivider.formattedIdleLabel(label: "加载更早回复", remainingCount: 18), "加载更早回复 (18)")
        XCTAssertEqual(LindoEarlierRepliesDivider.formattedIdleLabel(label: "加载更早回复", remainingCount: 0), "加载更早回复")
        for st in LindoEarlierRepliesState.allCases {
            let div = LindoEarlierRepliesDivider(
                state: st,
                remainingCount: 8,
                delayMs: 140,
                onLoadEarlier: {},
                onRetry: {},
                accessibilityId: "lindo.earlier.\(st.rawValue)"
            )
            XCTAssertEqual(div.state, st)
        }

        // P2-6: LindoPullRefreshContainer dead-zone & threshold gating
        XCTAssertEqual(LindoPullRefreshContainer<EmptyView, EmptyView>.effectivePullDistance(rawDy: 10, deadZone: 16), 0)
        XCTAssertGreaterThan(LindoPullRefreshContainer<EmptyView, EmptyView>.effectivePullDistance(rawDy: 120, deadZone: 16), 64)
        XCTAssertEqual(LindoPullRefreshContainer<EmptyView, EmptyView>.effectivePullDistance(rawDy: .nan, deadZone: 16), 0)
        XCTAssertTrue(LindoPullRefreshContainer<EmptyView, EmptyView>.shouldTriggerRefresh(effectivePull: 70, threshold: 64, enabled: true, refreshing: false))
        XCTAssertFalse(LindoPullRefreshContainer<EmptyView, EmptyView>.shouldTriggerRefresh(effectivePull: 70, threshold: 64, enabled: true, refreshing: true))
        XCTAssertFalse(LindoPullRefreshContainer<EmptyView, EmptyView>.shouldTriggerRefresh(effectivePull: 70, threshold: 64, enabled: false, refreshing: false))
        XCTAssertFalse(LindoPullRefreshContainer<EmptyView, EmptyView>.shouldTriggerRefresh(effectivePull: 40, threshold: 64, enabled: true, refreshing: false))
        let pullRefresh = LindoPullRefreshContainer(
            refreshing: false,
            accessibilityId: "lindo.pullRefresh.feed",
            onRefresh: {},
            newItemsPillSlot: { LindoNewItemsPill(label: "有新主题", count: 3, onClick: {}) },
            content: { Text("列表") }
        )
        XCTAssertEqual(pullRefresh.deadZonePx, 16)
        XCTAssertEqual(pullRefresh.thresholdPx, 64)

        // P2-7: LindoDateRangeBar 429-safe ISO validation, inverted-range guard & presets
        XCTAssertTrue(LindoDateRangeBar.isValidIsoDate("2026-12-25"))
        XCTAssertFalse(LindoDateRangeBar.isValidIsoDate("2026-02-30"))
        XCTAssertFalse(LindoDateRangeBar.isValidIsoDate("2026-12"))
        XCTAssertFalse(LindoDateRangeBar.isValidIsoDate("abc"))
        XCTAssertFalse(LindoDateRangeBar.isRangeInverted(afterIso: "2026-12-01", beforeIso: "2026-12-25"))
        XCTAssertTrue(LindoDateRangeBar.isRangeInverted(afterIso: "2026-12-26", beforeIso: "2026-12-25"))
        XCTAssertTrue(LindoDateRangeBar.canApply(afterIso: "2026-12-01", beforeIso: "2026-12-25", enabled: true))
        XCTAssertFalse(LindoDateRangeBar.canApply(afterIso: "2026-12-26", beforeIso: "2026-12-25", enabled: true))
        XCTAssertFalse(LindoDateRangeBar.canApply(afterIso: "2026-02-30", beforeIso: "2026-12-25", enabled: true))
        XCTAssertFalse(LindoDateRangeBar.canApply(afterIso: "2026-12-01", beforeIso: "2026-12-25", enabled: false))
        XCTAssertFalse(LindoDateRangeBar.canApply(afterIso: "", beforeIso: "2026-12-25", enabled: true))
        let preset7 = LindoDateRangePreset(id: "7d", label: "近7天", afterIso: "2026-12-18", beforeIso: "2026-12-25")
        XCTAssertEqual(preset7, LindoDateRangePreset(id: "7d", label: "近7天", afterIso: "2026-12-18", beforeIso: "2026-12-25"))
        let dateBar = LindoDateRangeBar(
            afterIso: "2026-12-01",
            beforeIso: "2026-12-25",
            presets: [preset7],
            applyOnPreset: false,
            showDayStepper: true,
            accessibilityId: "lindo.dateRange.search",
            onApply: { _, _ in },
            onReset: {}
        )
        XCTAssertFalse(dateBar.applyOnPreset)

        // P2-8: LindoTopicMapStrip merged VoiceOver labels & participants/links
        let participant = LindoTopicParticipant(username: "neo", displayName: "站长", postCount: 14)
        let popLink = LindoTopicPopularLink(url: "https://linux.do", title: "LINUX DO", domain: "linux.do", clicks: 88)
        XCTAssertEqual(LindoTopicMapStrip.participantAccessibilityLabel(participant), "站长，14 帖")
        XCTAssertEqual(LindoTopicMapStrip.linkAccessibilityLabel(popLink), "LINUX DO，linux.do，88 次点击")
        let topicMap = LindoTopicMapStrip(
            metrics: [LindoMetricItem(id: "v", label: "浏览", value: "3.2k")],
            participants: [participant],
            onSelectParticipant: { _ in },
            links: [popLink],
            onOpenLink: { _ in },
            defaultLinksExpanded: true,
            accessibilityId: "lindo.topicMap.main"
        )
        XCTAssertTrue(topicMap.defaultLinksExpanded)

        // P2-9: LindoActionSheet Sendable/Equatable item, single-divider rule & auto-dismiss rule
        XCTAssertTrue(LindoActionSheet.shouldAutoDismiss(for: .action, closeOnAction: true))
        XCTAssertFalse(LindoActionSheet.shouldAutoDismiss(for: .action, closeOnAction: false))
        XCTAssertFalse(LindoActionSheet.shouldAutoDismiss(for: .toggle, closeOnAction: true))
        XCTAssertNil(LindoActionSheet.leadingDividerInset(at: 0, dividerBefore: false, hasIcon: true))
        XCTAssertEqual(LindoActionSheet.leadingDividerInset(at: 0, dividerBefore: true, hasIcon: true), 0)
        XCTAssertEqual(LindoActionSheet.leadingDividerInset(at: 1, dividerBefore: false, hasIcon: true), 46)
        XCTAssertEqual(LindoActionSheet.leadingDividerInset(at: 1, dividerBefore: true, hasIcon: true), 0, "dividerBefore on index > 0 must render a single full-width divider instead of stacking two dividers")
        let sheetItemA = LindoActionSheetItem(id: "mute", title: "免打扰", icon: "Bell", kind: .toggle, checked: true, onToggle: { _ in })
        let sheetItemB = LindoActionSheetItem(id: "mute", title: "免打扰", icon: "Bell", kind: .toggle, checked: true)
        XCTAssertEqual(sheetItemA, sheetItemB)
        let actionSheet = LindoActionSheet(
            open: false,
            onDismiss: {},
            title: "话题操作",
            subtitle: "选择一项操作",
            items: [
                sheetItemA,
                LindoActionSheetItem(id: "del", title: "删除主题", icon: "Trash", destructive: true, dividerBefore: true, onSelect: {}),
            ],
            cancelLabel: "取消",
            closeOnAction: true,
            accessibilityId: "lindo.actionSheet.topic"
        )
        XCTAssertEqual(actionSheet.items.count, 2)

        // P2-10: LindoReactionPicker option label & custom glyph slot
        let reactOpt = LindoReactionOption(id: "rocket", emoji: "🚀", label: "火箭", count: 9)
        XCTAssertEqual(LindoReactionPicker<EmptyView>.accessibilityLabel(for: reactOpt, selected: true), "火箭，9，已选")
        XCTAssertEqual(LindoReactionPicker<EmptyView>.accessibilityLabel(for: reactOpt, selected: false), "火箭，9")
        let reactionPicker = LindoReactionPicker(
            options: [reactOpt],
            selectedId: "rocket",
            onSelect: { _ in },
            onClose: {},
            accessibilityId: "lindo.reactionPicker.post"
        ) { opt in
            Text(opt.emoji)
        }
        XCTAssertEqual(reactionPicker.selectedId, "rocket")

        // P2-11: LindoFileAttachmentCard file/image + ready/loading/failed states
        XCTAssertEqual(
            LindoFileAttachmentCard<EmptyView>.accessibilitySummary(fileName: "report.pdf", fileSizeLabel: "2.4 MB", state: .ready, errorText: nil),
            "report.pdf，2.4 MB"
        )
        XCTAssertEqual(
            LindoFileAttachmentCard<EmptyView>.accessibilitySummary(fileName: "photo.png", fileSizeLabel: nil, state: .failed, errorText: "网络超时"),
            "photo.png，网络超时"
        )
        for kind in LindoAttachmentKind.allCases {
            for st in LindoAttachmentState.allCases {
                let card = LindoFileAttachmentCard(
                    kind: kind,
                    fileName: "asset.\(kind.rawValue)",
                    fileSizeLabel: "420 KB",
                    state: st,
                    errorText: st == .failed ? "上传失败" : nil,
                    onClick: {},
                    onRetry: {},
                    onRemove: {},
                    accessibilityId: "lindo.attach.\(kind.rawValue).\(st.rawValue)"
                ) {
                    LindoIcon("Image", size: 20)
                }
                XCTAssertEqual(card.kind, kind)
                XCTAssertEqual(card.state, st)
            }
        }

        // P2-12: LindoInlineConfirmBar destructive & busy states
        let inlineConfirm = LindoInlineConfirmBar(
            open: true,
            message: "确定永久删除吗？",
            description: "删除后不可恢复",
            confirmLabel: "删除",
            cancelLabel: "取消",
            destructive: true,
            busy: true,
            onConfirm: {},
            onCancel: {},
            accessibilityId: "lindo.inlineConfirm.delete"
        )
        XCTAssertTrue(inlineConfirm.destructive)
        XCTAssertTrue(inlineConfirm.busy)

        // P2-13: LindoActivityRow with leading, badgesSlot & strict sibling trailing
        let actRow = LindoActivityRow(
            metaText: "10 分钟前 · 回复了你",
            title: "关于 SwiftUI 跨端设计系统的讨论",
            excerpt: "这版 99 个规范组件终于补齐了全部缺口。",
            unread: true,
            selected: false,
            showDivider: true,
            onClick: {},
            accessibilityId: "lindo.activityRow.1",
            leading: { LindoAvatar(name: "neo", size: LindoAvatarSize.sm.rawValue) },
            badgesSlot: { LindoBadge(tone: .accent, text: "精华") },
            trailing: { LindoIconButton(iconName: "MoreHoriz", label: "更多") {} }
        )
        XCTAssertTrue(actRow.unread)

        // P2-14: LindoQuickEntryTile merged VoiceOver label & lock/badge states
        let tileUnread = LindoQuickEntryTile(title: "私信", subtitle: "站内沟通", icon: "Mail", badgeCount: 7, accented: true, onClick: {})
        XCTAssertEqual(tileUnread.mergedAccessibilityLabel, "私信，站内沟通，7 条未读")
        let tileLocked = LindoQuickEntryTile(title: "勋章", icon: "AwardBadge", badgeText: "VIP", locked: true)
        XCTAssertEqual(tileLocked.mergedAccessibilityLabel, "勋章，VIP，需登录解锁")

        // P2-15: LindoShortcutGuide responsive column clamping & collapse
        XCTAssertEqual(LindoShortcutGuide.clampedColumns(0), 1)
        XCTAssertEqual(LindoShortcutGuide.clampedColumns(5), 3)
        XCTAssertEqual(LindoShortcutGuide.effectiveColumns(requested: 3, availableWidth: 390), 1)
        XCTAssertEqual(LindoShortcutGuide.effectiveColumns(requested: 3, availableWidth: 700), 2)
        XCTAssertEqual(LindoShortcutGuide.effectiveColumns(requested: 3, availableWidth: 1024), 3)
        XCTAssertEqual(LindoShortcutGuide.effectiveColumns(requested: 2, availableWidth: .nan), 2)
        let guide = LindoShortcutGuide(
            groups: [
                LindoShortcutGroup(id: "g1", title: "阅读", items: [
                    LindoShortcutEntry(id: "e1", label: "查找", keys: ["⌘", "F"], description: "在当前主题内搜索"),
                ]),
            ],
            columns: 3,
            title: "键盘快捷键",
            emptyLabel: "暂无快捷键",
            accessibilityId: "lindo.shortcutGuide.main"
        )
        XCTAssertEqual(guide.columns, 3)
    }

    @MainActor
    func testVisualFidelityAndBatchABRegressions() {
        // Batch A #1: Safe nanosecond duration helper guards NaN, Inf, negative, and >3600s overflow
        XCTAssertEqual(lindoSafeDurationNanoseconds(.nan), 0)
        XCTAssertEqual(lindoSafeDurationNanoseconds(.infinity), 0)
        XCTAssertEqual(lindoSafeDurationNanoseconds(-.infinity), 0)
        XCTAssertEqual(lindoSafeDurationNanoseconds(-2.5), 0)
        XCTAssertEqual(lindoSafeDurationNanoseconds(0), 0)
        XCTAssertEqual(lindoSafeDurationNanoseconds(1.6), 1_600_000_000)
        XCTAssertEqual(lindoSafeDurationNanoseconds(9_999_999), 3_600_000_000_000)

        // Batch A #3: Window/scene-scoped LindoOverlayEscapeStack isolation + EnvironmentValues fallback
        let env = EnvironmentValues()
        XCTAssertTrue(env.lindoEscapeStack === LindoOverlayEscapeStack.shared)
        let windowA = LindoOverlayEscapeStack()
        let windowB = LindoOverlayEscapeStack()
        let lightboxToken = UUID()
        let sheetToken = UUID()
        windowA.push(lightboxToken)
        XCTAssertTrue(windowA.isTopmost(lightboxToken))
        XCTAssertNil(windowB.topToken, "Separate scene stacks must remain completely isolated across windows")
        windowA.push(sheetToken)
        XCTAssertFalse(windowA.isTopmost(lightboxToken), "Sheet above lightbox must block lightbox topmost shortcuts")
        XCTAssertTrue(windowA.isTopmost(sheetToken))
        windowA.pop(sheetToken)
        XCTAssertTrue(windowA.isTopmost(lightboxToken))
        windowA.pop(lightboxToken)
        XCTAssertNil(windowA.topToken)

        // Batch A #4: LindoBottomSheet footer-only initializer & .lindoBottomSheet(footer:content:) modifier
        let footerSheet = LindoBottomSheet(
            isPresented: .constant(false),
            title: "确认操作",
            footer: { LindoButton("完成", variant: .primary) {} },
            content: { Text("正文") }
        )
        XCTAssertNotNil(footerSheet)
        let modifiedFooterSheet = Text("Host").lindoBottomSheet(
            isPresented: .constant(false),
            title: "导出",
            footer: { LindoButton("确定", variant: .primary) {} },
            content: { Text("Body") }
        )
        XCTAssertNotNil(modifiedFooterSheet)

        // Batch B: LindoMenuItem Sendable conformance
        let sendableMenuItem: any Sendable = LindoMenuItem(id: "copy", label: "复制", onSelect: {})
        XCTAssertNotNil(sendableMenuItem)

        // V1: LindoSideRail default .rail layout, opt-in .sidebar layout & circular primaryAction
        let defaultRail = LindoSideRail(
            items: [LindoSideRailItem(key: "home", label: "首页", icon: "Home", badgeCount: 5)],
            activeKey: "home",
            primaryAction: LindoSideRailPrimaryAction(label: "发帖", iconName: "Plus"),
            onSelect: { _ in },
            onPrimaryAction: {}
        )
        XCTAssertEqual(defaultRail.layout, .rail)
        XCTAssertEqual(defaultRail.primaryAction, LindoSideRailPrimaryAction(label: "发帖", iconName: "Plus"))
        let sidebarRail = LindoSideRail(
            items: [LindoSideRailItem(key: "home", label: "首页", icon: "Home")],
            activeKey: "home",
            layout: .sidebar,
            collapsed: false,
            onSelect: { _ in }
        )
        XCTAssertEqual(sidebarRail.layout, .sidebar)

        // V4: LindoFloatingGlassBar compactPadding option
        let compactGlass = LindoFloatingGlassBar(compactPadding: true) {
            LindoIcon("Refresh", size: 18)
        }
        XCTAssertTrue(compactGlass.compactPadding)
        let standardGlass = LindoFloatingGlassBar {
            LindoIcon("Home", size: 18)
        }
        XCTAssertFalse(standardGlass.compactPadding)

        // Tier-2: LindoShortcutGuide interior separator token detection preserves single/chord-final "/" and "+"
        XCTAssertFalse(LindoShortcutGuide.isInteriorSeparatorToken("/", at: 0, totalCount: 1))
        XCTAssertFalse(LindoShortcutGuide.isInteriorSeparatorToken("+", at: 1, totalCount: 2))
        XCTAssertTrue(LindoShortcutGuide.isInteriorSeparatorToken("或", at: 1, totalCount: 3))
        XCTAssertTrue(LindoShortcutGuide.isInteriorSeparatorToken("/", at: 1, totalCount: 3))
    }

    @MainActor
    func testWave2P1Components_All16BehavioralContracts() {
        // P1-1: LindoFloorScrubberRail floor mapping & clamping
        XCTAssertEqual(LindoFloorScrubberRail.floorForRatio(0, totalFloors: 25), 1)
        XCTAssertEqual(LindoFloorScrubberRail.floorForRatio(1, totalFloors: 25), 25)
        XCTAssertEqual(LindoFloorScrubberRail.floorForRatio(0.5, totalFloors: 25), 13)
        XCTAssertEqual(LindoFloorScrubberRail.floorForRatio(-0.5, totalFloors: 10), 1)
        XCTAssertEqual(LindoFloorScrubberRail.floorForRatio(1.8, totalFloors: 10), 10)
        XCTAssertEqual(LindoFloorScrubberRail.floorForRatio(.nan, totalFloors: 10), 1)
        XCTAssertEqual(LindoFloorScrubberRail.clampedFloor(99, totalFloors: 12), 12)
        let scrubber = LindoFloorScrubberRail(
            currentFloor: 5,
            totalFloors: 40,
            variant: .both,
            currentDateLabel: "2026-12-25",
            startDateLabel: "12月",
            endDateLabel: "今天",
            lightweightFlat: true,
            accessibilityId: "lindo.scrubber.topic",
            onJumpToFloor: { _ in },
            onScrubPreview: { _ in },
            onPillClick: {}
        )
        XCTAssertEqual(scrubber.variant, .both)
        XCTAssertTrue(scrubber.lightweightFlat)

        // P1-2: LindoOpenTabsBar pinned default closable=false & custom trailing
        let pinnedTab = LindoOpenTabItem(id: "home", title: "首页", pinned: true)
        let normalTab = LindoOpenTabItem(id: "t1", title: "主题 #1", icon: "BookOpen", unread: true)
        XCTAssertFalse(pinnedTab.closable)
        XCTAssertTrue(normalTab.closable)
        let openTabs = LindoOpenTabsBar(
            items: [pinnedTab, normalTab],
            activeId: "t1",
            enableShortcutClose: true,
            draggableRegion: true,
            accessibilityId: "lindo.openTabs.main",
            onSelect: { _ in },
            onClose: { _ in },
            onCloseAll: {},
            trailing: { LindoIconButton(iconName: "Plus", label: "新标签") {} }
        )
        XCTAssertEqual(openTabs.items.count, 2)

        // P1-3: LindoPollCard percentage calculation & min/max selection gating
        let optA = LindoPollOption(id: "a", label: "SwiftUI", votes: 30)
        let optB = LindoPollOption(id: "b", label: "Explicit", votes: 10, percent: 75)
        XCTAssertEqual(LindoPollCard.resolvedPercent(for: optA, totalVotes: 100), 30, accuracy: 0.01)
        XCTAssertEqual(LindoPollCard.resolvedPercent(for: optB, totalVotes: 100), 75, accuracy: 0.01)
        XCTAssertEqual(LindoPollCard.resolvedPercent(for: optA, totalVotes: 0), 0, accuracy: 0.01)
        XCTAssertFalse(LindoPollCard.canSubmit(selectedCount: 0, minSelections: 1, maxSelections: 2, closed: false, submitting: false))
        XCTAssertTrue(LindoPollCard.canSubmit(selectedCount: 2, minSelections: 1, maxSelections: 2, closed: false, submitting: false))
        XCTAssertFalse(LindoPollCard.canSubmit(selectedCount: 3, minSelections: 1, maxSelections: 2, closed: false, submitting: false))
        XCTAssertFalse(LindoPollCard.canSubmit(selectedCount: 1, minSelections: 1, maxSelections: 2, closed: true, submitting: false))
        let poll = LindoPollCard(
            title: "技术栈调查",
            options: [optA, optB],
            multiple: true,
            minSelections: 1,
            maxSelections: 2,
            selectedIds: ["a"],
            totalVotes: 40,
            hasVoted: false,
            showResults: true,
            errorText: "请至少选择一项",
            accessibilityId: "lindo.poll.main",
            onToggleOption: { _ in },
            onSubmitVote: {},
            onRevokeVote: {},
            onToggleResults: {}
        )
        XCTAssertEqual(poll.maxSelections, 2)

        // P1-4: LindoEmojiPicker filtering across code/label/keywords + custom slot
        let emojiGroups = [
            LindoEmojiGroup(id: "g1", label: "常用", icon: "Smile", items: [
                LindoEmojiItem(id: "e1", code: "rocket", label: "火箭", unicode: "🚀", keywords: ["launch", "boost"]),
                LindoEmojiItem(id: "e2", code: "heart", label: "红心", unicode: "❤️", keywords: ["love"]),
            ]),
        ]
        XCTAssertEqual(LindoEmojiPicker<EmptyView>.filterItems(query: "boost", in: emojiGroups).map(\.id), ["e1"])
        XCTAssertEqual(LindoEmojiPicker<EmptyView>.filterItems(query: "红心", in: emojiGroups).map(\.id), ["e2"])
        XCTAssertTrue(LindoEmojiPicker<EmptyView>.filterItems(query: "nonexistent", in: emojiGroups).isEmpty)
        let customPicker = LindoEmojiPicker(groups: emojiGroups, recentItems: [emojiGroups[0].items[0]], accessibilityId: "lindo.emoji.picker", onSelect: { _ in }) { item in
            Text(item.unicode ?? item.code)
        }
        XCTAssertEqual(customPicker.recentItems.count, 1)

        // P1-5: LindoInlineQuoteCard controlled & custom expandedContent
        let quoteCard = LindoInlineQuoteCard(
            authorName: "neo",
            authorUsername: "neo",
            isOp: true,
            floorNumber: 4,
            excerpt: "摘要",
            fullContent: "完整内容",
            expanded: true,
            accessibilityId: "lindo.quote.card",
            onExpandedChange: { _ in },
            onJumpToSource: {},
            expandedContent: { Text("富文本展开") }
        )
        XCTAssertTrue(quoteCard.isOp)
        XCTAssertEqual(quoteCard.floorNumber, 4)

        // P1-6 & P1-7: LindoChatBubble & LindoChatComposerBar
        let replyPreview = LindoChatReplyPreview(authorName: "alice", excerpt: "晚上好", onJump: {})
        XCTAssertEqual(replyPreview, LindoChatReplyPreview(authorName: "alice", excerpt: "晚上好"))
        let bubble = LindoChatBubble(
            isOwn: true,
            senderName: "lucas",
            timestamp: "15:30",
            groupedWithPrevious: false,
            dateSeparator: "今天",
            replyPreview: replyPreview,
            status: .failed,
            onRetry: {},
            onReply: {},
            accessibilityId: "lindo.chat.bubble.1",
            actions: { LindoIconButton(iconName: "Copy", label: "复制") {} },
            content: { Text("测试消息") }
        )
        XCTAssertEqual(bubble.status, .failed)

        XCTAssertFalse(LindoChatComposerBar<EmptyView, EmptyView, EmptyView>.resolvesCanSend(value: "   ", sending: false, enabled: true, override: nil))
        XCTAssertTrue(LindoChatComposerBar<EmptyView, EmptyView, EmptyView>.resolvesCanSend(value: "hello", sending: false, enabled: true, override: nil))
        XCTAssertFalse(LindoChatComposerBar<EmptyView, EmptyView, EmptyView>.resolvesCanSend(value: "hello", sending: true, enabled: true, override: true))
        let composer = LindoChatComposerBar(
            value: .constant("hi"),
            onSend: {},
            replyPreview: replyPreview,
            onCancelReply: {},
            onToggleTools: {},
            toolsOpen: true,
            accessibilityId: "lindo.chat.composer",
            uploadStatusSlot: { LindoUploadStatusBar(status: .uploading, fileName: "img.png", progress: 0.5) }
        )
        XCTAssertTrue(composer.toolsOpen)

        // P1-8: LindoNewItemsPill (LD-224) merged VoiceOver & bottomClearance
        let pill = LindoNewItemsPill(
            visible: true,
            label: "有新消息",
            count: 120,
            direction: .down,
            tone: .accent,
            bottomClearance: 64,
            accessibilityId: "lindo.newItems.chat",
            onClick: {},
            onDismiss: {}
        )
        XCTAssertEqual(pill.bottomClearance, 64)
        XCTAssertEqual(pill.mergedAccessibilityLabel, "有新消息，120 条")

        // P1-9: LindoTagMultiInput normalization, dedupe, maxTags & allowCustom
        XCTAssertEqual(LindoTagMultiInput.normalizeTag("  ##ClaudeCode "), "ClaudeCode")
        let afterAdd = LindoTagMultiInput.addingTag("#Swift", to: ["swift"], maxTags: 3)
        XCTAssertEqual(afterAdd, ["swift"], "Must deduplicate tags case-insensitively")
        let capped = LindoTagMultiInput.addingTag("rust", to: ["a", "b"], maxTags: 2)
        XCTAssertEqual(capped.count, 2, "Must enforce maxTags")
        let restricted = LindoTagMultiInput.addingTag("random", to: [], maxTags: 3, allowCustom: false, suggestions: ["AI", "开源"])
        XCTAssertTrue(restricted.isEmpty)
        let allowedSuggested = LindoTagMultiInput.addingTag("ai", to: [], maxTags: 3, allowCustom: false, suggestions: ["AI", "开源"])
        XCTAssertEqual(allowedSuggested, ["AI"])
        XCTAssertEqual(LindoTagMultiInput.availableSuggestions(["AI", "开源", "ai"], excluding: ["AI"]), ["开源"])

        // P1-10: LindoTypographyPanel SSOT paper theme derivation (zero hardcoded hex)
        XCTAssertEqual(LindoTypographyPanel.defaultFontSteps.count, 5)
        let darkPal = LindoTokens.resolvePalette(isDark: true)
        let lightSwatch = LindoTypographyPanel.paperSwatchColors(for: .light, currentPalette: darkPal)
        let sepiaSwatch = LindoTypographyPanel.paperSwatchColors(for: .sepia, currentPalette: darkPal)
        let darkSwatch = LindoTypographyPanel.paperSwatchColors(for: .dark, currentPalette: darkPal)
        XCTAssertNotEqual(lightSwatch.bg, darkSwatch.bg)
        XCTAssertNotEqual(sepiaSwatch.bg, darkSwatch.bg)

        // P1-11: LindoTocPanel heading level clamp
        XCTAssertEqual(LindoTocHeading(id: "h0", text: "Root", level: 0).level, 1)
        XCTAssertEqual(LindoTocHeading(id: "h9", text: "Deep", level: 9).level, 4)

        // P1-12: LindoRevisionDiffView clamping & diff segment equality
        XCTAssertEqual(LindoRevisionDiffView<EmptyView>.clampedVersion(0, totalVersions: 3), 1)
        XCTAssertEqual(LindoRevisionDiffView<EmptyView>.clampedVersion(9, totalVersions: 3), 3)
        XCTAssertEqual(LindoDiffSegment(kind: .added, text: "new"), LindoDiffSegment(kind: .added, text: "new"))

        // P1-13: LindoSuggestionStrip popover & strip
        let suggestion = LindoSuggestionStrip(
            open: true,
            items: [LindoSuggestionItem(id: "1", label: "neo", secondary: "站长", badgeText: "OP", kind: .mention)],
            activeIndex: 0,
            presentation: .popover,
            accessibilityId: "lindo.suggestion.popover",
            onSelect: { _ in },
            onDismiss: {}
        )
        XCTAssertEqual(suggestion.presentation, .popover)

        // P1-14: LindoDataTable columns & rows
        let table = LindoDataTable(
            columns: [
                LindoTableColumn(key: "name", header: "名称"),
                LindoTableColumn(key: "count", header: "数量", align: .end, minWidth: 96),
            ],
            rows: [LindoTableRow(id: "1", cells: ["Lindo", "84"])],
            caption: "组件统计",
            dense: true,
            striped: true,
            accessibilityId: "lindo.table.stats"
        )
        XCTAssertEqual(table.columns[1].align, .end)

        // P1-15: LindoAccordion single & multi toggle logic
        let multiOn = LindoAccordion<EmptyView>.togglingKey("b", in: ["a"], allowMultiple: true)
        XCTAssertEqual(multiOn, ["a", "b"])
        let singleOn = LindoAccordion<EmptyView>.togglingKey("b", in: ["a"], allowMultiple: false)
        XCTAssertEqual(singleOn, ["b"])
        let collapsed = LindoAccordion<EmptyView>.togglingKey("b", in: ["b"], allowMultiple: false)
        XCTAssertTrue(collapsed.isEmpty)

        // P1-16: LindoPostHeaderLine
        let header = LindoPostHeaderLine(
            authorName: "Cornfield",
            authorUsername: "@Cornfield68420",
            isOp: true,
            titleTag: "种子用户",
            floorNumber: 18,
            timestamp: "2026-12-25 15:30",
            edited: true,
            accessibilityId: "lindo.postHeader.18",
            onAuthorClick: {},
            onInspectRevisions: {},
            trailing: { LindoIconButton(iconName: "MoreHoriz", label: "更多") {} }
        )
        XCTAssertEqual(header.floorNumber, 18)
        XCTAssertTrue(header.edited)
    }

    @MainActor
    func testWave1Blockers_LD211RefreshSpin_ExternalLink3Tier_BoostAvatarSlot_AndCommandSearch() {
        // Blocker #5 (LD-211): functional refresh keeps spinning under reduceMotion unless opted out
        XCTAssertTrue(
            LindoRefreshButton.resolvesAnimated(
                animated: nil,
                defaultsLoadingAnimated: true,
                keepSpinOnReduceMotion: true,
                reduceMotion: true
            ),
            "Functional refresh must keep spinning under reduceMotion when keepSpinOnReduceMotion is true"
        )
        XCTAssertFalse(
            LindoRefreshButton.resolvesAnimated(
                animated: false,
                defaultsLoadingAnimated: true,
                keepSpinOnReduceMotion: true,
                reduceMotion: false
            ),
            "Explicit animated=false must keep refresh button static"
        )
        XCTAssertFalse(
            LindoRefreshButton.resolvesAnimated(
                animated: nil,
                defaultsLoadingAnimated: true,
                keepSpinOnReduceMotion: false,
                reduceMotion: true
            ),
            "keepSpinOnReduceMotion=false must honor reduceMotion"
        )
        XCTAssertFalse(
            LindoRefreshButton.resolvesAnimated(
                animated: nil,
                defaultsLoadingAnimated: false,
                keepSpinOnReduceMotion: true,
                reduceMotion: false
            ),
            "Global defaults.loadingAnimated=false must disable spinning when animated is nil"
        )
        let refreshBtn = LindoRefreshButton(
            refreshing: true,
            keepSpinOnReduceMotion: true,
            resetKey: 2,
            size: .sm,
            accessibilityId: "lindo.refresh.feed"
        ) {}
        XCTAssertTrue(refreshBtn.keepSpinOnReduceMotion)
        XCTAssertEqual(refreshBtn.resetKey, 2)
        XCTAssertEqual(refreshBtn.size, .sm)
        XCTAssertEqual(refreshBtn.accessibilityId, "lindo.refresh.feed")

        // Blocker #7: LindoExternalLinkDialog 3-tier resolution + deprecated risky fallback
        let safeDialog = LindoExternalLinkDialog(open: true, url: "https://docs.swift.org", tier: .safe, onConfirm: { _ in }, onCancel: {})
        XCTAssertEqual(safeDialog.resolvedTier, .safe)
        let externalDialog = LindoExternalLinkDialog(open: true, url: "https://example.com", onConfirm: { _ in }, onCancel: {})
        XCTAssertEqual(externalDialog.resolvedTier, .external)
        let legacyRisky = LindoExternalLinkDialog(open: true, url: "https://phish.test", risky: true, onConfirm: { _ in }, onCancel: {})
        XCTAssertEqual(legacyRisky.resolvedTier, .risky)
        let explicitOverride = LindoExternalLinkDialog(open: true, url: "https://safe.test", tier: .safe, risky: true, onConfirm: { _ in }, onCancel: {})
        XCTAssertEqual(explicitOverride.resolvedTier, .safe)

        // Blocker #6: LindoBoostPill zero-AnyView custom avatarContent slot
        let customBoost = LindoBoostPill(
            item: LindoBoostItem(id: "b1", username: "neo", content: "赞"),
            accessibilityId: "lindo.boost.b1"
        ) {
            LindoIcon("Sparkles", size: 12)
        }
        XCTAssertEqual(customBoost.accessibilityId, "lindo.boost.b1")

        // Blocker #4: LindoPopoverMenu anchorPoint & LindoCommandSearch hideCloseButton/ariaLabel
        let popover = LindoPopoverMenu(
            isPresented: .constant(false),
            items: [LindoMenuItem(id: "copy", label: "复制") {}],
            anchorPoint: CGPoint(x: 120, y: 240),
            accessibilityId: "lindo.popover.context"
        ) {
            Text("Anchor")
        }
        XCTAssertEqual(popover.anchorPoint, CGPoint(x: 120, y: 240))
        XCTAssertEqual(popover.accessibilityId, "lindo.popover.context")

        let search = LindoCommandSearch(
            open: false,
            onDismiss: {},
            query: .constant(""),
            onSubmitSearch: { _, _, _ in },
            hideCloseButton: false,
            ariaLabel: "站内搜索",
            accessibilityId: "lindo.search.panel"
        )
        XCTAssertFalse(search.hideCloseButton)
        XCTAssertEqual(search.ariaLabel, "站内搜索")
        XCTAssertEqual(search.accessibilityId, "lindo.search.panel")

        // Blocker #3: LindoSelectionQuoteBar accessibilityId
        let quoteBar = LindoSelectionQuoteBar(onQuote: {}, onCopy: {}, accessibilityId: "lindo.selection.bar")
        XCTAssertEqual(quoteBar.accessibilityId, "lindo.selection.bar")
    }

    @MainActor
    func testWave1P0Components_Progress_FormatToolbar_Upload_FullScreen_BottomNav_UserLockup() {
        // P0-1: LindoProgressBar clamping & indeterminate semantics
        XCTAssertNil(LindoProgressBar.clampedProgress(nil))
        XCTAssertNil(LindoProgressBar.clampedProgress(.nan))
        XCTAssertNil(LindoProgressBar.clampedProgress(.infinity))
        XCTAssertEqual(LindoProgressBar.clampedProgress(-0.2), 0.0)
        XCTAssertEqual(LindoProgressBar.clampedProgress(0.65), 0.65)
        XCTAssertEqual(LindoProgressBar.clampedProgress(1.8), 1.0)
        for tone in LindoProgressTone.allCases {
            let bar = LindoProgressBar(progress: 0.4, tone: tone, label: "任务", showPercent: true, accessibilityId: "lindo.progress.\(tone.rawValue)")
            XCTAssertEqual(bar.tone, tone)
        }

        // P0-2: LindoFormatToolbar scroll-row & two-row with undo/redo & trailing slot
        let actions = [
            LindoFormatAction(id: "bold", label: "加粗", icon: "Bold", shortcut: "⌘B", row: 1),
            LindoFormatAction(id: "italic", label: "斜体", icon: "Italic", dividerAfter: true, row: 1),
            LindoFormatAction(id: "code", label: "代码", icon: "Code", row: 2),
        ]
        XCTAssertEqual(actions[0], LindoFormatAction(id: "bold", label: "加粗", icon: "Bold", shortcut: "⌘B", row: 1))
        let toolbar = LindoFormatToolbar(
            items: actions,
            layout: .twoRow,
            activeIds: ["bold"],
            canUndo: true,
            onUndo: {},
            canRedo: false,
            onRedo: {},
            accessibilityId: "lindo.formatToolbar.main",
            onAction: { _ in }
        ) {
            LindoButton("预览", variant: .ghost, size: .sm) {}
        }
        XCTAssertEqual(toolbar.layout, .twoRow)
        XCTAssertEqual(toolbar.activeIds, ["bold"])

        // P0-3: LindoUploadStatusBar (LD-212) + Verify-Never-Red needsVerify CTA label
        let verifyUpload = LindoUploadStatusBar(
            status: .needsVerify,
            fileName: "photo.png",
            errorText: "需要完成安全确认",
            count: 3,
            onRetry: {},
            onDismiss: {},
            accessibilityId: "lindo.upload.verify"
        )
        XCTAssertEqual(verifyUpload.resolvedRetryLabel, "去验证")
        XCTAssertEqual(verifyUpload.count, 3)
        let failedUpload = LindoUploadStatusBar(
            status: .failed,
            fileName: "photo.png",
            errorText: "上传超时",
            onRetry: {},
            onDismiss: {}
        )
        XCTAssertEqual(failedUpload.resolvedRetryLabel, "重试")
        let uploadingBar = LindoUploadStatusBar(status: .uploading, fileName: "demo.jpg", progress: 0.72, onCancel: {}) {
            LindoIcon("Image", size: 16)
        }
        XCTAssertEqual(uploadingBar.progress, 0.72)

        // P0-4: LindoFullScreenPage with topBarTrailing + footer + imePadding
        let page = LindoFullScreenPage(
            title: "话题详情",
            subtitle: "32 条回复",
            onBack: {},
            imePadding: true,
            accessibilityId: "lindo.page.topic",
            topBarTrailing: { LindoIconButton(iconName: "MoreHoriz", label: "更多") {} },
            footer: { LindoButton("发送", variant: .primary) {} },
            content: { Text("正文") }
        )
        XCTAssertEqual(page.title, "话题详情")
        XCTAssertTrue(page.imePadding)

        // P0-5: LindoBottomNavBar 5-destination cap, centerAction & lightweightFlat
        let sevenTabs = (1...7).map { idx in
            LindoBottomNavItem(key: "t\(idx)", label: "Tab \(idx)", icon: "Home", badgeCount: idx == 1 ? 120 : 0, badgeDot: idx == 2)
        }
        let navBar = LindoBottomNavBar(
            items: sevenTabs,
            activeKey: "t1",
            centerAction: LindoBottomNavCenterAction(label: "发布", icon: "Plus", onAction: {}),
            lightweightFlat: true,
            accessibilityId: "lindo.bottomNav.main",
            onSelect: { _ in }
        )
        XCTAssertEqual(navBar.visibleItems.count, 5, "LindoBottomNavBar must cap destinations to at most 5")
        XCTAssertTrue(navBar.lightweightFlat)
        XCTAssertEqual(
            LindoBottomNavBar.accessibilitySummary(for: LindoBottomNavItem(key: "msg", label: "消息", icon: "Bell", badgeCount: 12)),
            "消息，12 条未读"
        )
        XCTAssertEqual(
            LindoBottomNavBar.accessibilitySummary(for: LindoBottomNavItem(key: "me", label: "我的", icon: "User", badgeDot: true)),
            "我的，有未读消息"
        )
        XCTAssertEqual(
            LindoBottomNavBar.accessibilitySummary(for: LindoBottomNavItem(key: "home", label: "首页", icon: "Home")),
            "首页"
        )

        // P0-6: LindoUserIdentityLockup (LD-222) handle normalization & variants
        XCTAssertEqual(LindoUserIdentityLockup<EmptyView, EmptyView>.normalizedHandle("@@Cornfield68420"), "@Cornfield68420")
        XCTAssertEqual(LindoUserIdentityLockup<EmptyView, EmptyView>.normalizedHandle("  lucas  "), "@lucas")
        XCTAssertEqual(LindoUserIdentityLockup<EmptyView, EmptyView>.normalizedHandle("   "), "")
        for variant in LindoUserLockupVariant.allCases {
            let lockup = LindoUserIdentityLockup(
                displayName: "Cornfield",
                username: "@Cornfield68420",
                trustLevel: 3,
                titleTag: "种子用户",
                variant: variant,
                copyableHandle: true,
                accessibilityId: "lindo.userLockup.\(variant.rawValue)",
                actions: { LindoButton("私信", variant: .tonal, size: .sm) {} }
            )
            XCTAssertEqual(lockup.variant, variant)
        }
    }

    @MainActor
    func testWave1ExistingUpgrades_All25ContractRows() {
        // #1 LD-LIGHTBOX multi-image gallery + actions + retry
        let imgs = [
            LindoLightboxImage(src: "https://example.com/1.png", alt: "图1", caption: "第一张"),
            LindoLightboxImage(src: "https://example.com/2.png", alt: "图2", caption: "第二张"),
        ]
        XCTAssertEqual(imgs[0].id, "https://example.com/1.png")
        let gallery = LindoImageLightbox(
            open: false,
            onDismiss: {},
            images: imgs,
            initialIndex: 1,
            onIndexChange: { _ in },
            failed: false,
            onRetry: {},
            accessibilityId: "lindo.lightbox.gallery",
            actions: { LindoIconButton(iconName: "Download", label: "保存", tone: .onDark) {} }
        )
        XCTAssertEqual(gallery.images.count, 2)
        XCTAssertEqual(gallery.initialIndex, 1)

        // #2 LD-CONTENT-BLOCK spoiler, onebox, 6 callout tones, wrapToggle, controlled expanded, trailing
        XCTAssertEqual(LindoCalloutTone.allCases.count, 6)
        let callout = LindoContentBlock(kind: .callout, title: "提示", calloutTone: .tip, trailing: { LindoBadge(tone: .success, text: "TIP") }) {
            Text("内容")
        }
        XCTAssertEqual(callout.calloutTone, .tip)
        let spoiler = LindoContentBlock(kind: .spoiler, title: "剧透", revealed: false, onRevealedChange: { _ in }) { Text("结局") }
        XCTAssertEqual(spoiler.kind, .spoiler)
        let onebox = LindoContentBlock(kind: .onebox, title: "Swift.org", subtitle: "Official site", domain: "swift.org", onClick: {}) { EmptyView() }
        XCTAssertEqual(onebox.domain, "swift.org")
        let codeBlock = LindoContentBlock(kind: .code, language: "swift", copyText: "let a = 1", wrapToggle: true, defaultWrapped: true) { Text("let a = 1") }
        XCTAssertTrue(codeBlock.wrapToggle)
        let controlledSpecial = LindoContentBlock(kind: .special, title: "目录", collapsible: true, expanded: true, onExpandedChange: { _ in }) { Text("正文") }
        XCTAssertEqual(controlledSpecial.expanded, true)

        // #3 LD-REORDER-LIST drag handle + dirty-only reset
        let reorder = LindoReorderableList(
            items: [LindoReorderableItem(id: "1", label: "最新"), LindoReorderableItem(id: "2", label: "热门")],
            showDragHandle: true,
            showResetOnlyWhenDirty: true,
            isDirty: false,
            onReorder: { _ in },
            onReset: {}
        )
        XCTAssertTrue(reorder.showDragHandle)
        XCTAssertTrue(reorder.showResetOnlyWhenDirty)

        // #4 LD-TOAST actionable snackbar + position + pauseOnHover
        let t1 = LindoToastItem(id: "1", message: "已归档", tone: .neutral, actionLabel: "撤销", onAction: {}, secondaryActionLabel: "查看", onSecondaryAction: {}, durationMs: 4000)
        let t2 = LindoToastItem(id: "1", message: "已归档", tone: .neutral, actionLabel: "撤销", secondaryActionLabel: "查看", durationMs: 4000)
        XCTAssertEqual(t1, t2)
        let toastHost = LindoToastHost(toasts: [t1], position: .bottomLeft, pauseOnHover: true)
        XCTAssertEqual(toastHost.position, .bottomLeft)
        let overlayStack = LindoOverlayStack<EmptyView>(slots: [], position: .bottomLeft)
        XCTAssertEqual(overlayStack.position, .bottomLeft)

        // #5 LD-COPY-ACTION dual-format secondaryText
        let copyDual = LindoCopyAction(text: "plain", secondaryText: "**markdown**", secondaryLabel: "复制 Markdown")
        XCTAssertEqual(copyDual.secondaryText, "**markdown**")

        // #6 & #7 LD-MODAL & LD-CONFIRM
        let modal = LindoModalShell(
            open: false,
            onDismiss: {},
            title: "编辑器",
            iconName: "ShieldCheck",
            iconTint: LindoTokens.resolvePalette(isDark: true).semantic.success,
            padding: .none,
            busy: true,
            expandable: true,
            expanded: false,
            onExpandedChange: { _ in },
            headerActions: { EmptyView() },
            footerLeading: { EmptyView() },
            footer: { LindoButton("保存", variant: .primary) {} },
            dirtyGuardBanner: { LindoStatusBanner(kind: .warning, title: "有未保存更改", variant: .inline) },
            content: { Text("内容") }
        )
        XCTAssertNotNil(modal.iconTint)
        XCTAssertEqual(modal.padding, .none)
        XCTAssertTrue(modal.busy)
        XCTAssertTrue(modal.expandable)

        let confirm = LindoConfirmDialog(
            open: false,
            onDismiss: {},
            onConfirm: {},
            title: "离开编辑",
            alternateLabel: "放弃更改",
            onAlternate: {},
            errorText: "保存失败，请重试",
            titleAction: { LindoIconButton(iconName: "InfoCircle", label: "说明") {} },
            extraContent: { EmptyView() }
        )
        XCTAssertEqual(confirm.alternateLabel, "放弃更改")
        XCTAssertEqual(confirm.errorText, "保存失败，请重试")

        // #8 LD-SEGMENT grid + wrap + optionVisual
        let seg = LindoSegmentedControl(
            options: [
                LindoSegmentOption(value: "1", label: "标准", symbolText: "Aa"),
                LindoSegmentOption(value: "2", label: "大号", badgeText: "推荐"),
            ],
            selected: .constant("1"),
            layout: .grid,
            columns: 2,
            wrap: true
        ) { opt, _ in
            Text(opt.symbolText ?? "")
        }
        XCTAssertEqual(seg.layout, .grid)
        XCTAssertTrue(seg.wrap)

        // #9 LD-DATE time + range + day stepper
        XCTAssertEqual(LindoDatePicker.shiftIsoDate("2026-12-25", byDays: 1), "2026-12-26")
        XCTAssertEqual(LindoDatePicker.shiftIsoDate("2026-12-25", byDays: -1), "2026-12-24")
        let rangePicker = LindoDatePicker(
            valueIso: .constant("2026-12-01"),
            includeTime: true,
            timeValue: .constant("09:30"),
            mode: .range,
            endValueIso: .constant("2026-12-25"),
            showDayStepper: true
        )
        XCTAssertEqual(rangePicker.mode, .range)
        XCTAssertTrue(rangePicker.includeTime)
        XCTAssertTrue(rangePicker.showDayStepper)

        // #10 LD-SLIDER ticks + edge labels + previewContent
        let slider = LindoDiscreteSlider(
            steps: [LindoDiscreteStep(value: 0.88, label: "小"), LindoDiscreteStep(value: 1.28, label: "大")],
            value: 1.0,
            showTicks: true,
            startLabel: "A-",
            endLabel: "A+",
            onCommit: { _ in }
        ) { liveScale in
            Text("预览字号 \(liveScale)")
        }
        XCTAssertTrue(slider.showTicks)
        XCTAssertEqual(slider.startLabel, "A-")
        XCTAssertEqual(slider.endLabel, "A+")

        // #11, #12, #13 Setting rows
        let expandRow = LindoExpandableSettingRow("外观", expanded: true, onExpandedChange: { _ in }) { Text("Body") }
        XCTAssertEqual(expandRow.expanded, true)
        let switchRow = LindoSwitchSettingRow("实验功能", isOn: .constant(true), inlineStatusNote: "已启用")
        XCTAssertEqual(switchRow.inlineStatusNote, "已启用")
        let actionRow = LindoSettingActionRow("检查更新", value: "v1.2.0", badgeText: "BETA", dot: true, highlightValue: true)
        XCTAssertEqual(actionRow.badgeText, "BETA")
        XCTAssertTrue(actionRow.dot)
        XCTAssertTrue(actionRow.highlightValue)

        // #14 & #15 LD-TABS & LD-SPLIT
        let tabs = LindoTabs(
            items: [LindoTabItem(value: "a", label: "最新", iconName: "Home", badge: "9", iconOnly: false)],
            selected: .constant("a"),
            badgeStyle: .pill,
            reserveBadgeWidth: true,
            showOverflowFade: true,
            ariaLabel: "主题列表",
            leading: { LindoIcon("Compass", size: 14) },
            trailing: { LindoIcon("Sliders", size: 14) }
        )
        XCTAssertEqual(tabs.badgeStyle, .pill)
        XCTAssertTrue(tabs.reserveBadgeWidth)
        XCTAssertEqual(tabs.ariaLabel, "主题列表")

        let split = LindoSplitPane(
            listWidth: 320,
            resizable: true,
            minListWidth: 260,
            maxListWidth: 520,
            defaultListWidth: 340,
            listCollapsed: false,
            list: { Text("List") },
            detail: { Text("Detail") }
        )
        XCTAssertTrue(split.resizable)

        // #16 LD-LOAD-FAILURE inline + dual action
        let inlineFail = LindoLoadFailure(
            title: "列表加载失败",
            onRetry: {},
            secondaryActionLabel: "切换线路",
            onSecondaryAction: {},
            variant: .inline
        )
        XCTAssertEqual(inlineFail.variant, .inline)
        XCTAssertEqual(inlineFail.secondaryActionLabel, "切换线路")

        // #17 & #18 LD-FLOOR-BAR & LD-TOPIC-ROW
        let floorBar = LindoFloorActionBar(
            likeCount: 5,
            liked: true,
            reactions: [LindoFloorReaction(emoji: "👍", count: 2, active: true)],
            onOpenReactionPicker: {},
            size: .compact,
            extraActions: { LindoIconButton(iconName: "Share", label: "分享") {} }
        )
        XCTAssertEqual(floorBar.size, .compact)

        let topicRow = LindoTopicRow(
            title: "已读帖子标题",
            category: "开发调优",
            tags: ["Swift"],
            readDimmed: true,
            bookmarked: true,
            watchingLevel: .watching,
            onSelectCategory: {},
            onSelectTag: { _ in },
            statusSlot: { LindoBadge(tone: .info, text: "精华") }
        )
        XCTAssertTrue(topicRow.readDimmed)
        XCTAssertTrue(topicRow.bookmarked)
        XCTAssertEqual(topicRow.watchingLevel, .watching)

        // #19 LD-TEXTAREA onQuickSubmit
        let textArea = LindoTextArea(value: .constant("draft"), onQuickSubmit: { _ in })
        XCTAssertNotNil(textArea.onQuickSubmit)

        // #20 LD-METRIC-STRIP wrap-grid & scroll
        let metrics = (1...6).map { LindoMetricItem(id: "\($0)", label: "指标\($0)", value: "\($0 * 10)") }
        let wrapStrip = LindoMetricStrip(items: metrics, layout: .wrapGrid, columns: 3)
        XCTAssertEqual(wrapStrip.layout, .wrapGrid)
        let scrollStrip = LindoMetricStrip(items: metrics, layout: .scroll)
        XCTAssertEqual(scrollStrip.layout, .scroll)

        // #21 LD-BADGE 99+ & merged a11y + LD-CHIP dotColor
        XCTAssertEqual(LindoBadge.formattedCount(120), "99+")
        XCTAssertEqual(LindoBadge.formattedCount(42), "42")
        XCTAssertEqual(LindoBadge(kind: .count, count: 120).mergedAccessibilityLabel, "120 条未读")
        XCTAssertEqual(LindoBadge(kind: .trustLevel, level: 3).mergedAccessibilityLabel, "信任等级 Lv.3")
        XCTAssertEqual(LindoBadge(kind: .dot).mergedAccessibilityLabel, "未读")
        let dotChip = LindoChip("开发调优", dotColor: LindoBrandTheme.geekBlue.swatch)
        XCTAssertNotNil(dotChip.dotColor)

        // #22 LD-SECTION compact density
        let compactHeader = LindoSectionHeader("账号与安全", density: .compact)
        XCTAssertEqual(compactHeader.density, .compact)

        // #23 & #24 LD-STATUS-BANNER action slot & LD-EMPTY illustration slot
        let customBanner = LindoStatusBanner(kind: .verify, title: "安全确认") {
            LindoButton("立即处理", variant: .tonal, size: .sm) {}
        }
        XCTAssertEqual(customBanner.kind, .verify)
        let customEmpty = LindoEmptyState("暂无消息", description: "去广场逛逛吧") {
            LindoBrandMark(size: 36)
        }
        XCTAssertEqual(customEmpty.title, "暂无消息")

        // #25 LD-APP-ICON-TILE dual-layer + respectHideMascot + systemDark
        let iconTile = LindoAppIconTile(
            label: "自定义",
            baseImageUrl: "https://example.com/base.png",
            expressionImageUrl: "https://example.com/expr.png",
            respectHideMascot: true,
            systemDark: true,
            selected: true
        )
        XCTAssertTrue(iconTile.respectHideMascot)
        XCTAssertEqual(iconTile.systemDark, true)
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

    @MainActor
    func testLoadingMotionControlsAndThemeLinkedPageLoader() {
        // 1. SSOT motion durations match foundation.tokens.json
        XCTAssertEqual(LindoTokens.motionSpinnerSeconds, 0.72, accuracy: 0.001)
        XCTAssertEqual(LindoTokens.motionRefreshSpinSeconds, 0.76, accuracy: 0.001)
        XCTAssertEqual(LindoTokens.motionSkeletonPulseSeconds, 0.90, accuracy: 0.001)
        XCTAssertEqual(LindoTokens.motionBrandPulseSeconds, 1.40, accuracy: 0.001)

        // 2. Global loading defaults on LindoComponentDefaults
        let defaultCfg = LindoComponentDefaults()
        XCTAssertTrue(defaultCfg.loadingAnimated)
        XCTAssertEqual(defaultCfg.pageLoaderVariant, .brand)
        XCTAssertEqual(defaultCfg.brandVariant, .auto)

        let customCfg = LindoComponentDefaults(
            loadingAnimated: false,
            pageLoaderVariant: .spinner,
            brandVariant: .obsidianGold
        )
        XCTAssertFalse(customCfg.loadingAnimated)
        XCTAssertEqual(customCfg.pageLoaderVariant, .spinner)
        XCTAssertEqual(customCfg.brandVariant, .obsidianGold)
        XCTAssertNotEqual(defaultCfg, customCfg)

        // 3. Per-component animated overrides + custom refresh icon + theme-linked LindoPageLoader variants & custom indicator
        let seasonalPack = LindoThemePack(
            id: "winter_loader_pack",
            label: "冬夜加载",
            extensions: [
                "loadingVariant": "brand",
                "loadingIcon": "Sparkles",
            ]
        )
        LindoThemePackRegistry.register(seasonalPack)
        let state = LindoThemeState(isDark: true, themePackId: "winter_loader_pack", defaults: customCfg)
        XCTAssertEqual(state.extensions["loadingVariant"], "brand")
        XCTAssertEqual(state.extensions["loadingIcon"], "Sparkles")
        XCTAssertFalse(state.defaults.loadingAnimated)

        let staticSpinner = LindoSpinner(size: 18, animated: false)
        XCTAssertEqual(staticSpinner.animated, false)
        let staticSkeleton = LindoSkeleton(height: 14, width: 120, animated: false)
        XCTAssertEqual(staticSkeleton.animated, false)
        let customRefresh = LindoRefreshButton(refreshing: true, animated: false, iconName: "Sparkles") {}
        XCTAssertEqual(customRefresh.animated, false)
        XCTAssertEqual(customRefresh.iconName, "Sparkles")
        let staticFooter = LindoLoadStateFooter(state: .loading, animated: false)
        XCTAssertEqual(staticFooter.animated, false)

        let brandLoader = LindoPageLoader(
            label: "正在进入社区…",
            variant: .brand,
            loadingStyle: .emberSnow,
            brandVariant: .amberDawn,
            animated: true,
            accessibilityId: "page-loader"
        )
        XCTAssertEqual(brandLoader.variant, .brand)
        XCTAssertEqual(brandLoader.loadingStyle, .emberSnow)
        XCTAssertEqual(brandLoader.brandVariant, .amberDawn)
        XCTAssertEqual(brandLoader.accessibilityId, "page-loader")
        XCTAssertEqual(LindoPageLoaderStyle.parse(LindoThemePackRegistry.find(id: "warm_paper")?.extensions["loadingStyle"]), .inkPulse)
        XCTAssertEqual(LindoPageLoaderStyle.parse(LindoThemePackRegistry.find(id: "oled_midnight")?.extensions["loadingStyle"]), .hairlineOrbit)
        XCTAssertEqual(LindoPageLoaderStyle.parse(LindoThemePackRegistry.find(id: "winter_hearth")?.extensions["loadingStyle"]), .emberSnow)
        XCTAssertEqual(LindoPageLoaderStyle.parse("lantern-glow"), .lanternGlow)
        XCTAssertNil(LindoPageLoaderStyle.parse("auto"))
        let spinnerLoader = LindoPageLoader(label: "刷新中…", variant: .spinner, animated: false, compact: true)
        XCTAssertEqual(spinnerLoader.variant, .spinner)
        XCTAssertTrue(spinnerLoader.compact)
        let customLoader = LindoPageLoader(label: "节日加载") {
            LindoIcon("Sparkles", size: 22)
        }
        XCTAssertNotNil(customLoader)
    }
}
