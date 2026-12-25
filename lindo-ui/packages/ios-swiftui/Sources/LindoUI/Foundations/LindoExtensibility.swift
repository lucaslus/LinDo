// Lindo UI iOS / macOS SwiftUI — Runtime Extensibility & Community Visual Resolvers (1:1 parity with Android Compose)
import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

public enum LindoAvatarGlow: String, Sendable, Hashable {
    case none
    case blue
    case gold

    public var color: Color? {
        switch self {
        case .none: return nil
        case .blue: return LindoCommunityTokens.blueGlowColor
        case .gold: return LindoCommunityTokens.goldGlowColor
        }
    }
}

public enum LindoBadgeTier: Int, Sendable, Hashable, CaseIterable {
    case gold = 1
    case silver = 2
    case bronze = 3

    public var label: String {
        switch self {
        case .gold: return "金徽章"
        case .silver: return "银徽章"
        case .bronze: return "铜徽章"
        }
    }

    public var color: Color {
        switch self {
        case .gold: return LindoCommunityTokens.badgeGoldColor
        case .silver: return LindoCommunityTokens.badgeSilverColor
        case .bronze: return LindoCommunityTokens.badgeBronzeColor
        }
    }

    public static func fromId(_ id: Int?) -> LindoBadgeTier {
        switch id {
        case 1: return .gold
        case 2: return .silver
        default: return .bronze
        }
    }
}

public struct LindoCategoryVisual: Sendable, Hashable {
    public let iconName: String
    public let color: Color
    public let restricted: Bool
    public let displayLabel: String

    public init(iconName: String, color: Color, restricted: Bool, displayLabel: String) {
        self.iconName = iconName
        self.color = color
        self.restricted = restricted
        self.displayLabel = displayLabel
    }
}

public struct LindoTagVisual: Sendable, Hashable {
    public let iconName: String
    public let color: Color

    public init(iconName: String, color: Color) {
        self.iconName = iconName
        self.color = color
    }
}

public struct LindoBoostStats: Sendable, Equatable {
    public let visibleLength: Int
    public let emojiCount: Int
    public let maxVisibleLength: Int
    public let maxEmojiCount: Int

    public init(
        visibleLength: Int,
        emojiCount: Int,
        maxVisibleLength: Int = LindoCommunityTokens.boostMaxVisibleLength,
        maxEmojiCount: Int = LindoCommunityTokens.boostMaxEmojiCount
    ) {
        self.visibleLength = visibleLength
        self.emojiCount = emojiCount
        self.maxVisibleLength = maxVisibleLength
        self.maxEmojiCount = maxEmojiCount
    }

    public var canAddEmoji: Bool { emojiCount < maxEmojiCount }
    public var exceedsLength: Bool { visibleLength > maxVisibleLength }
    public var exceedsEmojiLimit: Bool { emojiCount > maxEmojiCount }
    public var canSubmit: Bool { visibleLength > 0 && !exceedsLength && !exceedsEmojiLimit }
}

public enum LindoPageLoaderVariant: String, Sendable, Equatable, Hashable, CaseIterable {
    case auto
    case brand
    case spinner
}

public enum LindoPageLoaderStyle: String, Sendable, Equatable, Hashable, CaseIterable {
    case auto = "auto"
    case amberComet = "amber-comet"
    case inkPulse = "ink-pulse"
    case hairlineOrbit = "hairline-orbit"
    case emberSnow = "ember-snow"
    case lanternGlow = "lantern-glow"

    public static func parse(_ raw: String?) -> LindoPageLoaderStyle? {
        guard let clean = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              clean != "auto" else {
            return nil
        }
        return LindoPageLoaderStyle(rawValue: clean)
    }
}

public struct LindoComponentDefaults: Sendable, Equatable {
    public let avatarAutoSiteRules: Bool
    public let topicRowCompact: Bool
    public let topicRowShowAvatar: Bool
    public let modalCloseOnScrim: Bool
    public let modalCloseOnEscape: Bool
    public let enableThemeTransitions: Bool
    public let loadingAnimated: Bool
    public let pageLoaderVariant: LindoPageLoaderVariant
    public let pageLoaderStyle: LindoPageLoaderStyle
    public let brandVariant: LindoBrandVariant

