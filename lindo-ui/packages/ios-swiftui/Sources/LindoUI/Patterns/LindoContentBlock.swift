// Lindo UI iOS / macOS SwiftUI — L5 Patterns: LindoContentBlock & LindoSelectionQuoteBar (1:1 parity with Android Compose)
import SwiftUI

/// Block presentation kind for `LindoContentBlock`.
public enum LindoContentBlockKind: String, Sendable, Equatable, Hashable, CaseIterable {
    case quote
    case callout
    case code
    case special
    case spoiler
    case onebox
}

/// Six semantic callout tones for `LindoContentBlock(kind: .callout)`.
public enum LindoCalloutTone: String, Sendable, Equatable, Hashable, CaseIterable {
    case note
    case tip
    case success
    case warning
    case danger
    case example
}

/// LD-CONTENT-BLOCK: Unified reading content blocks (`quote` / `callout` with 6 tones / `code` with line-wrap toggle /
/// `special` with controlled or uncontrolled `<details>` collapsible / `spoiler` click-to-reveal / `onebox` link card)
/// plus optional zero-`AnyView` `trailing` slot.
public struct LindoContentBlock<Trailing: View, Content: View>: View {
    @Environment(\.lindoTheme) private var theme
    @State private var collapsed: Bool
    @State private var wrapped: Bool
    @State private var innerRevealed: Bool

    public let kind: LindoContentBlockKind
    public let title: String?
    public let subtitle: String?
    public let iconName: String?
    public let language: String?
    public let copyText: String?
    public let calloutTone: LindoCalloutTone
    public let wrapToggle: Bool
    public let defaultWrapped: Bool
    public let collapsible: Bool
    public let expanded: Bool?
    public let onExpandedChange: ((Bool) -> Void)?
    public let revealed: Bool?
    public let onRevealedChange: ((Bool) -> Void)?
    public let domain: String?
    public let thumbnailUrl: String?
    public let onClick: (() -> Void)?
    public let accessibilityId: String?
    private let hasTrailing: Bool
    private let trailing: Trailing
    private let content: Content

    /// Creates a reading content block with a custom `trailing` slot.
    public init(
        kind: LindoContentBlockKind,
        title: String? = nil,
        subtitle: String? = nil,
        iconName: String? = nil,
        language: String? = nil,
        copyText: String? = nil,
        calloutTone: LindoCalloutTone = .note,
        wrapToggle: Bool = false,
        defaultWrapped: Bool = false,
        collapsible: Bool = false,
        defaultCollapsed: Bool = false,
        expanded: Bool? = nil,
        onExpandedChange: ((Bool) -> Void)? = nil,
        revealed: Bool? = nil,
        onRevealedChange: ((Bool) -> Void)? = nil,
        domain: String? = nil,
        thumbnailUrl: String? = nil,
        onClick: (() -> Void)? = nil,
        accessibilityId: String? = nil,
        @ViewBuilder trailing: () -> Trailing,
        @ViewBuilder content: () -> Content
    ) {
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.iconName = iconName
        self.language = language
        self.copyText = copyText
        self.calloutTone = calloutTone
        self.wrapToggle = wrapToggle
        self.defaultWrapped = defaultWrapped
        self.collapsible = collapsible
        self._collapsed = State(initialValue: expanded.map { !$0 } ?? defaultCollapsed)
        self._wrapped = State(initialValue: defaultWrapped)
        self._innerRevealed = State(initialValue: revealed ?? false)
        self.expanded = expanded
        self.onExpandedChange = onExpandedChange
        self.revealed = revealed
        self.onRevealedChange = onRevealedChange
        self.domain = domain
        self.thumbnailUrl = thumbnailUrl
        self.onClick = onClick
        self.accessibilityId = accessibilityId
        self.hasTrailing = Trailing.self != EmptyView.self
        self.trailing = trailing()
        self.content = content()
    }

