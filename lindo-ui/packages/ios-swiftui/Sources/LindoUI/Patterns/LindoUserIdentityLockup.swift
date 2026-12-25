// Lindo UI iOS / macOS SwiftUI — L5 Patterns: LindoUserIdentityLockup (1:1 parity with Android Compose — fixes LD-222)
import SwiftUI

/// Visual density variant for `LindoUserIdentityLockup`.
public enum LindoUserLockupVariant: String, Sendable, Equatable, Hashable, CaseIterable {
    case hero
    case compact
    case inline
}

/// LD-USER-LOCKUP: Unified user identity header lockup (Account, Composer, Profile Hero, Public User Card).
///
/// Direct fix for `LD-222`: lays out `@username`, `Lv.N`, and `titleTag` inside a wrapping `LindoFlowLayout`
/// where `@username` takes priority without single-line truncation crushing the handle.
public struct LindoUserIdentityLockup<AvatarContent: View, Actions: View>: View {
    @Environment(\.lindoTheme) private var theme
    @State private var copiedHandle = false
    @State private var copyResetTask: Task<Void, Never>? = nil

    public let displayName: String
    public let username: String
    public let avatarSrc: String?
    public let avatarFlair: LindoAvatarFlair?
    public let primaryGroupName: String?
    public let trustLevel: Int?
    public let titleTag: String?
    public let merchantGroupTitle: Bool
    public let variant: LindoUserLockupVariant
    public let copyableHandle: Bool
    public let onCopyHandle: ((String) -> Void)?
    public let onClick: (() -> Void)?
    public let accessibilityId: String?

    private let hasCustomAvatar: Bool
    private let hasActions: Bool
    private let avatarContent: AvatarContent
    private let actions: Actions

    /// Creates a user identity lockup with custom avatar and actions slots.
    public init(
        displayName: String,
        username: String,
        avatarSrc: String? = nil,
        avatarFlair: LindoAvatarFlair? = nil,
        primaryGroupName: String? = nil,
        trustLevel: Int? = nil,
        titleTag: String? = nil,
        merchantGroupTitle: Bool = false,
        variant: LindoUserLockupVariant = .compact,
        copyableHandle: Bool = false,
        onCopyHandle: ((String) -> Void)? = nil,
        onClick: (() -> Void)? = nil,
        accessibilityId: String? = nil,
        @ViewBuilder avatarContent: () -> AvatarContent,
        @ViewBuilder actions: () -> Actions
    ) {
        self.displayName = displayName
        self.username = username
        self.avatarSrc = avatarSrc
        self.avatarFlair = avatarFlair
        self.primaryGroupName = primaryGroupName
        self.trustLevel = trustLevel
        self.titleTag = titleTag
        self.merchantGroupTitle = merchantGroupTitle
        self.variant = variant
        self.copyableHandle = copyableHandle
        self.onCopyHandle = onCopyHandle
        self.onClick = onClick
        self.accessibilityId = accessibilityId
        self.hasCustomAvatar = AvatarContent.self != EmptyView.self
        self.hasActions = Actions.self != EmptyView.self
        self.avatarContent = avatarContent()
        self.actions = actions()
    }

    /// Creates a user identity lockup with trailing/bottom action buttons.
    public init(
        displayName: String,
        username: String,
        avatarSrc: String? = nil,
        avatarFlair: LindoAvatarFlair? = nil,
        primaryGroupName: String? = nil,
        trustLevel: Int? = nil,
        titleTag: String? = nil,
        merchantGroupTitle: Bool = false,
        variant: LindoUserLockupVariant = .compact,
        copyableHandle: Bool = false,
        onCopyHandle: ((String) -> Void)? = nil,
        onClick: (() -> Void)? = nil,
        accessibilityId: String? = nil,
        @ViewBuilder actions: () -> Actions
    ) where AvatarContent == EmptyView {
        self.init(
            displayName: displayName,
            username: username,
            avatarSrc: avatarSrc,
            avatarFlair: avatarFlair,
            primaryGroupName: primaryGroupName,
            trustLevel: trustLevel,
            titleTag: titleTag,
            merchantGroupTitle: merchantGroupTitle,
            variant: variant,
            copyableHandle: copyableHandle,
            onCopyHandle: onCopyHandle,
            onClick: onClick,
            accessibilityId: accessibilityId,
            avatarContent: { EmptyView() },
            actions: actions
        )
    }

