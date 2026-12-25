// Lindo UI iOS / macOS SwiftUI — L5 Patterns: LindoRevisionDiffView (1:1 parity with Android Compose)
import SwiftUI

/// Change classification for a structured text segment in `LindoRevisionDiffView`.
public enum LindoDiffSegmentKind: String, Sendable, Equatable, Hashable, CaseIterable {
    case unchanged
    case added
    case removed
}

/// Structured text diff segment rendered safely without raw HTML injection.
public struct LindoDiffSegment: Sendable, Equatable, Hashable {
    public let kind: LindoDiffSegmentKind
    public let text: String

    /// Creates a structured diff segment.
    public init(kind: LindoDiffSegmentKind, text: String) {
        self.kind = kind
        self.text = text
    }
}

/// LD-REVISION-DIFF: Structured post revision history viewer with `第 X / Y 版` pager,
/// author + edit reason header, semantic `added`/`removed` diff rendering, and loading/error states.
public struct LindoRevisionDiffView<AvatarContent: View>: View {
    @Environment(\.lindoTheme) private var theme

    public let currentVersion: Int
    public let totalVersions: Int
    public let authorName: String?
    public let authorAvatar: String?
    public let timestamp: String?
    public let editReason: String?
    public let titleDiff: [LindoDiffSegment]?
    public let bodyDiff: [LindoDiffSegment]
    public let loading: Bool
    public let errorText: String?
    public let accessibilityId: String?
    public let onVersionChange: (Int) -> Void
    public let onRetry: (() -> Void)?
    private let hasCustomAvatar: Bool
    private let avatarContent: AvatarContent

    /// Creates a revision diff view with a custom `avatarContent` slot.
    public init(
        currentVersion: Int,
        totalVersions: Int,
        authorName: String? = nil,
        authorAvatar: String? = nil,
        timestamp: String? = nil,
        editReason: String? = nil,
        titleDiff: [LindoDiffSegment]? = nil,
        bodyDiff: [LindoDiffSegment],
        loading: Bool = false,
        errorText: String? = nil,
        accessibilityId: String? = nil,
        onVersionChange: @escaping (Int) -> Void,
        onRetry: (() -> Void)? = nil,
        @ViewBuilder avatarContent: () -> AvatarContent
    ) {
        self.currentVersion = currentVersion
        self.totalVersions = totalVersions
        self.authorName = authorName
        self.authorAvatar = authorAvatar
        self.timestamp = timestamp
        self.editReason = editReason
        self.titleDiff = titleDiff
        self.bodyDiff = bodyDiff
        self.loading = loading
        self.errorText = errorText
        self.accessibilityId = accessibilityId
        self.onVersionChange = onVersionChange
        self.onRetry = onRetry
        self.hasCustomAvatar = AvatarContent.self != EmptyView.self
        self.avatarContent = avatarContent()
    }

    /// Creates a revision diff view using default `LindoAvatar`.
    public init(
        currentVersion: Int,
        totalVersions: Int,
        authorName: String? = nil,
        authorAvatar: String? = nil,
        timestamp: String? = nil,
        editReason: String? = nil,
        titleDiff: [LindoDiffSegment]? = nil,
        bodyDiff: [LindoDiffSegment],
        loading: Bool = false,
        errorText: String? = nil,
        accessibilityId: String? = nil,
        onVersionChange: @escaping (Int) -> Void,
        onRetry: (() -> Void)? = nil
    ) where AvatarContent == EmptyView {
        self.init(
            currentVersion: currentVersion,
            totalVersions: totalVersions,
            authorName: authorName,
            authorAvatar: authorAvatar,
            timestamp: timestamp,
            editReason: editReason,
            titleDiff: titleDiff,
            bodyDiff: bodyDiff,
            loading: loading,
            errorText: errorText,
            accessibilityId: accessibilityId,
            onVersionChange: onVersionChange,
            onRetry: onRetry,
            avatarContent: { EmptyView() }
        )
    }

    /// Clamps a version index into `1...max(1, totalVersions)`.
    public static func clampedVersion(_ version: Int, totalVersions: Int) -> Int {
        let safeTotal = max(1, totalVersions)
        return min(safeTotal, max(1, version))
    }

