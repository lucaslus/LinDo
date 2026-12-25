// Lindo UI iOS / macOS SwiftUI — L5 Patterns: LindoBoostPill, LindoBoostStrip, LindoBoostComposer (1:1 parity with Android Compose)
import SwiftUI

public struct LindoBoostItem: Identifiable, Sendable, Equatable {
    public let id: String
    public let username: String
    public let content: String
    public let avatarURL: URL?
    public let canDelete: Bool

    public init(id: String, username: String, content: String, avatarURL: URL? = nil, canDelete: Bool = false) {
        self.id = id
        self.username = username
        self.content = content
        self.avatarURL = avatarURL
        self.canDelete = canDelete
    }
}

/// LD-BOOST-PILL: Single LINUX DO floor Boost capsule (16pt avatar or custom `avatarContent` slot + short text
/// + tap to reveal `@username` & semantic danger delete).
public struct LindoBoostPill<AvatarContent: View>: View {
    @Environment(\.lindoTheme) private var theme

    public let item: LindoBoostItem
    public let expanded: Bool
    public let accessibilityId: String?
    public let onToggleExpand: () -> Void
    public let onInspectUser: ((String) -> Void)?
    public let onDelete: ((String) -> Void)?
    private let hasCustomAvatar: Bool
    private let avatarContent: AvatarContent

    /// Creates a Boost capsule with a custom avatar content slot (zero `AnyView`).
    public init(
        item: LindoBoostItem,
        expanded: Bool = false,
        accessibilityId: String? = nil,
        onToggleExpand: @escaping () -> Void = {},
        onInspectUser: ((String) -> Void)? = nil,
        onDelete: ((String) -> Void)? = nil,
        @ViewBuilder avatarContent: () -> AvatarContent
    ) {
        self.item = item
        self.expanded = expanded
        self.accessibilityId = accessibilityId
        self.onToggleExpand = onToggleExpand
        self.onInspectUser = onInspectUser
        self.onDelete = onDelete
        self.hasCustomAvatar = AvatarContent.self != EmptyView.self
        self.avatarContent = avatarContent()
    }

    /// Creates a Boost capsule using the default `LindoAvatar`.
    public init(
        item: LindoBoostItem,
        expanded: Bool = false,
        accessibilityId: String? = nil,
        onToggleExpand: @escaping () -> Void = {},
        onInspectUser: ((String) -> Void)? = nil,
        onDelete: ((String) -> Void)? = nil
    ) where AvatarContent == EmptyView {
        self.init(
            item: item,
            expanded: expanded,
            accessibilityId: accessibilityId,
            onToggleExpand: onToggleExpand,
            onInspectUser: onInspectUser,
            onDelete: onDelete,
            avatarContent: { EmptyView() }
        )
    }

