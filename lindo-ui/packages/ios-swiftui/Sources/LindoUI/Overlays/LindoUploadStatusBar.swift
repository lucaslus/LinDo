// Lindo UI iOS / macOS SwiftUI — L4 Overlays: LindoUploadStatusBar (1:1 parity with Android Compose — fixes LD-212)
import SwiftUI

/// Lifecycle status for `LindoUploadStatusBar`.
public enum LindoUploadStatus: String, Sendable, Equatable, Hashable, CaseIterable {
    case pending
    case uploading
    case failed
    case needsVerify
}

/// LD-UPLOAD-STATUS: Unified inline upload status strip for pending, uploading, failed, and needs-verification states.
///
/// HARD REDLINE #4: `.needsVerify` ALWAYS renders neutral `verifyBg` + `hairline` + `ShieldCheck` tinted
/// `verifyTint` + `.tonal` CTA — NEVER `.danger` or brand-accent `.primary`.
public struct LindoUploadStatusBar<Thumbnail: View>: View {
    @Environment(\.lindoTheme) private var theme

    public let status: LindoUploadStatus
    public let fileName: String
    public let progress: CGFloat?
    public let errorText: String?
    public let thumbnailUrl: String?
    public let count: Int?
    public let retryLabel: String?
    public let onRetry: (() -> Void)?
    public let onCancel: (() -> Void)?
    public let onDismiss: (() -> Void)?
    public let accessibilityId: String?
    private let hasCustomThumbnail: Bool
    private let thumbnailSlot: Thumbnail

    /// Creates an upload status bar with a custom thumbnail preview slot.
    public init(
        status: LindoUploadStatus,
        fileName: String,
        progress: CGFloat? = nil,
        errorText: String? = nil,
        thumbnailUrl: String? = nil,
        count: Int? = nil,
        retryLabel: String? = nil,
        onRetry: (() -> Void)? = nil,
        onCancel: (() -> Void)? = nil,
        onDismiss: (() -> Void)? = nil,
        accessibilityId: String? = nil,
        @ViewBuilder thumbnailSlot: () -> Thumbnail
    ) {
        self.status = status
        self.fileName = fileName
        self.progress = progress
        self.errorText = errorText
        self.thumbnailUrl = thumbnailUrl
        self.count = count
        self.retryLabel = retryLabel
        self.onRetry = onRetry
        self.onCancel = onCancel
        self.onDismiss = onDismiss
        self.accessibilityId = accessibilityId
        self.hasCustomThumbnail = Thumbnail.self != EmptyView.self
        self.thumbnailSlot = thumbnailSlot()
    }

    /// Creates an upload status bar without a custom thumbnail slot.
    public init(
        status: LindoUploadStatus,
        fileName: String,
        progress: CGFloat? = nil,
        errorText: String? = nil,
        thumbnailUrl: String? = nil,
        count: Int? = nil,
        retryLabel: String? = nil,
        onRetry: (() -> Void)? = nil,
        onCancel: (() -> Void)? = nil,
        onDismiss: (() -> Void)? = nil,
        accessibilityId: String? = nil
    ) where Thumbnail == EmptyView {
        self.init(
            status: status,
            fileName: fileName,
            progress: progress,
            errorText: errorText,
            thumbnailUrl: thumbnailUrl,
            count: count,
            retryLabel: retryLabel,
            onRetry: onRetry,
            onCancel: onCancel,
            onDismiss: onDismiss,
            accessibilityId: accessibilityId,
            thumbnailSlot: { EmptyView() }
        )
    }

    /// Resolved CTA label honoring `needsVerify` -> `"去验证"` and `failed` -> `"重试"` defaults.
    public var resolvedRetryLabel: String {
        if let retryLabel, !retryLabel.isEmpty { return retryLabel }
        return status == .needsVerify ? "去验证" : "重试"
    }

    private var surfaceColors: (bg: Color, border: Color, iconTint: Color) {
        let p = theme.palette
        switch status {
        case .needsVerify:
            return (p.verifyBg, p.surface.hairline, p.verifyTint)
        case .failed:
            return (p.semantic.dangerBg, p.semantic.dangerBorder, p.semantic.danger)
        case .uploading, .pending:
            return (p.surface.subtleSurface, p.surface.hairline, p.surface.inkSecondary)
        }
    }