    /// Creates a reading content block without a trailing slot.
    public init(
        kind: LindoContentBlockKind,
        title: String? = nil,
        subtitle: String? = nil,
        iconName: String? = nil,
        language: String? = nil,
        copyText: String? = nil,
        calloutTone: LindoCalloutTone = .note,
        wrapToggle: Bool = false,
        defaultWrapped: Bool = false,
        collapsible: Bool = false,
        defaultCollapsed: Bool = false,
        expanded: Bool? = nil,
        onExpandedChange: ((Bool) -> Void)? = nil,
        revealed: Bool? = nil,
        onRevealedChange: ((Bool) -> Void)? = nil,
        domain: String? = nil,
        thumbnailUrl: String? = nil,
        onClick: (() -> Void)? = nil,
        accessibilityId: String? = nil,
        @ViewBuilder content: () -> Content
    ) where Trailing == EmptyView {
        self.init(
            kind: kind,
            title: title,
            subtitle: subtitle,
            iconName: iconName,
            language: language,
            copyText: copyText,
            calloutTone: calloutTone,
            wrapToggle: wrapToggle,
            defaultWrapped: defaultWrapped,
            collapsible: collapsible,
            defaultCollapsed: defaultCollapsed,
            expanded: expanded,
            onExpandedChange: onExpandedChange,
            revealed: revealed,
            onRevealedChange: onRevealedChange,
            domain: domain,
            thumbnailUrl: thumbnailUrl,
            onClick: onClick,
            accessibilityId: accessibilityId,
            trailing: { EmptyView() },
            content: content
        )
    }

    private func calloutColors() -> (rail: Color, bg: Color, titleFg: Color, defaultIcon: String) {
        let p = theme.palette
        switch calloutTone {
        case .note:
            return (p.semantic.info, p.semantic.infoBg, p.semantic.info, "InfoCircle")
        case .tip:
            return (p.semantic.success, p.semantic.successBg, p.semantic.success, "Sparkles")
        case .success:
            return (p.semantic.successRail, p.semantic.successBg, p.semantic.success, "CheckCircle")
        case .warning:
            return (p.semantic.warning, p.semantic.warningBg, p.semantic.warning, "AlertTriangle")
        case .danger:
            return (p.semantic.danger, p.semantic.dangerBg, p.semantic.danger, "AlertTriangle")
        case .example:
            return (p.accent, p.activeChipBg, p.activeChipFg, "BookOpen")
        }
    }

    private var isExpanded: Bool {
        expanded ?? !collapsed
    }

    private var isRevealed: Bool {
        revealed ?? innerRevealed
    }

    private func toggleExpanded() {
        let next = !isExpanded
        if expanded == nil {
            collapsed = !next
        }
        onExpandedChange?(next)
    }

    private func toggleRevealed() {
        let next = !isRevealed
        if revealed == nil {
            innerRevealed = next
        }
        onRevealedChange?(next)
    }