    /// Creates a user identity lockup with a custom avatar content slot.
    public init(
        displayName: String,
        username: String,
        avatarFlair: LindoAvatarFlair? = nil,
        primaryGroupName: String? = nil,
        trustLevel: Int? = nil,
        titleTag: String? = nil,
        merchantGroupTitle: Bool = false,
        variant: LindoUserLockupVariant = .compact,
        copyableHandle: Bool = false,
        onCopyHandle: ((String) -> Void)? = nil,
        onClick: (() -> Void)? = nil,
        accessibilityId: String? = nil,
        @ViewBuilder avatarContent: () -> AvatarContent
    ) where Actions == EmptyView {
        self.init(
            displayName: displayName,
            username: username,
            avatarSrc: nil,
            avatarFlair: avatarFlair,
            primaryGroupName: primaryGroupName,
            trustLevel: trustLevel,
            titleTag: titleTag,
            merchantGroupTitle: merchantGroupTitle,
            variant: variant,
            copyableHandle: copyableHandle,
            onCopyHandle: onCopyHandle,
            onClick: onClick,
            accessibilityId: accessibilityId,
            avatarContent: avatarContent,
            actions: { EmptyView() }
        )
    }

    /// Creates a standard user identity lockup without custom slots.
    public init(
        displayName: String,
        username: String,
        avatarSrc: String? = nil,
        avatarFlair: LindoAvatarFlair? = nil,
        primaryGroupName: String? = nil,
        trustLevel: Int? = nil,
        titleTag: String? = nil,
        merchantGroupTitle: Bool = false,
        variant: LindoUserLockupVariant = .compact,
        copyableHandle: Bool = false,
        onCopyHandle: ((String) -> Void)? = nil,
        onClick: (() -> Void)? = nil,
        accessibilityId: String? = nil
    ) where AvatarContent == EmptyView, Actions == EmptyView {
        self.init(
            displayName: displayName,
            username: username,
            avatarSrc: avatarSrc,
            avatarFlair: avatarFlair,
            primaryGroupName: primaryGroupName,
            trustLevel: trustLevel,
            titleTag: titleTag,
            merchantGroupTitle: merchantGroupTitle,
            variant: variant,
            copyableHandle: copyableHandle,
            onCopyHandle: onCopyHandle,
            onClick: onClick,
            accessibilityId: accessibilityId,
            avatarContent: { EmptyView() },
            actions: { EmptyView() }
        )
    }

    /// Normalizes raw username into a single-`@` handle (never emits `@@`).
    public static func normalizedHandle(_ raw: String) -> String {
        var clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while clean.hasPrefix("@") {
            clean = String(clean.dropFirst()).trimmingCharacters(in: .whitespaces)
        }
        return clean.isEmpty ? "" : "@\(clean)"
    }

    private var avatarSize: CGFloat {
        switch variant {
        case .hero: return 56
        case .compact: return 44
        case .inline: return 28
        }
    }

