// Lindo UI iOS / macOS SwiftUI — L1 Community & Behavioral Primitives (1:1 parity with Android Compose)
import SwiftUI

/// LD-CATEGORY-BADGE: Official LINUX DO 22-category badge with automatic `FaLock` for restricted categories.
public struct LindoCategoryBadge: View {
    @Environment(\.lindoTheme) private var theme

    public let name: String
    public let iconKey: String?
    public let colorOverride: Color?
    public let restrictedOverride: Bool?
    public let compact: Bool
    public let onClick: (() -> Void)?

    public init(
        _ name: String,
        iconKey: String? = nil,
        colorOverride: Color? = nil,
        restrictedOverride: Bool? = nil,
        compact: Bool = false,
        onClick: (() -> Void)? = nil
    ) {
        self.name = name
        self.iconKey = iconKey
        self.colorOverride = colorOverride
        self.restrictedOverride = restrictedOverride
        self.compact = compact
        self.onClick = onClick
    }

    public var body: some View {
        if !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let vis = LindoCommunityRegistry.resolveCategoryVisual(
                name,
                fallbackColor: colorOverride,
                iconKeyOverride: iconKey,
                restrictedOverride: restrictedOverride
            )
            let iconSize: CGFloat = compact ? 11.5 : 13
            let badgeBody = HStack(spacing: 4) {
                LindoIcon(vis.iconName, size: iconSize, color: colorOverride ?? vis.color)
                if vis.restricted {
                    LindoIcon("FaLock", size: iconSize * 0.85, color: theme.palette.surface.inkTertiary)
                }
                Text(vis.displayLabel)
                    .font(theme.metaFont(compact ? 11.5 : 12.5))
                    .foregroundStyle(theme.palette.surface.inkSecondary)
                    .lineLimit(1)
            }
            if let onClick {
                Button(action: onClick) {
                    badgeBody
                        .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                badgeBody
            }
        }
    }
}

/// LD-TAG-CHIP: Official LINUX DO icon topic tag chip with 18 icon groups + `FaTag` fallback.
public struct LindoTagChip: View {
    @Environment(\.lindoTheme) private var theme

    public let tag: String
    public let compact: Bool
    public let selected: Bool
    public let showIcon: Bool
    public let iconNameOverride: String?
    public let iconColorOverride: Color?
    public let maxWidth: CGFloat
    public let onClick: (() -> Void)?
    public let onRemove: (() -> Void)?

    public init(
        _ tag: String,
        compact: Bool = false,
        selected: Bool = false,
        showIcon: Bool = true,
        iconNameOverride: String? = nil,
        iconColorOverride: Color? = nil,
        maxWidth: CGFloat = 128,
        onClick: (() -> Void)? = nil,
        onRemove: (() -> Void)? = nil
    ) {
        self.tag = tag
        self.compact = compact
        self.selected = selected
        self.showIcon = showIcon
        self.iconNameOverride = iconNameOverride
        self.iconColorOverride = iconColorOverride
        self.maxWidth = maxWidth
        self.onClick = onClick
        self.onRemove = onRemove
    }

    private var cleanTag: String {
        var s = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasPrefix("#") { s = String(s.dropFirst()).trimmingCharacters(in: .whitespaces) }
        return s
    }