    public init(
        avatarAutoSiteRules: Bool = true,
        topicRowCompact: Bool = false,
        topicRowShowAvatar: Bool = true,
        modalCloseOnScrim: Bool = true,
        modalCloseOnEscape: Bool = true,
        enableThemeTransitions: Bool = true,
        loadingAnimated: Bool = true,
        pageLoaderVariant: LindoPageLoaderVariant = .brand,
        pageLoaderStyle: LindoPageLoaderStyle = .amberComet,
        brandVariant: LindoBrandVariant = .auto
    ) {
        self.avatarAutoSiteRules = avatarAutoSiteRules
        self.topicRowCompact = topicRowCompact
        self.topicRowShowAvatar = topicRowShowAvatar
        self.modalCloseOnScrim = modalCloseOnScrim
        self.modalCloseOnEscape = modalCloseOnEscape
        self.enableThemeTransitions = enableThemeTransitions
        self.loadingAnimated = loadingAnimated
        self.pageLoaderVariant = pageLoaderVariant
        self.pageLoaderStyle = pageLoaderStyle
        self.brandVariant = brandVariant
    }
}

/// Runtime-extensible ThemePack registry merging compiled SSOT packs + host app custom/seasonal packs.
public final class LindoThemePackRegistry: @unchecked Sendable {
    public static let shared = LindoThemePackRegistry()
    private let lock = NSLock()
    private var runtimeOrder: [String] = []
    private var runtimePacks: [String: LindoThemePack] = [:]

    private init() {}

    public static func register(_ pack: LindoThemePack) {
        shared.lock.lock()
        defer { shared.lock.unlock() }
        if shared.runtimePacks[pack.id] == nil {
            shared.runtimeOrder.append(pack.id)
        }
        shared.runtimePacks[pack.id] = pack
    }

    public static func unregister(id: String) {
        shared.lock.lock()
        defer { shared.lock.unlock() }
        shared.runtimePacks.removeValue(forKey: id)
        shared.runtimeOrder.removeAll { $0 == id }
    }

    public static func clearCustom() {
        shared.lock.lock()
        defer { shared.lock.unlock() }
        shared.runtimePacks.removeAll()
        shared.runtimeOrder.removeAll()
    }

    public static func find(id: String?) -> LindoThemePack? {
        guard let id = id, !id.isEmpty else { return nil }
        shared.lock.lock()
        let custom = shared.runtimePacks[id]
        shared.lock.unlock()
        return custom ?? LindoThemePacks.find(id: id)
    }

    public static func all() -> [LindoThemePack] {
        shared.lock.lock()
        let overrides = shared.runtimePacks
        let order = shared.runtimeOrder
        shared.lock.unlock()

        var seen = Set<String>()
        var result: [LindoThemePack] = []
        for pack in LindoThemePacks.builtIn {
            result.append(overrides[pack.id] ?? pack)
            seen.insert(pack.id)
        }
        for id in order where !seen.contains(id) {
            if let pack = overrides[id] {
                result.append(pack)
            }
        }
        return result
    }
}

/// Runtime-extensible vector icon registry supplementing the 157 built-in Lindo icons.
public final class LindoIconRegistry: @unchecked Sendable {
    public static let shared = LindoIconRegistry()
    private let lock = NSLock()
    private var customIcons: [String: LindoIconVectorSpec] = [:]

    private init() {}

    public static func register(_ spec: LindoIconVectorSpec) {
        shared.lock.lock()
        shared.customIcons[spec.name] = spec
        shared.lock.unlock()
    }

    public static func unregister(name: String) {
        shared.lock.lock()
        shared.customIcons.removeValue(forKey: name)
        shared.lock.unlock()
    }

    public static func clearCustom() {
        shared.lock.lock()
        shared.customIcons.removeAll()
        shared.lock.unlock()
    }

    public static func resolve(name: String) -> LindoIconVectorSpec? {
        shared.lock.lock()
        let custom = shared.customIcons[name]
        shared.lock.unlock()
        return custom ?? LindoIcons.builtinSpec(named: name)
    }

    public static func listNames() -> [String] {
        shared.lock.lock()
        let extra = Array(shared.customIcons.keys)
        shared.lock.unlock()
        var names = LindoIcons.allNames
        for name in extra where !names.contains(name) {
            names.append(name)
        }
        return names
    }
}