    @ViewBuilder
    private var leadingIndicator: some View {
        let p = theme.palette
        let c = surfaceColors
        let thumbRadius = p.radius(.xs)

        if hasCustomThumbnail {
            thumbnailSlot
                .frame(width: 32, height: 32)
                .clipShape(RoundedRectangle(cornerRadius: thumbRadius, style: .continuous))
        } else if let thumbnailUrl, let url = URL(string: thumbnailUrl), !thumbnailUrl.isEmpty,
                  status == .uploading || status == .pending {
            AsyncImage(url: url) { phase in
                if case .success(let img) = phase {
                    img.resizable().scaledToFill()
                } else {
                    LindoIcon("FileUpload", size: 16, color: c.iconTint)
                }
            }
            .frame(width: 32, height: 32)
            .background(p.surface.tonalPill)
            .clipShape(RoundedRectangle(cornerRadius: thumbRadius, style: .continuous))
        } else {
            switch status {
            case .pending:
                LindoSpinner(size: 14, color: c.iconTint, label: "等待上传")
            case .uploading:
                LindoIcon("FileUpload", size: 16, color: p.accent)
            case .failed:
                LindoIcon("AlertTriangle", size: 16, color: c.iconTint)
            case .needsVerify:
                LindoIcon("ShieldCheck", size: 16, color: c.iconTint)
            }
        }
    }

    public var body: some View {
        let p = theme.palette
        let c = surfaceColors
        let r = p.radius(.sm)
        let hasError = !(errorText?.isEmpty ?? true) && (status == .failed || status == .needsVerify)
        let showBatchBadge = (count ?? 0) > 1
        let clampedProgress = LindoProgressBar.clampedProgress(progress)

        HStack(alignment: (hasError || status == .uploading) ? .top : .center, spacing: 10) {
            leadingIndicator
                .padding(.top, (hasError || status == .uploading) ? 2 : 0)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(fileName)
                        .font(theme.metaFont(12.5, weight: .medium))
                        .foregroundStyle(status == .failed ? p.semantic.danger : p.surface.inkPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if showBatchBadge, let count {
                        Text("共 \(count) 项")
                            .font(theme.metaFont(11.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(p.surface.inkSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(p.surface.tonalPill, in: RoundedRectangle(cornerRadius: p.radius(.xs), style: .continuous))
                    }
                }

                if status == .uploading {
                    LindoProgressBar(
                        progress: clampedProgress,
                        height: 3,
                        tone: .accent,
                        showPercent: clampedProgress != nil
                    )
                } else if hasError, let errorText {
                    Text(errorText)
                        .font(theme.metaFont(12))
                        .foregroundStyle(status == .failed ? p.semantic.danger : p.surface.inkSecondary)
                        .lineLimit(3)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 4) {
                if (status == .failed || status == .needsVerify), let onRetry {
                    LindoButton(
                        resolvedRetryLabel,
                        variant: .tonal,
                        size: .sm,
                        accessibilityId: "lindo.upload.retry",
                        action: onRetry
                    )
                }
                if (status == .pending || status == .uploading), let onCancel {
                    LindoIconButton(
                        iconName: "Close",
                        label: "取消上传",
                        size: .sm,
                        accessibilityId: "lindo.upload.cancel",
                        action: onCancel
                    )
                }
                if (status == .failed || status == .needsVerify), let onDismiss {
                    LindoIconButton(
                        iconName: "Close",
                        label: "关闭上传提示",
                        size: .sm,
                        accessibilityId: "lindo.upload.dismiss",
                        action: onDismiss
                    )
                }
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .padding(.vertical, 8)
        .background(c.bg, in: RoundedRectangle(cornerRadius: r, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .stroke(c.border, lineWidth: LindoTokens.hairlineWidth)
        }
        .lindoAccessibilityId((accessibilityId?.isEmpty == false ? accessibilityId : nil) ?? "lindo.upload.\(status.rawValue)")
    }
}