    public var body: some View {
        let clean = cleanTag
        if !clean.isEmpty {
            let p = theme.palette
            let vis = LindoCommunityRegistry.resolveTagVisual(clean)
            let resolvedIcon = iconNameOverride ?? vis?.iconName ?? LindoCommunityTokens.defaultTagIconName
            let resolvedColor: Color = {
                if selected { return p.activeChipFg }
                if let iconColorOverride { return iconColorOverride }
                return vis?.color ?? p.surface.inkTertiary
            }()
            let bg = selected ? p.activeChipBg : p.surface.tonalPill
            let fg = selected ? p.activeChipFg : p.surface.inkSecondary
            let r = p.radius(.xs)

            let labelPart = HStack(spacing: 4) {
                if showIcon {
                    LindoIcon(resolvedIcon, size: compact ? 10 : 11, color: resolvedColor)
                }
                Text(clean)
                    .font(theme.metaFont(compact ? 11.5 : 12))
                    .foregroundStyle(fg)
                    .lineLimit(1)
                    .frame(maxWidth: maxWidth, alignment: .leading)
                    .fixedSize(horizontal: true, vertical: false)
            }

            let pill = HStack(spacing: 4) {
                if let onClick, onRemove != nil {
                    Button(action: onClick) {
                        labelPart
                            .frame(minHeight: LindoTokens.mobileMinHitTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    labelPart
                }
                if let onRemove {
                    Button(action: onRemove) {
                        LindoIcon("Close", size: 10, color: fg)
                            .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("移除标签 \(clean)")
                }
            }
            .frame(minHeight: compact ? 20 : 22)
            .padding(.leading, compact ? 6 : 7)
            .padding(.trailing, onRemove != nil ? 4 : (compact ? 6 : 7))
            .padding(.vertical, 2)
            .background(bg, in: RoundedRectangle(cornerRadius: r, style: .continuous))
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius: r, style: .continuous)
                        .stroke(p.accent.opacity(0.34), lineWidth: LindoTokens.hairlineWidth)
                }
            }

            if let onClick, onRemove == nil {
                Button(action: onClick) {
                    pill
                        .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else if onRemove != nil {
                pill.frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
            } else {
                pill
            }
        }
    }
}

/// LD-USER-TITLE: Community user title tag with holographic/merchant treatment, auto-neutral in lightweight mode.
public struct LindoUserTitleTag: View {
    @Environment(\.lindoTheme) private var theme

    public let title: String
    public let merchantGroupTitle: Bool
    public let holographicOverride: Bool?

    public init(
        _ title: String,
        merchantGroupTitle: Bool = false,
        holographicOverride: Bool? = nil
    ) {
        self.title = title
        self.merchantGroupTitle = merchantGroupTitle
        self.holographicOverride = holographicOverride
    }

    public var body: some View {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !clean.isEmpty {
            let p = theme.palette
            let useHolo = !p.isLightweight && (holographicOverride ?? isLindoHolographicTitle(clean))
            if useHolo {
                let gradient = LinearGradient(
                    colors: p.isDark ? LindoCommunityTokens.holographicGradientDark : LindoCommunityTokens.holographicGradientLight,
                    startPoint: .leading,
                    endPoint: .trailing
                )
                Text(clean)
                    .font(theme.metaFont(12, weight: .medium))
                    .foregroundStyle(gradient)
                    .lineLimit(1)
                    .frame(maxWidth: 160, alignment: .leading)
            } else {
                let color: Color = {
                    if !p.isLightweight && merchantGroupTitle { return LindoCommunityTokens.goldGlowColor }
                    return p.isLightweight ? p.surface.inkTertiary : p.surface.inkSecondary
                }()
                Text(clean)
                    .font(theme.metaFont(12))
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .frame(maxWidth: 160, alignment: .leading)
            }
        }
    }
}

public enum LindoGrantedBadgeVariant: String, Sendable, Hashable {
    case icon, chip
}

/// LD-GRANTED-BADGE: Community granted badge (inline icon or bordered chip with gold/silver/bronze + `×N`).
public struct LindoGrantedBadge: View {
    @Environment(\.lindoTheme) private var theme

    public let name: String
    public let tier: LindoBadgeTier
    public let variant: LindoGrantedBadgeVariant
    public let iconName: String
    public let count: Int
    public let compact: Bool
    public let onClick: (() -> Void)?

    public init(
        _ name: String,
        tier: LindoBadgeTier = .bronze,
        variant: LindoGrantedBadgeVariant = .chip,
        iconName: String = "AwardBadge",
        count: Int = 1,
        compact: Bool = true,
        onClick: (() -> Void)? = nil
    ) {
        self.name = name
        self.tier = tier
        self.variant = variant
        self.iconName = iconName
        self.count = count
        self.compact = compact
        self.onClick = onClick
    }

    public var body: some View {
        let p = theme.palette
        if variant == .icon {
            let iconView = LindoIcon(iconName, size: 15, color: tier.color, accessibilityLabel: "\(name)（\(tier.label)）")
            if let onClick {
                Button(action: onClick) {
                    iconView
                        .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                iconView
            }
        } else {
            let r = p.radius(.xs)
            let chipView = HStack(spacing: 4) {
                LindoIcon(iconName, size: compact ? 13 : 15, color: tier.color)
                Text(name)
                    .font(theme.metaFont(compact ? 11.5 : 12, weight: .medium))
                    .foregroundStyle(p.surface.inkPrimary)
                    .lineLimit(1)
                if count > 1 {
                    Text("×\(count)")
                        .font(theme.metaFont(11.5, weight: .bold))
                        .foregroundStyle(tier.color)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, compact ? 7 : 9)
            .padding(.vertical, compact ? 3.5 : 4.5)
            .background(p.surface.cardSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
            }
            if let onClick {
                Button(action: onClick) {
                    chipView
                        .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                chipView
            }
        }
    }
}

/// Converts a non-negative duration in seconds into nanoseconds safely, guarding against
/// `NaN`, `+/-infinity`, negative durations, and values exceeding `3600s` before `UInt64` conversion.
public func lindoSafeDurationNanoseconds(_ seconds: Double) -> UInt64 {
    guard seconds.isFinite, seconds > 0 else { return 0 }
    let clamped = min(seconds, 3600)
    return UInt64((clamped * 1_000_000_000).rounded())
}

/// LD-REFRESH-BTN: Smooth spinning refresh button with transient success `Check` receipt.
///
/// Blocker #5 (`LD-211`): Functional refresh rotation stays active under `reduceMotion` by default
/// (`keepSpinOnReduceMotion = true`), while explicit `animated = false` or `keepSpinOnReduceMotion = false`
/// keeps it static. Changing `resetKey` immediately clears any transient `Check` receipt.
public struct LindoRefreshButton: View {
    @Environment(\.lindoTheme) private var theme
    @State private var angle: Double = 0
    @State private var wasSpinning = false
    @State private var showDone = false
    @State private var doneResetTask: Task<Void, Never>? = nil

    public let refreshing: Bool
    public let failed: Bool
    public let showSuccessCheck: Bool
    public let doneDurationSeconds: Double
    public let label: String
    public let enabled: Bool
    public let animated: Bool?
    public let keepSpinOnReduceMotion: Bool
    public let resetKey: Int
    public let size: LindoButtonSize
    public let iconName: String
    public let accessibilityId: String?
    public let onRefresh: () -> Void

    /// Creates a refresh button honoring `LD-211` functional spin semantics.
    public init(
        refreshing: Bool,
        failed: Bool = false,
        showSuccessCheck: Bool = true,
        doneDurationSeconds: Double = 1.15,
        label: String = "刷新",
        enabled: Bool = true,
        animated: Bool? = nil,
        keepSpinOnReduceMotion: Bool = true,
        resetKey: Int = 0,
        size: LindoButtonSize = .md,
        iconName: String = "Refresh",
        accessibilityId: String? = nil,
        onRefresh: @escaping () -> Void
    ) {
        self.refreshing = refreshing
        self.failed = failed
        self.showSuccessCheck = showSuccessCheck
        self.doneDurationSeconds = doneDurationSeconds
        self.label = label
        self.enabled = enabled
        self.animated = animated
        self.keepSpinOnReduceMotion = keepSpinOnReduceMotion
        self.resetKey = resetKey
        self.size = size
        self.iconName = iconName
        self.accessibilityId = accessibilityId
        self.onRefresh = onRefresh
    }

    /// Pure precedence resolver for `LD-211`:
    /// `(animated ?? defaultsLoadingAnimated) && (keepSpinOnReduceMotion || !reduceMotion)`.
    public static func resolvesAnimated(
        animated: Bool?,
        defaultsLoadingAnimated: Bool,
        keepSpinOnReduceMotion: Bool,
        reduceMotion: Bool
    ) -> Bool {
        let baseAnimated = animated ?? defaultsLoadingAnimated
        return baseAnimated && (keepSpinOnReduceMotion || !reduceMotion)
    }

    private var effectiveAnimated: Bool {
        Self.resolvesAnimated(
            animated: animated,
            defaultsLoadingAnimated: theme.defaults.loadingAnimated,
            keepSpinOnReduceMotion: keepSpinOnReduceMotion,
            reduceMotion: theme.reduceMotion
        )
    }

    private var shouldSpin: Bool {
        refreshing && effectiveAnimated
    }

    private func syncSpinMotion() {
        var tx = Transaction()
        tx.disablesAnimations = true
        withTransaction(tx) { angle = 0 }
        guard shouldSpin else { return }
        withAnimation(.linear(duration: LindoTokens.motionRefreshSpinSeconds).repeatForever(autoreverses: false)) {
            angle = 360
        }
    }

    public var body: some View {
        let r = theme.palette.radius(.xs)
        let resolvedIcon = iconName.isEmpty ? "Refresh" : iconName
        let iconSize: CGFloat = size == .sm ? 15 : 16
        Button(action: {
            if enabled && !refreshing { onRefresh() }
        }) {
            Group {
                if showDone {
                    LindoIcon("Check", size: iconSize, color: theme.palette.semantic.success)
                } else {
                    LindoIcon(resolvedIcon, size: iconSize, color: theme.palette.surface.inkSecondary)
                        .rotationEffect(.degrees(shouldSpin ? angle : 0))
                }
            }
            .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
            .contentShape(RoundedRectangle(cornerRadius: r, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled || refreshing)
        .opacity(enabled ? 1.0 : 0.45)
        .accessibilityLabel(showDone ? "已刷新" : (refreshing ? "正在刷新" : label))
        .lindoAccessibilityId(accessibilityId)
        .onAppear {
            if refreshing {
                wasSpinning = true
                showDone = false
            }
            syncSpinMotion()
        }
        .onChange(of: refreshing) { isNowRefreshing in
            doneResetTask?.cancel()
            doneResetTask = nil
            if isNowRefreshing {
                wasSpinning = true
                showDone = false
            } else if wasSpinning {
                wasSpinning = false
                if !failed && showSuccessCheck {
                    showDone = true
                    let durationNs = lindoSafeDurationNanoseconds(doneDurationSeconds)
                    doneResetTask = Task {
                        try? await Task.sleep(nanoseconds: durationNs)
                        guard !Task.isCancelled else { return }
                        await MainActor.run {
                            showDone = false
                            doneResetTask = nil
                        }
                    }
                }
            }
            syncSpinMotion()
        }
        .onChange(of: resetKey) { _ in
            doneResetTask?.cancel()
            doneResetTask = nil
            showDone = false
        }
        .onChange(of: effectiveAnimated) { _ in
            syncSpinMotion()
        }
        .onDisappear {
            doneResetTask?.cancel()
            doneResetTask = nil
        }
    }
}

public enum LindoCopyActionVariant: String, Sendable, Hashable {
    case icon, button
}

/// LD-COPY-ACTION: Behavioral copy trigger writing to system pasteboard and morphing to `Check` for 1.6s,
/// with optional dual-format copy popover (`secondaryText` / `secondaryLabel`).
public struct LindoCopyAction: View {
    @State private var copied = false
    @State private var menuOpen = false
    @State private var resetTask: Task<Void, Never>? = nil

    public let text: String
    public let label: String
    public let copiedLabel: String
    public let secondaryText: String?
    public let secondaryLabel: String
    public let variant: LindoCopyActionVariant
    public let iconName: String
    public let doneDurationSeconds: Double
    public let accessibilityId: String?
    public let onCopied: ((String) -> Void)?

    /// Creates a copy action trigger with optional secondary-format menu.
    public init(
        text: String,
        label: String = "复制",
        copiedLabel: String = "已复制",
        secondaryText: String? = nil,
        secondaryLabel: String = "复制备用格式",
        variant: LindoCopyActionVariant = .icon,
        iconName: String = "Copy",
        doneDurationSeconds: Double = 1.6,
        accessibilityId: String? = nil,
        onCopied: ((String) -> Void)? = nil
    ) {
        self.text = text
        self.label = label
        self.copiedLabel = copiedLabel
        self.secondaryText = secondaryText
        self.secondaryLabel = secondaryLabel
        self.variant = variant
        self.iconName = iconName
        self.doneDurationSeconds = doneDurationSeconds
        self.accessibilityId = accessibilityId
        self.onCopied = onCopied
    }

    private func triggerCopy(_ value: String) {
        resetTask?.cancel()
        LindoClipboard.copy(value)
        copied = true
        onCopied?(value)
        let durationNs = lindoSafeDurationNanoseconds(doneDurationSeconds)
        resetTask = Task {
            try? await Task.sleep(nanoseconds: durationNs)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                copied = false
                resetTask = nil
            }
        }
    }

    public var body: some View {
        let hasSecondary = !(secondaryText?.isEmpty ?? true)
        HStack(spacing: 0) {
            if variant == .button {
                LindoButton(
                    copied ? copiedLabel : label,
                    variant: .ghost,
                    size: .sm,
                    leadingIcon: copied ? "Check" : iconName,
                    action: { triggerCopy(text) }
                )
            } else {
                LindoIconButton(
                    iconName: copied ? "Check" : iconName,
                    label: copied ? copiedLabel : label,
                    size: .sm,
                    tone: copied ? .accent : .default,
                    action: { triggerCopy(text) }
                )
            }

            if hasSecondary, let secondaryText {
                LindoPopoverMenu(
                    isPresented: $menuOpen,
                    items: [
                        LindoMenuItem(id: "primary", label: label, iconName: iconName) {
                            triggerCopy(text)
                        },
                        LindoMenuItem(id: "secondary", label: secondaryLabel, iconName: "FileText") {
                            triggerCopy(secondaryText)
                        },
                    ]
                ) {
                    LindoIconButton(
                        iconName: "ChevronDown",
                        label: "更多复制格式",
                        size: .sm
                    ) {
                        menuOpen = true
                    }
                }
            }
        }
        .contextMenu {
            if hasSecondary, let secondaryText {
                Button(label) { triggerCopy(text) }
                Button(secondaryLabel) { triggerCopy(secondaryText) }
            }
        }
        .lindoAccessibilityId(accessibilityId)
        .onDisappear {
            resetTask?.cancel()
            resetTask = nil
        }
    }
}
