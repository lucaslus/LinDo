// Lindo UI iOS / macOS SwiftUI — L5 Patterns: LindoContentBlock & LindoSelectionQuoteBar (1:1 parity with Android Compose)
import SwiftUI

public enum LindoContentBlockKind: String, Sendable, Hashable {
    case quote, callout, code, special
}

/// LD-CONTENT-BLOCK: Unified reading content blocks (`quote` / `callout` / `code` / `special` + optional `<details>` collapsible).
public struct LindoContentBlock<Content: View>: View {
    @Environment(\.lindoTheme) private var theme
    @State private var collapsed: Bool

    public let kind: LindoContentBlockKind
    public let title: String?
    public let subtitle: String?
    public let iconName: String?
    public let language: String?
    public let copyText: String?
    public let collapsible: Bool
    private let content: Content

    public init(
        kind: LindoContentBlockKind,
        title: String? = nil,
        subtitle: String? = nil,
        iconName: String? = nil,
        language: String? = nil,
        copyText: String? = nil,
        collapsible: Bool = false,
        defaultCollapsed: Bool = false,
        @ViewBuilder content: () -> Content
    ) {
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.iconName = iconName
        self.language = language
        self.copyText = copyText
        self.collapsible = collapsible
        self._collapsed = State(initialValue: defaultCollapsed)
        self.content = content()
    }

    public var body: some View {
        let p = theme.palette
        let r = p.radius(.sm)

        switch kind {
        case .quote, .callout:
            let railColor = kind == .callout ? p.accent : p.surface.inkTertiary
            HStack(spacing: 0) {
                Rectangle()
                    .fill(railColor)
                    .frame(width: 2.5)
                VStack(alignment: .leading, spacing: 4) {
                    if let title, !title.isEmpty {
                        HStack(spacing: 6) {
                            if let iconName {
                                LindoIcon(iconName, size: 14, color: p.accent)
                            }
                            Text(title)
                                .font(theme.metaFont(12.5, weight: .semibold))
                                .foregroundStyle(p.surface.inkPrimary)
                        }
                    }
                    content
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 12)
                .padding(.trailing, 12)
                .padding(.vertical, 10)
            }
            .background(p.surface.subtleSurface)
            .clipShape(RoundedRectangle(cornerRadius: p.isLightweight ? 0 : 8, style: .continuous))

        case .code:
            let showHeader = !(language?.isEmpty ?? true) || !(copyText?.isEmpty ?? true) || !(title?.isEmpty ?? true)
            VStack(alignment: .leading, spacing: 0) {
                if showHeader {
                    HStack {
                        Text((title ?? language ?? "code").uppercased())
                            .font(theme.metaFont(11.5, design: .monospaced))
                            .foregroundStyle(p.surface.inkTertiary)
                        Spacer()
                        if let copyText, !copyText.isEmpty {
                            LindoCopyAction(text: copyText, variant: .button)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    LindoDivider(soft: true)
                }
                ScrollView(.horizontal, showsIndicators: true) {
                    content
                        .padding(12)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(p.surface.codeBg, in: RoundedRectangle(cornerRadius: r, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
            }

        case .special:
            if collapsible {
                VStack(alignment: .leading, spacing: 0) {
                    Button(action: { collapsed.toggle() }) {
                        HStack(spacing: 8) {
                            LindoIcon(collapsed ? "ChevronRight" : "ChevronDown", size: 14, color: p.surface.inkTertiary)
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
                        .padding(.horizontal, 14)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if !collapsed {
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
}

/// LD-SELECTION-BAR: Theme-adaptive selection quote pill — uses semantic `elevatedSurface`, NEVER hardcoded dark hex.
public struct LindoSelectionQuoteBar: View {
    @Environment(\.lindoTheme) private var theme

    public let onQuote: () -> Void
    public let onCopy: (() -> Void)?
    public let quoteLabel: String
    public let copyLabel: String

    public init(
        onQuote: @escaping () -> Void,
        onCopy: (() -> Void)? = nil,
        quoteLabel: String = "引用回复",
        copyLabel: String = "复制"
    ) {
        self.onQuote = onQuote
        self.onCopy = onCopy
        self.quoteLabel = quoteLabel
        self.copyLabel = copyLabel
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
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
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
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(p.surface.elevatedSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
        }
    }
}