    private func triggerCopyHandle(_ handle: String) {
        guard !handle.isEmpty else { return }
        copyResetTask?.cancel()
        LindoClipboard.copy(handle)
        copiedHandle = true
        onCopyHandle?(handle)
        copyResetTask = Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                copiedHandle = false
                copyResetTask = nil
            }
        }
    }

    @ViewBuilder
    private var avatarView: some View {
        let resolvedURL = avatarSrc.flatMap { $0.isEmpty ? nil : URL(string: $0) }
        if hasCustomAvatar {
            LindoAvatar(
                name: displayName.isEmpty ? username : displayName,
                username: username,
                primaryGroupName: primaryGroupName,
                size: avatarSize,
                flair: avatarFlair,
                imageContent: { avatarContent }
            )
        } else {
            LindoAvatar(
                name: displayName.isEmpty ? username : displayName,
                username: username,
                primaryGroupName: primaryGroupName,
                size: avatarSize,
                flair: avatarFlair,
                imageURL: resolvedURL
            )
        }
    }

    @ViewBuilder
    private func handleView(_ handle: String) -> some View {
        let p = theme.palette
        if !handle.isEmpty {
            if copyableHandle {
                Button(action: { triggerCopyHandle(handle) }) {
                    HStack(spacing: 4) {
                        Text(handle)
                            .font(theme.metaFont(variant == .hero ? 13 : 12.5))
                            .foregroundStyle(copiedHandle ? p.accent : p.surface.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        LindoIcon(
                            copiedHandle ? "Check" : "Copy",
                            size: 12,
                            color: copiedHandle ? p.accent : p.surface.inkTertiary
                        )
                    }
                    .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(copiedHandle ? "已复制用户名 \(handle)" : "复制用户名 \(handle)")
                .lindoAccessibilityId("lindo.userLockup.copyHandle")
            } else {
                Text(handle)
                    .font(theme.metaFont(variant == .hero ? 13 : 12.5))
                    .foregroundStyle(p.surface.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private func metadataFlow(_ handle: String) -> some View {
        let hasLevel = (trustLevel ?? -1) >= 0
        let hasTitleTag = !(titleTag?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        if !handle.isEmpty || hasLevel || hasTitleTag {
            LindoFlowLayout(horizontalSpacing: 6, verticalSpacing: 4) {
                handleView(handle)
                if let trustLevel, trustLevel >= 0 {
                    LindoBadge(kind: .trustLevel, level: trustLevel)
                }
                if hasTitleTag, let titleTag {
                    LindoUserTitleTag(titleTag, merchantGroupTitle: merchantGroupTitle)
                }
            }
        }
    }

    public var body: some View {
        let p = theme.palette
        let handle = Self.normalizedHandle(username)
        let resolvedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? handle : displayName
        let nameFont: Font = {
            switch variant {
            case .hero: return theme.readingFont(18, weight: .semibold)
            case .compact: return theme.readingFont(15, weight: .semibold)
            case .inline: return theme.readingFont(14, weight: .medium)
            }
        }()
        let hasNestedInteractive = copyableHandle || hasActions

        let primaryIdentity = HStack(alignment: variant == .inline ? .center : .top, spacing: variant == .inline ? 8 : 12) {
            avatarView
            VStack(alignment: .leading, spacing: variant == .inline ? 2 : 4) {
                Text(resolvedName)
                    .font(nameFont)
                    .foregroundStyle(p.surface.inkPrimary)
                    .lineLimit(variant == .hero ? 2 : 1)

                if !hasNestedInteractive {
                    metadataFlow(handle)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }

        let lockupContent = VStack(alignment: .leading, spacing: variant == .hero ? 10 : 6) {
            if hasNestedInteractive {
                HStack(alignment: variant == .inline ? .center : .top, spacing: variant == .inline ? 8 : 12) {
                    if let onClick {
                        Button(action: onClick) {
                            HStack(alignment: variant == .inline ? .center : .top, spacing: variant == .inline ? 8 : 12) {
                                avatarView
                                Text(resolvedName)
                                    .font(nameFont)
                                    .foregroundStyle(p.surface.inkPrimary)
                                    .lineLimit(variant == .hero ? 2 : 1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .frame(minHeight: LindoTokens.mobileMinHitTarget)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    } else {
                        avatarView
                        VStack(alignment: .leading, spacing: variant == .inline ? 2 : 4) {
                            Text(resolvedName)
                                .font(nameFont)
                                .foregroundStyle(p.surface.inkPrimary)
                                .lineLimit(variant == .hero ? 2 : 1)
                            metadataFlow(handle)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if variant != .hero && hasActions {
                        HStack(spacing: 6) { actions }
                    }
                }

                if onClick != nil {
                    metadataFlow(handle)
                        .padding(.leading, avatarSize + (variant == .inline ? 8 : 12))
                }

                if variant == .hero && hasActions {
                    HStack(spacing: 8) { actions }
                }
            } else if let onClick {
                Button(action: onClick) {
                    primaryIdentity
                        .frame(minHeight: LindoTokens.mobileMinHitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                primaryIdentity
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lindoAccessibilityId(accessibilityId)
        .onDisappear {
            copyResetTask?.cancel()
            copyResetTask = nil
        }

        lockupContent
    }
}
