// Lindo UI iOS / macOS SwiftUI — L4 Overlays: LoadStateFooter, PageLoader, LoadFailure, ExternalLinkDialog (1:1 parity with Android Compose)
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
    public let animated: Bool?
    public let onRetry: (() -> Void)?

    public init(
        state: LindoLoadFooterState,
        loadingLabel: String = "正在加载更多…",
        endLabel: String = "已展示全部内容",
        errorLabel: String = "加载失败",
        retryLabel: String = "重试",
        animated: Bool? = nil,
        onRetry: (() -> Void)? = nil
    ) {
        self.state = state
        self.loadingLabel = loadingLabel
        self.endLabel = endLabel
        self.errorLabel = errorLabel
        self.retryLabel = retryLabel
        self.animated = animated
        self.onRetry = onRetry
    }

    public var body: some View {
        if state != .idle {
            let p = theme.palette
            HStack(spacing: 8) {
                switch state {
                case .loading:
                    LindoSpinner(size: 14, color: p.surface.inkTertiary, animated: animated)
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

/// LD-PAGE-LOADER: Theme- & brand-linked full-page / section loading state (Redline #6 calm linear orbit + subtle breathing emblem, zero `AnyView`).
///
/// Automatically honours `ThemePack.extensions["loadingVariant"]` & `extensions["loadingIcon"]`,
/// `theme.defaults.pageLoaderVariant` / `loadingAnimated`, `theme.reduceMotion`, and optional custom `indicator` slot.
public struct LindoPageLoader<Indicator: View>: View {
    @Environment(\.lindoTheme) private var theme
    @State private var orbitAngle: Double = 0
    @State private var cometTail: CGFloat = 0.22
    @State private var pulseDim: Bool = false

    public let label: String?
    public let description: String?
    public let variant: LindoPageLoaderVariant
    public let loadingStyle: LindoPageLoaderStyle
    public let brandVariant: LindoBrandVariant
    public let animated: Bool?
    public let compact: Bool
    public let accessibilityId: String?
    private let hasCustomIndicator: Bool
    private let indicator: Indicator

    public init(
        label: String? = "加载中…",
        description: String? = nil,
        variant: LindoPageLoaderVariant = .auto,
        loadingStyle: LindoPageLoaderStyle = .auto,
        brandVariant: LindoBrandVariant = .auto,
        animated: Bool? = nil,
        compact: Bool = false,
        accessibilityId: String? = nil,
        @ViewBuilder indicator: () -> Indicator
    ) {
        self.label = label
        self.description = description
        self.variant = variant
        self.loadingStyle = loadingStyle
        self.brandVariant = brandVariant
        self.animated = animated
        self.compact = compact
        self.accessibilityId = accessibilityId
        self.hasCustomIndicator = Indicator.self != EmptyView.self
        self.indicator = indicator()
    }

    public init(
        label: String? = "加载中…",
        description: String? = nil,
        variant: LindoPageLoaderVariant = .auto,
        loadingStyle: LindoPageLoaderStyle = .auto,
        brandVariant: LindoBrandVariant = .auto,
        animated: Bool? = nil,
        compact: Bool = false,
        accessibilityId: String? = nil
    ) where Indicator == EmptyView {
        self.init(
            label: label,
            description: description,
            variant: variant,
            loadingStyle: loadingStyle,
            brandVariant: brandVariant,
            animated: animated,
            compact: compact,
            accessibilityId: accessibilityId,
            indicator: { EmptyView() }
        )
    }

    private var effectiveAnimated: Bool {
        !theme.reduceMotion && (animated ?? theme.defaults.loadingAnimated)
    }

    private var resolvedVariant: LindoPageLoaderVariant {
        if variant != .auto { return variant }
        if let ext = theme.extensions["loadingVariant"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            if ext == "spinner" { return .spinner }
            if ext == "brand" { return .brand }
        }
        return theme.defaults.pageLoaderVariant == .spinner ? .spinner : .brand
    }

    private var resolvedLoadingStyle: LindoPageLoaderStyle {
        if loadingStyle != .auto { return loadingStyle }
        if let ext = LindoPageLoaderStyle.parse(theme.extensions["loadingStyle"]) {
            return ext
        }
        return theme.defaults.pageLoaderStyle != .auto ? theme.defaults.pageLoaderStyle : .amberComet
    }

    private var resolvedBrandVariant: LindoBrandVariant {
        brandVariant != .auto ? brandVariant : theme.defaults.brandVariant
    }

    private var resolvedThemeIconName: String? {
        guard let raw = theme.extensions["loadingIcon"]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              LindoIconRegistry.resolve(name: raw) != nil else {
            return nil
        }
        return raw
    }

    private var shouldAnimateBrand: Bool {
        !hasCustomIndicator && resolvedVariant == .brand && effectiveAnimated
    }

    private func syncBrandMotion() {
        var tx = Transaction()
        tx.disablesAnimations = true
        withTransaction(tx) {
            orbitAngle = 0
            cometTail = resolvedLoadingStyle == .hairlineOrbit ? 0.22 : 0.16
            pulseDim = false
        }
        guard shouldAnimateBrand else { return }
        let spinDuration = resolvedLoadingStyle == .hairlineOrbit
            ? LindoTokens.motionRefreshSpinSeconds
            : LindoTokens.motionCometSpinSeconds
        withAnimation(.linear(duration: spinDuration).repeatForever(autoreverses: false)) {
            orbitAngle = 360
        }
        if resolvedLoadingStyle != .hairlineOrbit {
            withAnimation(.easeInOut(duration: LindoTokens.motionCometSpinSeconds * 0.5).repeatForever(autoreverses: true)) {
                cometTail = 0.40
            }
        }
        withAnimation(.easeInOut(duration: LindoTokens.motionBrandPulseSeconds).repeatForever(autoreverses: true)) {
            pulseDim = true
        }
    }

    public var body: some View {
        let p = theme.palette
        let style = resolvedLoadingStyle
        let isHairline = style == .hairlineOrbit
        let ringSize: CGFloat = compact ? 44 : 54
        let markSize: CGFloat = compact ? 26 : 32
        let spokenLabel = (label?.isEmpty == false ? label : nil) ?? "加载中"

        VStack(spacing: 10) {
            if hasCustomIndicator {
                indicator
            } else if resolvedVariant == .spinner {
                LindoSpinner(
                    size: compact ? 20 : 26,
                    color: p.accent,
                    label: spokenLabel,
                    animated: animated
                )
            } else {
                ZStack {
                    Circle()
                        .stroke(p.surface.hairline, lineWidth: isHairline ? 1.3 : 1.7)
                    if style == .inkPulse {
                        Circle()
                            .stroke(p.accent.opacity(0.55), style: StrokeStyle(lineWidth: 1.1, dash: [3, 5]))
                            .padding(5)
                            .scaleEffect(effectiveAnimated ? (pulseDim ? 1.05 : 0.94) : 1.0)
                            .opacity(effectiveAnimated ? (pulseDim ? 0.85 : 0.38) : 0.55)
                    }
                    Circle()
                        .trim(from: 0, to: effectiveAnimated ? cometTail : 0.26)
                        .stroke(p.accent, style: StrokeStyle(lineWidth: isHairline ? 1.5 : 2.1, lineCap: .round))
                        .rotationEffect(.degrees((effectiveAnimated ? orbitAngle : 0) - 90))
                    if style == .emberSnow {
                        ZStack {
                            Circle()
                                .fill(p.surface.inkPrimary.opacity(0.85))
                                .frame(width: 4, height: 4)
                                .offset(y: -ringSize / 2)
                            Circle()
                                .fill(p.accent.opacity(0.9))
                                .frame(width: 3.2, height: 3.2)
                                .offset(y: ringSize / 2)
                        }
                        .rotationEffect(.degrees(effectiveAnimated ? -orbitAngle * 0.5 : 0))
                    } else if style == .lanternGlow {
                        ZStack {
                            Circle()
                                .fill(p.semantic.likeFg)
                                .frame(width: 4.5, height: 4.5)
                                .offset(y: -ringSize / 2)
                            Circle()
                                .fill(p.accent)
                                .frame(width: 3.6, height: 3.6)
                                .offset(y: ringSize / 2)
                        }
                        .rotationEffect(.degrees(effectiveAnimated ? orbitAngle * 0.65 : 0))
                    }

                    Group {
                        if let iconName = resolvedThemeIconName {
                            let r = p.radius(.sm)
                            LindoIcon(iconName, size: compact ? 18 : 22, color: p.accent)
                                .frame(width: markSize, height: markSize)
                                .background(p.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: r, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: r, style: .continuous)
                                        .stroke(p.accent.opacity(0.28), lineWidth: LindoTokens.hairlineWidth)
                                }
                        } else {
                            LindoBrandMark(variant: resolvedBrandVariant, size: markSize)
                        }
                    }
                    .opacity(effectiveAnimated ? (pulseDim ? 0.86 : 1.0) : 1.0)
                    .scaleEffect(effectiveAnimated ? (pulseDim ? 0.97 : 1.02) : 1.0)
                }
                .frame(width: ringSize, height: ringSize)
            }

            if let label, !label.isEmpty {
                Text(label)
                    .font(theme.metaFont(compact ? 12 : 13, weight: .medium))
                    .foregroundStyle(p.surface.inkSecondary)
                    .multilineTextAlignment(.center)
            }
            if let description, !description.isEmpty {
                Text(description)
                    .font(theme.metaFont(12))
                    .foregroundStyle(p.surface.inkTertiary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.vertical, compact ? 20 : 44)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(spokenLabel)
        .lindoAccessibilityId(accessibilityId)
        .onAppear(perform: syncBrandMotion)
        .onChange(of: shouldAnimateBrand) { _ in
            syncBrandMotion()
        }
        .onChange(of: resolvedLoadingStyle) { _ in
            syncBrandMotion()
        }
    }
}

/// Layout variant for `LindoLoadFailure`.
public enum LindoLoadFailureVariant: String, Sendable, Equatable, Hashable, CaseIterable {
    case panel
    case inline
}

/// LD-LOAD-FAILURE: Unified load failure panel and horizontal `inline` strip with primary retry
/// and optional secondary escape action (`secondaryActionLabel`/`onSecondaryAction` or custom ViewBuilder slot).
public struct LindoLoadFailure<SecondaryAction: View>: View {
    @Environment(\.lindoTheme) private var theme

    public let title: String
    public let description: String?
    public let retryLabel: String
    public let onRetry: (() -> Void)?
    public let secondaryActionLabel: String?
    public let onSecondaryAction: (() -> Void)?
    public let variant: LindoLoadFailureVariant
    public let compact: Bool
    public let accessibilityId: String?
    private let hasSecondary: Bool
    private let secondaryAction: SecondaryAction

    public init(
        title: String = "暂时无法加载内容",
        description: String? = nil,
        retryLabel: String = "重新加载",
        onRetry: (() -> Void)? = nil,
        secondaryActionLabel: String? = nil,
        onSecondaryAction: (() -> Void)? = nil,
        variant: LindoLoadFailureVariant = .panel,
        compact: Bool = false,
        accessibilityId: String? = nil,
        @ViewBuilder secondaryAction: () -> SecondaryAction
    ) {
        self.title = title
        self.description = description
        self.retryLabel = retryLabel
        self.onRetry = onRetry
        self.secondaryActionLabel = secondaryActionLabel
        self.onSecondaryAction = onSecondaryAction
        self.variant = variant
        self.compact = compact
        self.accessibilityId = accessibilityId
        self.hasSecondary = SecondaryAction.self != EmptyView.self
        self.secondaryAction = secondaryAction()
    }

    public init(
        title: String = "暂时无法加载内容",
        description: String? = nil,
        retryLabel: String = "重新加载",
        onRetry: (() -> Void)? = nil,
        secondaryActionLabel: String? = nil,
        onSecondaryAction: (() -> Void)? = nil,
        variant: LindoLoadFailureVariant = .panel,
        compact: Bool = false,
        accessibilityId: String? = nil
    ) where SecondaryAction == EmptyView {
        self.init(
            title: title,
            description: description,
            retryLabel: retryLabel,
            onRetry: onRetry,
            secondaryActionLabel: secondaryActionLabel,
            onSecondaryAction: onSecondaryAction,
            variant: variant,
            compact: compact,
            accessibilityId: accessibilityId,
            secondaryAction: { EmptyView() }
        )
    }

    @ViewBuilder
    private var actionsRow: some View {
        let hasTextSecondary = !(secondaryActionLabel?.isEmpty ?? true) && onSecondaryAction != nil
        if onRetry != nil || hasSecondary || hasTextSecondary {
            HStack(spacing: 8) {
                if let onRetry {
                    LindoButton(retryLabel, variant: variant == .inline ? .tonal : .primary, size: .sm, leadingIcon: "Refresh", action: onRetry)
                }
                if hasSecondary {
                    secondaryAction
                } else if let secondaryActionLabel, !secondaryActionLabel.isEmpty, let onSecondaryAction {
                    LindoButton(secondaryActionLabel, variant: .ghost, size: .sm, action: onSecondaryAction)
                }
            }
        }
    }

    public var body: some View {
        let p = theme.palette
        if variant == .inline {
            let r = p.radius(.sm)
            let hasDesc = !(description?.isEmpty ?? true)
            HStack(alignment: hasDesc ? .top : .center, spacing: 10) {
                LindoIcon("AlertTriangle", size: 16, color: p.surface.inkTertiary)
                    .padding(.top, hasDesc ? 2 : 0)
                VStack(alignment: .leading, spacing: hasDesc ? 2 : 0) {
                    Text(title)
                        .font(theme.metaFont(12.5, weight: .medium))
                        .foregroundStyle(p.surface.inkPrimary)
                        .lineLimit(2)
                    if hasDesc, let description {
                        Text(description)
                            .font(theme.metaFont(12))
                            .foregroundStyle(p.surface.inkTertiary)
                            .lineLimit(2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                actionsRow
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(p.surface.subtleSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
            }
            .lindoAccessibilityId(accessibilityId)
        } else {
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
                actionsRow
                    .padding(.top, 6)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.vertical, compact ? 24 : 44)
            .lindoAccessibilityId(accessibilityId)
        }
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

/// Canonical 3-tier external URL safety classification (`safe` | `external` | `risky`).
public enum LindoExternalLinkTier: String, Sendable, Equatable, Hashable, CaseIterable {
    case safe
    case external
    case risky
}

/// LD-EXTERNAL-LINK: 3-tier external URL safety dialog (`safe` / `external` / `risky`, with backwards-compatible
/// `risky: Bool` fallback) built on canonical `LindoModalShell(.compact)`.
public struct LindoExternalLinkDialog: View {
    @Environment(\.lindoTheme) private var theme
    @State private var rememberHost = false

    public let open: Bool
    public let url: String
    public let hostname: String?
    public let tier: LindoExternalLinkTier?
    public let risky: Bool
    public let riskReason: String?
    public let allowRememberHost: Bool
    public let accessibilityId: String?
    public let onConfirm: (_ rememberHost: Bool) -> Void
    public let onCancel: () -> Void

    /// Creates a 3-tier external link safety dialog.
    public init(
        open: Bool,
        url: String,
        hostname: String? = nil,
        tier: LindoExternalLinkTier? = nil,
        risky: Bool = false,
        riskReason: String? = nil,
        allowRememberHost: Bool = true,
        accessibilityId: String? = nil,
        onConfirm: @escaping (_ rememberHost: Bool) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.open = open
        self.url = url
        self.hostname = hostname
        self.tier = tier
        self.risky = risky
        self.riskReason = riskReason
        self.allowRememberHost = allowRememberHost
        self.accessibilityId = accessibilityId
        self.onConfirm = onConfirm
        self.onCancel = onCancel
    }

    /// Resolved 3-tier classification (`tier ?? (risky ? .risky : .external)`).
    public var resolvedTier: LindoExternalLinkTier {
        tier ?? (risky ? .risky : .external)
    }

    private var dialogTitle: String {
        switch resolvedTier {
        case .safe: return "外部链接确认"
        case .external: return "即将离开 LINUX DO"
        case .risky: return "注意外部链接风险"
        }
    }

    private var dialogIcon: String {
        switch resolvedTier {
        case .safe: return "ShieldCheck"
        case .external: return "Globe"
        case .risky: return "AlertTriangle"
        }
    }

    private var confirmTitle: String {
        resolvedTier == .safe ? "前往链接" : "继续访问"
    }

    private var dialogIconTint: Color {
        let p = theme.palette
        switch resolvedTier {
        case .safe: return p.semantic.success
        case .external: return p.accent
        case .risky: return p.semantic.danger
        }
    }

    public var body: some View {
        let p = theme.palette
        let effectiveTier = resolvedTier
        let resolvedHost: String = {
            if let trimmed = hostname?.trimmingCharacters(in: .whitespaces), !trimmed.isEmpty {
                return trimmed
            }
            return parseExternalHost(url)
        }()
        let resolvedRiskReason = riskReason.flatMap { $0.isEmpty ? nil : $0 } ?? "该链接存在潜在安全风险，请谨慎访问"
        let r = p.radius(.sm)

        LindoModalShell(
            open: open,
            onDismiss: onCancel,
            title: dialogTitle,
            subtitle: "目标域名：\(resolvedHost)",
            iconName: dialogIcon,
            iconTint: dialogIconTint,
            size: .compact,
            accessibilityId: (accessibilityId?.isEmpty == false ? accessibilityId : nil) ?? "lindo.external_link.\(effectiveTier.rawValue)",
            footer: {
                LindoButton("取消", variant: .tonal, action: onCancel)
                LindoButton(
                    confirmTitle,
                    variant: effectiveTier == .risky ? .danger : .primary,
                    trailingIcon: "ExternalLink",
                    action: { onConfirm(effectiveTier == .risky ? false : rememberHost) }
                )
            }
        ) {
            VStack(alignment: .leading, spacing: 12) {
                if effectiveTier == .risky {
                    LindoStatusBanner(kind: .warning, title: resolvedRiskReason)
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

                if allowRememberHost && effectiveTier != .risky {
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
