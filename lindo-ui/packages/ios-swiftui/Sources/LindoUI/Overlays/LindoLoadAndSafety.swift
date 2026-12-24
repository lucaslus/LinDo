// Lindo UI iOS / macOS SwiftUI — L4 Overlays: LoadStateFooter, LoadFailure, ExternalLinkDialog (1:1 parity with Android Compose)
import SwiftUI

public enum LindoLoadFooterState: String, Sendable, Hashable {
    case idle, loading, end, error
}

/// LD-LOAD-FOOTER: Calm linear pagination footer (`loading` / `end` / `error` with inline retry / `idle`).
public struct LindoLoadStateFooter: View {
    @Environment(\.lindoTheme) private var theme

    public let state: LindoLoadFooterState
    public let loadingLabel: String
    public let endLabel: String
    public let errorLabel: String
    public let retryLabel: String
    public let onRetry: (() -> Void)?

    public init(
        state: LindoLoadFooterState,
        loadingLabel: String = "正在加载更多…",
        endLabel: String = "已展示全部内容",
        errorLabel: String = "加载失败",
        retryLabel: String = "重试",
        onRetry: (() -> Void)? = nil
    ) {
        self.state = state
        self.loadingLabel = loadingLabel
        self.endLabel = endLabel
        self.errorLabel = errorLabel
        self.retryLabel = retryLabel
        self.onRetry = onRetry
    }

    public var body: some View {
        if state != .idle {
            let p = theme.palette
            HStack(spacing: 8) {
                switch state {
                case .loading:
                    LindoSpinner(size: 14, color: p.surface.inkTertiary)
                    Text(loadingLabel)
                        .font(theme.metaFont(12))
                        .foregroundStyle(p.surface.inkTertiary)
                case .end:
                    Text("— \(endLabel) —")
                        .font(theme.metaFont(12))
                        .foregroundStyle(p.surface.inkTertiary)
                case .error:
                    Text(errorLabel)
                        .font(theme.metaFont(12))
                        .foregroundStyle(p.semantic.danger)
                    if let onRetry {
                        LindoButton(retryLabel, variant: .tonal, size: .sm, action: onRetry)
                    }
                case .idle:
                    EmptyView()
                }
            }
            .frame(maxWidth: .infinity)
            .padding(16)
        }
    }
}

/// LD-LOAD-FAILURE: Unified load failure panel with primary retry + optional secondary escape action.
public struct LindoLoadFailure<SecondaryAction: View>: View {
    @Environment(\.lindoTheme) private var theme

    public let title: String
    public let description: String?
    public let retryLabel: String
    public let onRetry: (() -> Void)?
    public let compact: Bool
    private let hasSecondary: Bool
    private let secondaryAction: SecondaryAction

    public init(
        title: String = "暂时无法加载内容",
        description: String? = nil,
        retryLabel: String = "重新加载",
        onRetry: (() -> Void)? = nil,
        compact: Bool = false,
        @ViewBuilder secondaryAction: () -> SecondaryAction
    ) {
        self.title = title
        self.description = description
        self.retryLabel = retryLabel
        self.onRetry = onRetry
        self.compact = compact
        self.hasSecondary = SecondaryAction.self != EmptyView.self
        self.secondaryAction = secondaryAction()
    }

    public init(
        title: String = "暂时无法加载内容",
        description: String? = nil,
        retryLabel: String = "重新加载",
        onRetry: (() -> Void)? = nil,
        compact: Bool = false
    ) where SecondaryAction == EmptyView {
        self.init(
            title: title,
            description: description,
            retryLabel: retryLabel,
            onRetry: onRetry,
            compact: compact,
            secondaryAction: { EmptyView() }
        )
    }