    public var body: some View {
        let p = theme.palette
        let r = p.radius(.sm)

        Group {
            switch kind {
            case .quote:
                HStack(spacing: 0) {
                    Rectangle()
                        .fill(p.surface.inkTertiary)
                        .frame(width: 2.5)
                    VStack(alignment: .leading, spacing: 4) {
                        if !(title?.isEmpty ?? true) || hasTrailing {
                            HStack(spacing: 6) {
                                if let iconName {
                                    LindoIcon(iconName, size: 14, color: p.accent)
                                }
                                if let title, !title.isEmpty {
                                    Text(title)
                                        .font(theme.metaFont(12.5, weight: .semibold))
                                        .foregroundStyle(p.surface.inkPrimary)
                                }
                                Spacer(minLength: 0)
                                if hasTrailing { trailing }
                            }
                        }
                        content
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }
                .background(p.surface.subtleSurface)
                .clipShape(RoundedRectangle(cornerRadius: p.isLightweight ? 0 : 8, style: .continuous))

            case .callout:
                let c = calloutColors()
                HStack(spacing: 0) {
                    Rectangle()
                        .fill(c.rail)
                        .frame(width: 3)
                    VStack(alignment: .leading, spacing: 6) {
                        if !(title?.isEmpty ?? true) || hasTrailing {
                            HStack(spacing: 6) {
                                LindoIcon(iconName ?? c.defaultIcon, size: 14, color: c.titleFg)
                                if let title, !title.isEmpty {
                                    Text(title)
                                        .font(theme.metaFont(12.5, weight: .semibold))
                                        .foregroundStyle(c.titleFg)
                                }
                                Spacer(minLength: 0)
                                if hasTrailing { trailing }
                            }
                        }
                        content
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }
                .background(c.bg)
                .clipShape(RoundedRectangle(cornerRadius: p.isLightweight ? 0 : 8, style: .continuous))

            case .code:
                let showHeader = !(language?.isEmpty ?? true) || !(copyText?.isEmpty ?? true) || !(title?.isEmpty ?? true) || wrapToggle || hasTrailing
                VStack(alignment: .leading, spacing: 0) {
                    if showHeader {
                        HStack(spacing: 4) {
                            Text((title ?? language ?? "code").uppercased())
                                .font(theme.metaFont(11.5, design: .monospaced))
                                .foregroundStyle(p.surface.inkTertiary)
                            Spacer(minLength: 0)
                            if wrapToggle {
                                LindoButton(
                                    wrapped ? "单行滚动" : "自动换行",
                                    variant: .ghost,
                                    size: .sm,
                                    action: { wrapped.toggle() }
                                )
                            }
                            if let copyText, !copyText.isEmpty {
                                LindoCopyAction(text: copyText, variant: .button)
                            }
                            if hasTrailing { trailing }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        LindoDivider(soft: true)
                    }
                    if wrapped {
                        content
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                    } else {
                        ScrollView(.horizontal, showsIndicators: true) {
                            content
                                .padding(12)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(p.surface.codeBg, in: RoundedRectangle(cornerRadius: r, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: r, style: .continuous)
                        .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
                }

            case .spoiler:
                let shown = isRevealed
                VStack(alignment: .leading, spacing: 6) {
                    Button(action: toggleRevealed) {
                        HStack(spacing: 8) {
                            LindoIcon(shown ? "Eye" : "EyeOff", size: 15, color: p.surface.inkSecondary)
                            Text(shown ? (title ?? "点击隐藏剧透") : (title ?? "剧透内容 · 点击展开"))
                                .font(theme.metaFont(12.5, weight: .medium))
                                .foregroundStyle(p.surface.inkSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(minHeight: LindoTokens.mobileMinHitTarget)
                        .padding(.horizontal, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(shown ? "隐藏剧透内容" : "展开剧透内容")

                    if shown {
                        LindoDivider(soft: true)
                        content
                            .padding(.horizontal, 12)
                            .padding(.bottom, 10)
                    }
                }
                .background(p.surface.subtleSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: r, style: .continuous)
                        .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
                }

            case .onebox:
                let thumbURL = thumbnailUrl.flatMap { $0.isEmpty ? nil : URL(string: $0) }
                let card = HStack(alignment: .top, spacing: 12) {
                    if let thumbURL {
                        AsyncImage(url: thumbURL) { phase in
                            if case .success(let img) = phase {
                                img.resizable().scaledToFill()
                            } else {
                                LindoIcon(iconName ?? "Globe", size: 18, color: p.surface.inkTertiary)
                            }
                        }
                        .frame(width: 56, height: 56)
                        .background(p.surface.tonalPill)
                        .clipShape(RoundedRectangle(cornerRadius: p.radius(.xs), style: .continuous))
                    } else if let iconName {
                        LindoIcon(iconName, size: 16, color: p.accent)
                            .frame(width: 32, height: 32)
                            .background(p.activeChipBg, in: RoundedRectangle(cornerRadius: p.radius(.xs), style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        if let domain, !domain.isEmpty {
                            HStack(spacing: 4) {
                                LindoIcon("ExternalLink", size: 11, color: p.surface.inkTertiary)
                                Text(domain)
                                    .font(theme.metaFont(11.5))
                                    .foregroundStyle(p.surface.inkTertiary)
                                    .lineLimit(1)
                            }
                        }
                        if let title, !title.isEmpty {
                            Text(title)
                                .font(theme.readingFont(14, weight: .semibold))
                                .foregroundStyle(p.surface.inkPrimary)
                                .lineLimit(2)
                        }
                        if let subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(theme.metaFont(12))
                                .foregroundStyle(p.surface.inkSecondary)
                                .lineLimit(2)
                        }
                        content
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if hasTrailing { trailing }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(p.surface.subtleSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: r, style: .continuous)
                        .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
                }

                if let onClick {
                    Button(action: onClick) {
                        card
                            .frame(minHeight: LindoTokens.mobileMinHitTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    card
                }

            case .special:
                if collapsible {
                    let shown = isExpanded
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 4) {
                            Button(action: toggleExpanded) {
                                HStack(spacing: 8) {
                                    LindoIcon(shown ? "ChevronDown" : "ChevronRight", size: 14, color: p.surface.inkTertiary)
                                    if let iconName {
                                        LindoIcon(iconName, size: 15, color: p.accent)
                                    }
                                    Text(title ?? "展开详情")
                                        .font(theme.readingFont(14, weight: .medium))
                                        .foregroundStyle(p.surface.inkPrimary)
                                        .lineLimit(1)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .frame(minHeight: LindoTokens.mobileMinHitTarget)
                                .padding(.leading, 14)
                                .padding(.trailing, hasTrailing ? 4 : 14)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if hasTrailing {
                                trailing
                                    .padding(.trailing, 8)
                            }
                        }

                        if shown {
                            LindoDivider(soft: true)
                            content
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                        }
                    }
                    .background(p.surface.subtleSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: r, style: .continuous)
                            .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
                    }
                } else {
                    HStack(alignment: !(title?.isEmpty ?? true) ? .top : .center, spacing: 12) {
                        if let iconName {
                            LindoIcon(iconName, size: 15, color: p.accent)
                                .frame(width: 28, height: 28)
                                .background(p.activeChipBg, in: RoundedRectangle(cornerRadius: p.radius(.xs), style: .continuous))
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            if let title, !title.isEmpty {
                                Text(title)
                                    .font(theme.readingFont(14, weight: .semibold))
                                    .foregroundStyle(p.surface.inkPrimary)
                            }
                            if let subtitle, !subtitle.isEmpty {
                                Text(subtitle)
                                    .font(theme.metaFont(12))
                                    .foregroundStyle(p.surface.inkTertiary)
                            }
                            content
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if hasTrailing { trailing }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(p.surface.subtleSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: r, style: .continuous)
                            .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
                    }
                }
            }
        }
        .lindoAccessibilityId(accessibilityId)
    }
}

/// LD-SELECTION-BAR: Theme-adaptive selection quote pill — uses semantic `elevatedSurface`, NEVER hardcoded dark hex,
/// enforces `>= 44pt` touch targets on all action buttons.
public struct LindoSelectionQuoteBar: View {
    @Environment(\.lindoTheme) private var theme

    public let onQuote: () -> Void
    public let onCopy: (() -> Void)?
    public let quoteLabel: String
    public let copyLabel: String
    public let accessibilityId: String?

    public init(
        onQuote: @escaping () -> Void,
        onCopy: (() -> Void)? = nil,
        quoteLabel: String = "引用回复",
        copyLabel: String = "复制",
        accessibilityId: String? = nil
    ) {
        self.onQuote = onQuote
        self.onCopy = onCopy
        self.quoteLabel = quoteLabel
        self.copyLabel = copyLabel
        self.accessibilityId = accessibilityId
    }

    public var body: some View {
        let p = theme.palette
        let r = p.radius(.sm)
        HStack(spacing: 4) {
            Button(action: onQuote) {
                HStack(spacing: 5) {
                    LindoIcon("Quote", size: 13, color: p.accent)
                    Text(quoteLabel)
                        .font(theme.metaFont(12, weight: .semibold))
                        .foregroundStyle(p.surface.inkPrimary)
                        .lineLimit(1)
                }
                .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                .padding(.horizontal, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if let onCopy {
                Button(action: onCopy) {
                    HStack(spacing: 5) {
                        LindoIcon("Copy", size: 13, color: p.surface.inkSecondary)
                        Text(copyLabel)
                            .font(theme.metaFont(12))
                            .foregroundStyle(p.surface.inkSecondary)
                            .lineLimit(1)
                    }
                    .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                    .padding(.horizontal, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 6)
        .background(p.surface.elevatedSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
        }
        .lindoAccessibilityId(accessibilityId)
    }
}