    public var body: some View {
        let p = theme.palette
        HStack(spacing: 5) {
            Button(action: onToggleExpand) {
                HStack(spacing: 5) {
                    if hasCustomAvatar {
                        avatarContent
                            .frame(width: 16, height: 16)
                            .clipShape(Circle())
                    } else {
                        LindoAvatar(
                            name: item.username,
                            username: item.username,
                            autoSiteRules: false,
                            size: 16,
                            imageURL: item.avatarURL
                        )
                    }
                    Text(item.content)
                        .font(theme.metaFont(12))
                        .foregroundStyle(p.surface.inkPrimary)
                        .lineLimit(1)
                }
                .frame(minHeight: LindoTokens.mobileMinHitTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if expanded, let onInspectUser {
                Button(action: { onInspectUser(item.username) }) {
                    Text("@\(item.username)")
                        .font(theme.metaFont(11.5, weight: .medium))
                        .foregroundStyle(p.surface.inkSecondary)
                        .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if item.canDelete, let onDelete {
                Button(action: { onDelete(item.id) }) {
                    HStack(spacing: 2) {
                        LindoIcon("Trash", size: 12, color: p.semantic.danger)
                        if expanded {
                            Text("删除")
                                .font(theme.metaFont(11.5))
                                .foregroundStyle(p.semantic.danger)
                        }
                    }
                    .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("删除短评")
            }
        }
        .padding(.horizontal, 9)
        .background(
            Capsule()
                .fill(p.surface.subtleSurface)
                .frame(height: 32)
        )
        .overlay(
            Capsule()
                .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
                .frame(height: 32)
        )
        .lindoAccessibilityId(accessibilityId)
    }
}

/// Wrapping strip of floor Boost capsules with shared single-expanded coordination.
public struct LindoBoostStrip: View {
    @Environment(\.lindoTheme) private var theme
    @State private var expandedId: String? = nil

    public let items: [LindoBoostItem]
    public let onInspectUser: ((String) -> Void)?
    public let onDelete: ((String) -> Void)?
    public let onAddBoost: (() -> Void)?
    public let addLabel: String

    public init(
        items: [LindoBoostItem],
        onInspectUser: ((String) -> Void)? = nil,
        onDelete: ((String) -> Void)? = nil,
        onAddBoost: (() -> Void)? = nil,
        addLabel: String = "发短评"
    ) {
        self.items = items
        self.onInspectUser = onInspectUser
        self.onDelete = onDelete
        self.onAddBoost = onAddBoost
        self.addLabel = addLabel
    }

    public var body: some View {
        if !items.isEmpty || onAddBoost != nil {
            let p = theme.palette
            LindoFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                ForEach(items) { item in
                    LindoBoostPill(
                        item: item,
                        expanded: expandedId == item.id,
                        onToggleExpand: {
                            expandedId = (expandedId == item.id) ? nil : item.id
                        },
                        onInspectUser: onInspectUser,
                        onDelete: onDelete
                    )
                }
                if let onAddBoost {
                    Button(action: onAddBoost) {
                        HStack(spacing: 4) {
                            LindoIcon("BoostRocket", size: 12.5, color: p.surface.inkTertiary)
                            Text(addLabel)
                                .font(theme.metaFont(11.5))
                                .foregroundStyle(p.surface.inkTertiary)
                        }
                        .frame(minHeight: 28)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .overlay(Capsule().stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth))
                        .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

/// LD-BOOST-COMPOSER: Single-line "小火箭 Boost" inline composer with live `16`-char / `5`-emoji validation & quick-phrase/emoji tray.
public struct LindoBoostComposer: View {
    @Environment(\.lindoTheme) private var theme
    @State private var innerText = ""
    @State private var trayOpen = false

    public let externalText: Binding<String>?
    public let onSubmit: (String) -> Void
    public let onClose: (() -> Void)?
    public let submitting: Bool
    public let placeholder: String
    public let quickEmojis: [String]
    public let quickPhrases: [String]

    public init(
        text: Binding<String>? = nil,
        onSubmit: @escaping (String) -> Void,
        onClose: (() -> Void)? = nil,
        submitting: Bool = false,
        placeholder: String = "发一条短评（最多 16 字）…",
        quickEmojis: [String] = LindoCommunityTokens.boostQuickEmojis,
        quickPhrases: [String] = LindoCommunityTokens.boostQuickPhrases
    ) {
        self.externalText = text
        self.onSubmit = onSubmit
        self.onClose = onClose
        self.submitting = submitting
        self.placeholder = placeholder
        self.quickEmojis = quickEmojis
        self.quickPhrases = quickPhrases
    }

    private var textBinding: Binding<String> {
        externalText ?? $innerText
    }

    private func submitNow(_ raw: String) {
        let stats = computeLindoBoostStats(raw)
        guard stats.canSubmit && !submitting else { return }
        onSubmit(raw.trimmingCharacters(in: .whitespacesAndNewlines))
        if externalText == nil {
            innerText = ""
        }
        trayOpen = false
    }

    public var body: some View {
        let p = theme.palette
        let current = textBinding.wrappedValue
        let stats = computeLindoBoostStats(current)
        let overLimit = stats.exceedsLength || stats.exceedsEmojiLimit
        let canSend = stats.canSubmit && !submitting
        let r = p.radius(.sm)

        VStack(alignment: .leading, spacing: 6) {
            if overLimit {
                Text(
                    stats.exceedsEmojiLimit
                        ? "最多添加 \(stats.maxEmojiCount) 个表情"
                        : "最多输入 \(stats.maxVisibleLength) 个字符"
                )
                .font(theme.metaFont(12, weight: .medium))
                .foregroundStyle(p.semantic.danger)
            }

            HStack(spacing: 4) {
                LindoIconButton(
                    iconName: "Smile",
                    label: trayOpen ? "收起快捷短语与表情" : "展开快捷短语与表情",
                    size: .sm,
                    active: trayOpen
                ) {
                    trayOpen.toggle()
                }

                TextField(
                    "",
                    text: textBinding,
                    prompt: Text(placeholder).foregroundColor(p.surface.inkTertiary)
                )
                .textFieldStyle(.plain)
                .font(theme.readingFont(14))
                .foregroundStyle(p.surface.inkPrimary)
                .tint(p.accent)
                .disabled(submitting)
                .onSubmit { submitNow(current) }

                Text("\(stats.visibleLength)/\(stats.maxVisibleLength)")
                    .font(theme.metaFont(12).monospacedDigit())
                    .foregroundStyle(overLimit ? p.semantic.danger : p.surface.inkTertiary)

                LindoIconButton(
                    iconName: "Send",
                    label: "发送短评",
                    size: .sm,
                    tone: canSend ? .accent : .default,
                    enabled: canSend
                ) {
                    submitNow(current)
                }

                if let onClose {
                    LindoIconButton(iconName: "Close", label: "关闭短评输入", size: .sm, action: onClose)
                }
            }
            .frame(minHeight: LindoTokens.mobileMinHitTarget)
            .padding(.horizontal, 4)
            .background(p.surface.subtleSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .stroke(overLimit ? p.semantic.dangerBorder : p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
            }

            if trayOpen {
                VStack(alignment: .leading, spacing: 8) {
                    LindoFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                        ForEach(quickPhrases, id: \.self) { phrase in
                            LindoChip(phrase, onClick: { submitNow(phrase) })
                        }
                    }
                    LindoFlowLayout(horizontalSpacing: 4, verticalSpacing: 4) {
                        ForEach(quickEmojis, id: \.self) { em in
                            Button(action: {
                                if stats.canAddEmoji {
                                    textBinding.wrappedValue = current + em
                                }
                            }) {
                                Text(em)
                                    .font(theme.readingFont(15))
                                    .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(!stats.canAddEmoji)
                            .opacity(stats.canAddEmoji ? 1.0 : 0.35)
                        }
                    }
                }
                .padding(10)
                .background(p.surface.elevatedSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: r, style: .continuous)
                        .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
                }
            }
        }
    }
}
