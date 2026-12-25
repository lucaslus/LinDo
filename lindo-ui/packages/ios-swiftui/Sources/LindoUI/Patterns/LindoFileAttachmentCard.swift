// Lindo UI iOS / macOS SwiftUI — L5 Patterns: LindoFileAttachmentCard (LD-ATTACHMENT-CARD, Wave 3 P2)
import SwiftUI

/// Visual presentation kind for `LindoFileAttachmentCard`.
public enum LindoAttachmentKind: String, Sendable, Equatable, Hashable, CaseIterable {
    case file
    case image
}

/// Transfer / decode lifecycle state for `LindoFileAttachmentCard`.
public enum LindoAttachmentState: String, Sendable, Equatable, Hashable, CaseIterable {
    case ready
    case loading
    case failed
}

/// LD-ATTACHMENT-CARD: File capsule or image thumbnail attachment card with loading skeleton/spinner,
/// failed retry overlay, and strictly sibling remove/retry controls (`>= 44×44pt`, zero nested buttons).
public struct LindoFileAttachmentCard<ImageContent: View>: View {
    @Environment(\.lindoTheme) private var theme

    public let kind: LindoAttachmentKind
    public let fileName: String
    public let fileSizeLabel: String?
    public let thumbnailUrl: String?
    public let state: LindoAttachmentState
    public let errorText: String?
    public let onClick: (() -> Void)?
    public let onRetry: (() -> Void)?
    public let onRemove: (() -> Void)?
    public let accessibilityId: String?

    private let hasImageContent: Bool
    private let imageContent: ImageContent

    /// Creates a file/image attachment card with a custom `imageContent` slot.
    public init(
        kind: LindoAttachmentKind = .file,
        fileName: String,
        fileSizeLabel: String? = nil,
        thumbnailUrl: String? = nil,
        state: LindoAttachmentState = .ready,
        errorText: String? = nil,
        onClick: (() -> Void)? = nil,
        onRetry: (() -> Void)? = nil,
        onRemove: (() -> Void)? = nil,
        accessibilityId: String? = nil,
        @ViewBuilder imageContent: () -> ImageContent
    ) {
        self.kind = kind
        self.fileName = fileName
        self.fileSizeLabel = fileSizeLabel
        self.thumbnailUrl = thumbnailUrl
        self.state = state
        self.errorText = errorText
        self.onClick = onClick
        self.onRetry = onRetry
        self.onRemove = onRemove
        self.accessibilityId = accessibilityId
        self.hasImageContent = ImageContent.self != EmptyView.self
        self.imageContent = imageContent()
    }

    /// Creates a standard file/image attachment card without a custom image slot.
    public init(
        kind: LindoAttachmentKind = .file,
        fileName: String,
        fileSizeLabel: String? = nil,
        thumbnailUrl: String? = nil,
        state: LindoAttachmentState = .ready,
        errorText: String? = nil,
        onClick: (() -> Void)? = nil,
        onRetry: (() -> Void)? = nil,
        onRemove: (() -> Void)? = nil,
        accessibilityId: String? = nil
    ) where ImageContent == EmptyView {
        self.init(
            kind: kind,
            fileName: fileName,
            fileSizeLabel: fileSizeLabel,
            thumbnailUrl: thumbnailUrl,
            state: state,
            errorText: errorText,
            onClick: onClick,
            onRetry: onRetry,
            onRemove: onRemove,
            accessibilityId: accessibilityId,
            imageContent: { EmptyView() }
        )
    }

    /// Merged VoiceOver summary combining file name, size, state, and optional error text.
    public static func accessibilitySummary(
        fileName: String,
        fileSizeLabel: String?,
        state: LindoAttachmentState,
        errorText: String?
    ) -> String {
        var parts = [fileName]
        if let fileSizeLabel, !fileSizeLabel.isEmpty {
            parts.append(fileSizeLabel)
        }
        switch state {
        case .ready:
            break
        case .loading:
            parts.append("上传或加载中")
        case .failed:
            parts.append((errorText?.isEmpty == false ? errorText : nil) ?? "加载失败")
        }
        return parts.joined(separator: "，")
    }