/// Runtime-extensible LINUX DO community category & tag visual rules.
public final class LindoCommunityRegistry: @unchecked Sendable {
    public static let shared = LindoCommunityRegistry()
    private let lock = NSLock()
    private var customCategories: [LindoCategoryVisualRule] = []
    private var customTags: [LindoTagVisualRule] = []
    private static var restrictedKeywords: [String] { LindoCommunityTokens.restrictedCategoryKeywords }

    private init() {}

    public static func registerCategories(_ rules: [LindoCategoryVisualRule]) {
        shared.lock.lock()
        defer { shared.lock.unlock() }
        for r in rules {
            shared.customCategories.removeAll { $0.id == r.id }
            shared.customCategories.insert(r, at: 0)
        }
    }

    public static func registerTags(_ rules: [LindoTagVisualRule]) {
        shared.lock.lock()
        defer { shared.lock.unlock() }
        for r in rules {
            shared.customTags.removeAll { $0.id == r.id }
            shared.customTags.insert(r, at: 0)
        }
    }

    public static func clearCustomRules() {
        shared.lock.lock()
        shared.customCategories.removeAll()
        shared.customTags.removeAll()
        shared.lock.unlock()
    }

    private static func hasRestrictedLevelHint(_ raw: String) -> Bool {
        let lower = raw.lowercased()
        guard let range = lower.range(of: "lv") else { return false }
        let rest = lower[range.upperBound...].trimmingCharacters(in: .whitespaces)
        return rest.hasPrefix("1") || rest.hasPrefix("2") || rest.hasPrefix("3")
    }

    public static func resolveCategoryVisual(
        _ categoryName: String,
        fallbackColor: Color? = nil,
        iconKeyOverride: String? = nil,
        restrictedOverride: Bool? = nil
    ) -> LindoCategoryVisual {
        let raw = categoryName.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let displayLabel = parts.isEmpty ? raw : parts.joined(separator: " · ")
        let base = parts.first ?? raw
        let key = iconKeyOverride?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""

        shared.lock.lock()
        let all = shared.customCategories.isEmpty ? LindoCommunityTokens.categories : (shared.customCategories + LindoCommunityTokens.categories)
        shared.lock.unlock()

        let matched = all.first { rule in
            (!key.isEmpty && (rule.iconKey.lowercased() == key || rule.id.lowercased() == key))
                || rule.keywords.contains { base.contains($0) }
        }
        let restricted = restrictedOverride
            ?? ((matched?.restricted == true)
                || hasRestrictedLevelHint(raw)
                || restrictedKeywords.contains { base.contains($0) })

        return LindoCategoryVisual(
            iconName: matched?.iconName ?? LindoCommunityTokens.defaultCategoryIconName,
            color: matched?.color ?? fallbackColor ?? LindoCommunityTokens.defaultCategoryColor,
            restricted: restricted,
            displayLabel: displayLabel
        )
    }

    public static func resolveTagVisual(_ tagName: String) -> LindoTagVisual? {
        var clean = tagName.trimmingCharacters(in: .whitespacesAndNewlines)
        while clean.hasPrefix("#") {
            clean = String(clean.dropFirst()).trimmingCharacters(in: .whitespaces)
        }
        guard !clean.isEmpty else { return nil }
        let lower = clean.lowercased()

        shared.lock.lock()
        let all = shared.customTags.isEmpty ? LindoCommunityTokens.tags : (shared.customTags + LindoCommunityTokens.tags)
        shared.lock.unlock()

        if let exact = all.first(where: { $0.exact.contains(clean) || $0.exactLower.contains(lower) }) {
            return LindoTagVisual(iconName: exact.iconName, color: exact.color)
        }
        if let partial = all.first(where: { rule in rule.contains.contains { clean.contains($0) } }) {
            return LindoTagVisual(iconName: partial.iconName, color: partial.color)
        }
        return nil
    }
}

private func normalizeHandle(_ username: String?) -> String {
    guard var clean = username?.trimmingCharacters(in: .whitespacesAndNewlines) else { return "" }
    if clean.hasPrefix("@") {
        clean = String(clean.dropFirst())
    }
    return clean.trimmingCharacters(in: .whitespaces).lowercased()
}

public func isLindoSquareAvatarUser(_ username: String?) -> Bool {
    let clean = normalizeHandle(username)
    return !clean.isEmpty && LindoCommunityTokens.squareAvatarUsers.contains(clean)
}