    private func buildAttributedDiff(_ segments: [LindoDiffSegment], baseSize: CGFloat, bold: Bool = false) -> AttributedString {
        let p = theme.palette
        var combined = AttributedString()
        for seg in segments {
            var part = AttributedString(seg.text)
            part.font = theme.readingFont(baseSize, weight: bold ? .semibold : .regular)
            switch seg.kind {
            case .unchanged:
                part.foregroundColor = p.surface.inkBody
            case .added:
                part.foregroundColor = p.semantic.success
                part.backgroundColor = p.semantic.successBg
            case .removed:
                part.foregroundColor = p.semantic.danger
                part.backgroundColor = p.semantic.dangerBg
                part.strikethroughStyle = .single
            }
            combined.append(part)
        }
        return combined
    }

    public var body: some View {
        let p = theme.palette
        let r = p.radius(.sm)
        let safeTotal = max(1, totalVersions)
        let safeVersion = Self.clampedVersion(currentVersion, totalVersions: safeTotal)
        let avatarURL = authorAvatar.flatMap { $0.isEmpty ? nil : URL(string: $0) }

        VStack(alignment: .leading, spacing: 0) {
            // Version pager header
            HStack(spacing: 6) {
                LindoIconButton(
                    iconName: "ChevronLeft",
                    label: "上一版本",
                    size: .sm,
                    enabled: !loading && safeVersion > 1
                ) {
                    onVersionChange(max(1, safeVersion - 1))
                }

                Text("第 \(safeVersion) / \(safeTotal) 版")
                    .font(theme.metaFont(13, weight: .semibold).monospacedDigit())
                    .foregroundStyle(p.surface.inkPrimary)
                    .frame(maxWidth: .infinity)

                LindoIconButton(
                    iconName: "ChevronRight",
                    label: "下一版本",
                    size: .sm,
                    enabled: !loading && safeVersion < safeTotal
                ) {
                    onVersionChange(min(safeTotal, safeVersion + 1))
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)

            LindoDivider(soft: true)

            // Author & edit reason metadata bar
            if !(authorName?.isEmpty ?? true) || !(timestamp?.isEmpty ?? true) || !(editReason?.isEmpty ?? true) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        if let authorName, !authorName.isEmpty {
                            if hasCustomAvatar {
                                avatarContent
                                    .frame(width: 24, height: 24)
                                    .clipShape(Circle())
                            } else {
                                LindoAvatar(name: authorName, username: authorName, autoSiteRules: false, size: 24, imageURL: avatarURL)
                            }
                            Text(authorName)
                                .font(theme.metaFont(12.5, weight: .semibold))
                                .foregroundStyle(p.surface.inkPrimary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        if let timestamp, !timestamp.isEmpty {
                            Text(timestamp)
                                .font(theme.metaFont(11.5).monospacedDigit())
                                .foregroundStyle(p.surface.inkTertiary)
                                .lineLimit(1)
                        }
                    }

                    if let editReason, !editReason.isEmpty {
                        Text("修改原因：\(editReason)")
                            .font(theme.metaFont(12))
                            .foregroundStyle(p.surface.inkSecondary)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(p.surface.subtleSurface)

                LindoDivider(soft: true)
            }

            // Diff body / loading / error
            if loading {
                HStack(spacing: 8) {
                    LindoSpinner(size: 16, color: p.accent)
                    Text("正在加载修订记录…")
                        .font(theme.metaFont(12.5))
                        .foregroundStyle(p.surface.inkSecondary)
                }
                .frame(maxWidth: .infinity)
                .padding(24)
            } else if let errorText, !errorText.isEmpty {
                LindoLoadFailure(
                    title: errorText,
                    onRetry: onRetry,
                    variant: .inline
                )
                .padding(12)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    if let titleDiff, !titleDiff.isEmpty {
                        Text(buildAttributedDiff(titleDiff, baseSize: 15, bold: true))
                            .lineSpacing(4)
                        LindoDivider(soft: true)
                    }

                    if bodyDiff.isEmpty {
                        LindoEmptyState("此版本无正文差异", iconName: "HistoryClock", compact: true)
                    } else {
                        Text(buildAttributedDiff(bodyDiff, baseSize: 14))
                            .lineSpacing(5)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
            }
        }
        .background(p.surface.cardSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
        }
        .lindoAccessibilityId(accessibilityId)
    }
}