    @ViewBuilder
    private var fileCapsuleBody: some View {
        let p = theme.palette
        let r = p.radius(.sm)
        let border = state == .failed ? p.semantic.dangerBorder : p.surface.hairline
        let bg = state == .failed ? p.semantic.dangerBg : p.surface.subtleSurface
        let secondaryLine: String? = state == .failed
            ? ((errorText?.isEmpty == false ? errorText : nil) ?? "加载失败")
            : fileSizeLabel
        let hasSecondary = !(secondaryLine?.isEmpty ?? true)

        let leadingSection = HStack(alignment: .center, spacing: 8) {
            Group {
                switch state {
                case .loading:
                    LindoSpinner(size: 15, color: p.accent, label: nil)
                case .failed:
                    LindoIcon("AlertTriangle", size: 15, color: p.semantic.danger)
                case .ready:
                    LindoIcon("Paperclip", size: 15, color: p.surface.inkSecondary)
                }
            }
            .frame(width: 20, height: 20)

            VStack(alignment: .leading, spacing: hasSecondary ? 1 : 0) {
                Text(fileName)
                    .font(theme.readingFont(13.5, weight: .medium))
                    .foregroundStyle(state == .failed ? p.semantic.danger : p.surface.inkPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if hasSecondary, let secondaryLine {
                    Text(secondaryLine)
                        .font(theme.metaFont(11.5).monospacedDigit())
                        .foregroundStyle(state == .failed ? p.semantic.danger : p.surface.inkTertiary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, 10)
        .padding(.trailing, (onRemove == nil && (state != .failed || onRetry == nil)) ? 10 : 4)
        .padding(.vertical, 6)
        .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
        .contentShape(Rectangle())

        HStack(spacing: 0) {
            if let onClick, state == .ready {
                Button(action: onClick) {
                    leadingSection
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    Self.accessibilitySummary(
                        fileName: fileName,
                        fileSizeLabel: fileSizeLabel,
                        state: state,
                        errorText: errorText
                    )
                )
            } else {
                leadingSection
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(
                        Self.accessibilitySummary(
                            fileName: fileName,
                            fileSizeLabel: fileSizeLabel,
                            state: state,
                            errorText: errorText
                        )
                    )
            }

            if state == .failed, let onRetry {
                LindoIconButton(
                    iconName: "Refresh",
                    label: "重试 \(fileName)",
                    size: .sm,
                    tone: .danger,
                    action: onRetry
                )
            }

            if let onRemove {
                LindoIconButton(
                    iconName: "Close",
                    label: "移除 \(fileName)",
                    size: .sm,
                    action: onRemove
                )
            }
        }
        .background(bg, in: RoundedRectangle(cornerRadius: r, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .stroke(border, lineWidth: LindoTokens.hairlineWidth)
        }
    }

    @ViewBuilder
    private var imageMediaArea: some View {
        let p = theme.palette
        ZStack {
            switch state {
            case .loading:
                LindoSkeleton(height: 96)
                LindoSpinner(size: 18, color: p.accent, label: nil)
            case .failed:
                p.semantic.dangerBg
                VStack(spacing: 4) {
                    LindoIcon("AlertTriangle", size: 18, color: p.semantic.danger)
                    Text((errorText?.isEmpty == false ? errorText : nil) ?? "加载失败")
                        .font(theme.metaFont(11.5, weight: .medium))
                        .foregroundStyle(p.semantic.danger)
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
            case .ready:
                p.surface.tonalPill
                if hasImageContent {
                    imageContent
                } else if let thumbnailUrl, let url = URL(string: thumbnailUrl) {
                    AsyncImage(url: url) { phase in
                        if case .success(let image) = phase {
                            image.resizable().scaledToFill()
                        } else {
                            LindoIcon("Image", size: 22, color: p.surface.inkTertiary)
                        }
                    }
                } else {
                    LindoIcon("Image", size: 22, color: p.surface.inkTertiary)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 96, maxHeight: 104)
        .clipped()
    }

    @ViewBuilder
    private var imageCardBody: some View {
        let p = theme.palette
        let r = p.radius(.sm)
        let border = state == .failed ? p.semantic.dangerBorder : p.surface.hairline

        let previewColumn = VStack(alignment: .leading, spacing: 0) {
            imageMediaArea

            LindoDivider(soft: true)

            HStack(spacing: 6) {
                Text(fileName)
                    .font(theme.metaFont(12, weight: .medium))
                    .foregroundStyle(state == .failed ? p.semantic.danger : p.surface.inkPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if let fileSizeLabel, !fileSizeLabel.isEmpty {
                    Text(fileSizeLabel)
                        .font(theme.metaFont(11).monospacedDigit())
                        .foregroundStyle(p.surface.inkTertiary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
        .contentShape(Rectangle())

        ZStack(alignment: .topTrailing) {
            if let onClick, state == .ready {
                Button(action: onClick) {
                    previewColumn
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    Self.accessibilitySummary(
                        fileName: fileName,
                        fileSizeLabel: fileSizeLabel,
                        state: state,
                        errorText: errorText
                    )
                )
            } else {
                previewColumn
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(
                        Self.accessibilitySummary(
                            fileName: fileName,
                            fileSizeLabel: fileSizeLabel,
                            state: state,
                            errorText: errorText
                        )
                    )
            }

            HStack(spacing: 0) {
                if state == .failed, let onRetry {
                    LindoIconButton(
                        iconName: "Refresh",
                        label: "重试 \(fileName)",
                        size: .sm,
                        tone: .danger,
                        action: onRetry
                    )
                }
                if let onRemove {
                    LindoIconButton(
                        iconName: "Close",
                        label: "移除 \(fileName)",
                        size: .sm,
                        action: onRemove
                    )
                }
            }
        }
        .frame(width: 164)
        .background(p.surface.subtleSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: r, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .stroke(border, lineWidth: LindoTokens.hairlineWidth)
        }
    }

    public var body: some View {
        Group {
            switch kind {
            case .file:
                fileCapsuleBody
            case .image:
                imageCardBody
            }
        }
        .lindoAccessibilityId(accessibilityId)
    }
}