public func resolveLindoAvatarGlow(username: String?, primaryGroupName: String? = nil) -> LindoAvatarGlow {
    let clean = normalizeHandle(username)
    if !clean.isEmpty && LindoCommunityTokens.blueGlowUsers.contains(clean) {
        return .blue
    }
    let grp = primaryGroupName?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
    if !grp.isEmpty && LindoCommunityTokens.goldGlowGroups.contains(grp) {
        return .gold
    }
    return .none
}

public func isLindoHolographicTitle(_ title: String?) -> Bool {
    let clean = title?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
    return !clean.isEmpty && LindoCommunityTokens.holographicTitles.contains(clean)
}

private func isEmojiScalar(_ v: UInt32) -> Bool {
    (0x1F300...0x1FAFF).contains(v)
        || (0x2600...0x27BF).contains(v)
        || (0x1F1E6...0x1F1FF).contains(v)
        || v == 0x2764 || v == 0x270B || v == 0x2728
}

/// Counts visible grapheme-like units & emojis (Unicode + Discourse `:shortcode:`) for LINUX DO Boost rules (16 chars / 5 emojis).
public func computeLindoBoostStats(
    _ raw: String,
    maxVisibleLength: Int = LindoCommunityTokens.boostMaxVisibleLength,
    maxEmojiCount: Int = LindoCommunityTokens.boostMaxEmojiCount
) -> LindoBoostStats {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
        return LindoBoostStats(visibleLength: 0, emojiCount: 0, maxVisibleLength: maxVisibleLength, maxEmojiCount: maxEmojiCount)
    }

    var shortcodes = 0
    var replaced = trimmed
    if let regex = try? NSRegularExpression(pattern: ":[a-z0-9_+-]+(?::t[2-6])?:", options: [.caseInsensitive]) {
        let nsRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
        shortcodes = regex.numberOfMatches(in: trimmed, range: nsRange)
        replaced = regex.stringByReplacingMatches(in: trimmed, range: nsRange, withTemplate: "\u{FFFC}")
    }

    var visible = 0
    var unicodeEmojis = 0
    let scalars = Array(replaced.unicodeScalars)
    var i = 0
    while i < scalars.count {
        let v = scalars[i].value
        if v == 0xFE0F || v == 0xFE0E || v == 0x200D {
            i += 1
            if v == 0x200D && i < scalars.count {
                i += 1
            }
            continue
        }
        visible += 1
        if v != 0xFFFC && isEmojiScalar(v) {
            unicodeEmojis += 1
        }
        i += 1
    }

    return LindoBoostStats(
        visibleLength: visible,
        emojiCount: min(999, shortcodes + unicodeEmojis),
        maxVisibleLength: maxVisibleLength,
        maxEmojiCount: maxEmojiCount
    )
}

public struct LindoTopicLinkMatch: Sendable, Equatable {
    public let topicId: Int
    public let postNumber: Int
    public let url: String

    public init(topicId: Int, postNumber: Int, url: String) {
        self.topicId = topicId
        self.postNumber = postNumber
        self.url = url
    }
}

/// Detects a pasted `https://linux.do/t/...` direct topic URL for CommandSearch instant jump.
public func detectLindoTopicLink(_ query: String) -> LindoTopicLinkMatch? {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let lower = trimmed.lowercased()
    guard (lower.hasPrefix("https://linux.do/t/") || lower.hasPrefix("http://linux.do/t/")),
          !trimmed.contains(" ") else {
        return nil
    }
    guard let marker = lower.range(of: "linux.do/t/") else { return nil }
    let after = String(trimmed[marker.upperBound...])
    let clean = after.split(separator: "?").first.map(String.init) ?? after
    let noHash = clean.split(separator: "#").first.map(String.init) ?? clean
    let segments = noHash.split(separator: "/").map(String.init)

    var topicId = -1
    var postNumber = 0
    for seg in segments {
        if let n = Int(seg), n > 0 {
            if topicId < 0 {
                topicId = n
            } else {
                postNumber = n
                break
            }
        }
    }
    guard topicId > 0 else { return nil }
    return LindoTopicLinkMatch(topicId: topicId, postNumber: postNumber, url: trimmed)
}

public enum LindoClipboard {
    public static func copy(_ text: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }
}