    public var body: some View {
        let p = theme.palette
        VStack(spacing: 8) {
            LindoIcon("AlertTriangle", size: compact ? 20 : 24, color: p.surface.inkTertiary)
            Text(title)
                .font(theme.readingFont(14, weight: .medium))
                .foregroundStyle(p.surface.inkPrimary)
                .multilineTextAlignment(.center)
            if let description, !description.isEmpty {
                Text(description)
                    .font(theme.metaFont(12))
                    .foregroundStyle(p.surface.inkTertiary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 340)
            }
            if onRetry != nil || hasSecondary {
                HStack(spacing: 8) {
                    if let onRetry {
                        LindoButton(retryLabel, variant: .primary, size: .sm, leadingIcon: "Refresh", action: onRetry)
                    }
                    if hasSecondary { secondaryAction }
                }
                .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.vertical, compact ? 24 : 44)
    }
}

private func parseExternalHost(_ url: String) -> String {
    if let host = URL(string: url)?.host, !host.isEmpty {
        return host
    }
    var clean = url.trimmingCharacters(in: .whitespacesAndNewlines)
    if clean.hasPrefix("https://") { clean = String(clean.dropFirst(8)) }
    else if clean.hasPrefix("http://") { clean = String(clean.dropFirst(7)) }
    let host = clean.split(separator: "/").first.map(String.init) ?? ""
    return host.isEmpty ? "外部站点" : host
}

/// LD-EXTERNAL-LINK: External URL safety dialog built on canonical `LindoModalShell(.compact)`.
public struct LindoExternalLinkDialog: View {
    @Environment(\.lindoTheme) private var theme
    @State private var rememberHost = false

    public let open: Bool
    public let url: String
    public let hostname: String?
    public let risky: Bool
    public let riskReason: String?
    public let allowRememberHost: Bool
    public let onConfirm: (_ rememberHost: Bool) -> Void
    public let onCancel: () -> Void

    public init(
        open: Bool,
        url: String,
        hostname: String? = nil,
        risky: Bool = false,
        riskReason: String? = nil,
        allowRememberHost: Bool = true,
        onConfirm: @escaping (_ rememberHost: Bool) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.open = open
        self.url = url
        self.hostname = hostname
        self.risky = risky
        self.riskReason = riskReason
        self.allowRememberHost = allowRememberHost
        self.onConfirm = onConfirm
        self.onCancel = onCancel
    }

    public var body: some View {
        let p = theme.palette
        let resolvedHost: String = {
            if let trimmed = hostname?.trimmingCharacters(in: .whitespaces), !trimmed.isEmpty {
                return trimmed
            }
            return parseExternalHost(url)
        }()
        let r = p.radius(.sm)

        LindoModalShell(
            open: open,
            onDismiss: onCancel,
            title: risky ? "注意外部链接风险" : "即将离开 LINUX DO",
            subtitle: "目标域名：\(resolvedHost)",
            iconName: risky ? "AlertTriangle" : "Globe",
            size: .compact,
            footer: {
                LindoButton("取消", variant: .tonal, action: onCancel)
                LindoButton(
                    "继续访问",
                    variant: risky ? .danger : .primary,
                    trailingIcon: "ExternalLink",
                    action: { onConfirm(rememberHost) }
                )
            }
        ) {
            VStack(alignment: .leading, spacing: 12) {
                if risky, let riskReason, !riskReason.isEmpty {
                    LindoStatusBanner(kind: .warning, title: riskReason)
                }

                HStack(spacing: 6) {
                    Text(url)
                        .font(theme.metaFont(12, design: .monospaced))
                        .foregroundStyle(p.surface.inkSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    LindoCopyAction(text: url, label: "复制链接")
                }
                .padding(.leading, 12)
                .padding(.trailing, 4)
                .padding(.vertical, 8)
                .background(p.surface.subtleSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: r, style: .continuous)
                        .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
                }

                if allowRememberHost && !risky {
                    LindoCheckbox(
                        checked: $rememberHost,
                        label: "信任 \(resolvedHost)，以后不再提示"
                    )
                }
            }
        }
        .onChange(of: open) { _ in rememberHost = false }
        .onChange(of: url) { _ in rememberHost = false }
    }
}
