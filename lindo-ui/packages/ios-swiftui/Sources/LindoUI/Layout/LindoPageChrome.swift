// Lindo UI iOS / macOS SwiftUI — L3 Chrome: PageTopBar, SettingActionRow, MetricStrip, ReorderableList, AppIconTile (1:1 parity with Android Compose)
import SwiftUI

/// LD-TOP-BAR: Canonical page/pane top bar (`minHeight >= 52pt`, optional back button, subtitle, leading & trailing slots).
public struct LindoPageTopBar<Leading: View, Trailing: View>: View {
    @Environment(\.lindoTheme) private var theme

    public let title: String?
    public let subtitle: String?
    public let onBack: (() -> Void)?
    public let backLabel: String
    public let showDivider: Bool
    private let hasLeading: Bool
    private let hasTrailing: Bool
    private let leading: Leading
    private let trailing: Trailing

    public init(
        title: String? = nil,
        subtitle: String? = nil,
        onBack: (() -> Void)? = nil,
        backLabel: String = "返回",
        showDivider: Bool = true,
        @ViewBuilder leading: () -> Leading,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.subtitle = subtitle
        self.onBack = onBack
        self.backLabel = backLabel
        self.showDivider = showDivider
        self.hasLeading = Leading.self != EmptyView.self
        self.hasTrailing = Trailing.self != EmptyView.self
        self.leading = leading()
        self.trailing = trailing()
    }

    public init(
        title: String? = nil,
        subtitle: String? = nil,
        onBack: (() -> Void)? = nil,
        backLabel: String = "返回",
        showDivider: Bool = true
    ) where Leading == EmptyView, Trailing == EmptyView {
        self.init(
            title: title,
            subtitle: subtitle,
            onBack: onBack,
            backLabel: backLabel,
            showDivider: showDivider,
            leading: { EmptyView() },
            trailing: { EmptyView() }
        )
    }

    public var body: some View {
        let p = theme.palette
        let hasSub = !(subtitle?.isEmpty ?? true)

        VStack(spacing: 0) {
            HStack(spacing: 4) {
                if let onBack {
                    LindoIconButton(iconName: "ArrowLeft", label: backLabel, action: onBack)
                }
                if hasLeading { leading }
                VStack(alignment: .leading, spacing: hasSub ? 2 : 0) {
                    if let title, !title.isEmpty {
                        Text(title)
                            .font(theme.readingFont(17, weight: .semibold))
                            .foregroundStyle(p.surface.inkPrimary)
                            .lineLimit(1)
                    }
                    if hasSub, let subtitle {
                        Text(subtitle)
                            .font(theme.metaFont(12))
                            .foregroundStyle(p.surface.inkTertiary)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, alignment: .leading)

                if hasTrailing {
                    HStack(spacing: 2) { trailing }
                }
            }
            .frame(minHeight: 52)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(p.surface.canvas)

            if showDivider {
                LindoDivider(soft: true)
            }
        }
    }
}

/// LD-SETTING-ACTION: Flat setting/detail/navigation row.
/// Icon, description, value, trailing, chevron are ALL optional; auto-centers vertically when `description == nil`.
public struct LindoSettingActionRow<Trailing: View>: View {
    @Environment(\.lindoTheme) private var theme

    public let title: String
    public let iconName: String?
    public let description: String?
    public let value: String?
    public let showChevron: Bool?
    public let destructive: Bool
    public let enabled: Bool
    public let showDivider: Bool
    public let onClick: (() -> Void)?
    private let hasTrailing: Bool
    private let trailing: Trailing

    public init(
        _ title: String,
        iconName: String? = nil,
        description: String? = nil,
        value: String? = nil,
        showChevron: Bool? = nil,
        destructive: Bool = false,
        enabled: Bool = true,
        showDivider: Bool = true,
        onClick: (() -> Void)? = nil,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.iconName = iconName
        self.description = description
        self.value = value
        self.showChevron = showChevron
        self.destructive = destructive
        self.enabled = enabled
        self.showDivider = showDivider
        self.onClick = onClick
        self.hasTrailing = Trailing.self != EmptyView.self
        self.trailing = trailing()
    }

    public init(
        _ title: String,
        iconName: String? = nil,
        description: String? = nil,
        value: String? = nil,
        showChevron: Bool? = nil,
        destructive: Bool = false,
        enabled: Bool = true,
        showDivider: Bool = true,
        onClick: (() -> Void)? = nil
    ) where Trailing == EmptyView {
        self.init(
            title,
            iconName: iconName,
            description: description,
            value: value,
            showChevron: showChevron,
            destructive: destructive,
            enabled: enabled,
            showDivider: showDivider,
            onClick: onClick,
            trailing: { EmptyView() }
        )
    }

    public var body: some View {
        let p = theme.palette
        let hasDesc = !(description?.isEmpty ?? true)
        let chevron = showChevron ?? (onClick != nil && !hasTrailing)
        let inset: CGFloat = iconName != nil ? 50 : LindoTokens.pageHorizontalPadding

        let rowContent = HStack(alignment: hasDesc ? .top : .center, spacing: 14) {
            if let iconName {
                LindoIcon(iconName, size: 19, color: destructive ? p.semantic.danger : p.surface.inkSecondary)
                    .padding(.top, hasDesc ? 2 : 0)
            }
            VStack(alignment: .leading, spacing: hasDesc ? 2 : 0) {
                Text(title)
                    .font(theme.readingFont(15, weight: .medium))
                    .foregroundStyle(destructive ? p.semantic.danger : p.surface.inkPrimary)
                    .lineLimit(1)
                if hasDesc, let description {
                    Text(description)
                        .font(theme.metaFont(12))
                        .foregroundStyle(p.surface.inkTertiary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let value, !value.isEmpty {
                Text(value)
                    .font(theme.metaFont(12.5))
                    .foregroundStyle(p.surface.inkTertiary)
                    .lineLimit(1)
                    .frame(maxWidth: 160, alignment: .trailing)
            }
            if hasTrailing { trailing }
            if chevron {
                LindoIcon("ChevronRight", size: 14, color: p.surface.inkTertiary)
            }
        }
        .frame(minHeight: LindoTokens.settingRowMinHeight)
        .padding(.horizontal, LindoTokens.pageHorizontalPadding)
        .padding(.vertical, 12)
        .opacity(enabled ? 1.0 : 0.45)
        .contentShape(Rectangle())

        VStack(spacing: 0) {
            if let onClick {
                Button(action: { if enabled { onClick() } }) {
                    rowContent
                }
                .buttonStyle(.plain)
                .disabled(!enabled)
            } else {
                rowContent
            }

            if showDivider {
                LindoDivider(soft: true, insetStart: inset)
            }
        }
    }
}

public enum LindoMetricLayout: String, Sendable, Hashable {
    case inline, cells
}

public struct LindoMetricItem: Identifiable, Sendable {
    public let id: String
    public let label: String
    public let value: String
    public let iconName: String?

    public init(id: String, label: String, value: String, iconName: String? = nil) {
        self.id = id
        self.label = label
        self.value = value
        self.iconName = iconName
    }
}

/// LD-METRIC-STRIP: Tabular stat strip supporting `inline` dot-separated and equal-width `cells`.
public struct LindoMetricStrip: View {
    @Environment(\.lindoTheme) private var theme

    public let items: [LindoMetricItem]
    public let layout: LindoMetricLayout
    public let onSelectItem: ((LindoMetricItem) -> Void)?

    public init(
        items: [LindoMetricItem],
        layout: LindoMetricLayout = .cells,
        onSelectItem: ((LindoMetricItem) -> Void)? = nil
    ) {
        self.items = items
        self.layout = layout
        self.onSelectItem = onSelectItem
    }

    public var body: some View {
        let p = theme.palette
        if layout == .inline {
            LindoFlowLayout(horizontalSpacing: 8, verticalSpacing: 4) {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                    HStack(spacing: 6) {
                        if idx > 0 {
                            Text("·")
                                .font(theme.metaFont(12))
                                .foregroundStyle(p.surface.inkTertiary)
                        }
                        let itemView = HStack(spacing: 4) {
                            if let iconName = item.iconName {
                                LindoIcon(iconName, size: 13, color: p.surface.inkTertiary)
                            }
                            Text(item.value)
                                .font(theme.metaFont(12.5, weight: .semibold).monospacedDigit())
                                .foregroundStyle(p.surface.inkPrimary)
                            Text(item.label)
                                .font(theme.metaFont(12))
                                .foregroundStyle(p.surface.inkTertiary)
                        }
                        if let onSelectItem {
                            Button(action: { onSelectItem(item) }) {
                                itemView.contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        } else {
                            itemView
                        }
                    }
                }
            }
        } else {
            let r = p.radius(.sm)
            HStack(spacing: 8) {
                ForEach(items) { item in
                    let cellView = VStack(alignment: .leading, spacing: 2) {
                        Text(item.value)
                            .font(theme.readingFont(17, weight: .semibold).monospacedDigit())
                            .foregroundStyle(p.surface.inkPrimary)
                            .lineLimit(1)
                        HStack(spacing: 4) {
                            if let iconName = item.iconName {
                                LindoIcon(iconName, size: 12, color: p.surface.inkTertiary)
                            }
                            Text(item.label)
                                .font(theme.metaFont(12))
                                .foregroundStyle(p.surface.inkTertiary)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(p.surface.subtleSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
                    if let onSelectItem {
                        Button(action: { onSelectItem(item) }) {
                            cellView.contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    } else {
                        cellView
                    }
                }
            }
        }
    }
}

public struct LindoReorderableItem: Identifiable, Sendable, Equatable {
    public let id: String
    public let label: String
    public let description: String?
    public let iconName: String?
    public let hidden: Bool
    public let locked: Bool

    public init(
        id: String,
        label: String,
        description: String? = nil,
        iconName: String? = nil,
        hidden: Bool = false,
        locked: Bool = false
    ) {
        self.id = id
        self.label = label
        self.description = description
        self.iconName = iconName
        self.hidden = hidden
        self.locked = locked
    }
}

/// LD-REORDER-LIST: Accessible Up/Down + optional visibility toggle + reset reorderable list.
public struct LindoReorderableList: View {
    @Environment(\.lindoTheme) private var theme

    public let items: [LindoReorderableItem]
    public let onReorder: ([String]) -> Void
    public let onToggleVisibility: ((String) -> Void)?
    public let onReset: (() -> Void)?
    public let resetLabel: String

    public init(
        items: [LindoReorderableItem],
        onReorder: @escaping ([String]) -> Void,
        onToggleVisibility: ((String) -> Void)? = nil,
        onReset: (() -> Void)? = nil,
        resetLabel: String = "恢复默认顺序"
    ) {
        self.items = items
        self.onReorder = onReorder
        self.onToggleVisibility = onToggleVisibility
        self.onReset = onReset
        self.resetLabel = resetLabel
    }

    private func canMoveUp(at idx: Int) -> Bool {
        idx > 0 && idx < items.count && !items[idx].locked && !items[idx - 1].locked
    }

    private func canMoveDown(at idx: Int) -> Bool {
        idx >= 0 && idx < items.count - 1 && !items[idx].locked && !items[idx + 1].locked
    }

    private func move(from idx: Int, to target: Int) {
        guard target >= 0 && target < items.count else { return }
        guard !items[idx].locked && !items[target].locked else { return }
        var ids = items.map(\.id)
        ids.swapAt(idx, target)
        onReorder(ids)
    }

    public var body: some View {
        let p = theme.palette
        let r = p.radius(.sm)

        VStack(alignment: .trailing, spacing: 8) {
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                    if idx > 0 { LindoDivider(soft: true) }
                    let hasDesc = !(item.description?.isEmpty ?? true)
                    HStack(alignment: hasDesc ? .top : .center, spacing: 8) {
                        if let iconName = item.iconName {
                            LindoIcon(iconName, size: 16, color: p.surface.inkSecondary)
                                .padding(.top, hasDesc ? 4 : 0)
                        }
                        VStack(alignment: .leading, spacing: hasDesc ? 2 : 0) {
                            Text(item.label)
                                .font(theme.readingFont(14, weight: .medium))
                                .foregroundStyle(p.surface.inkPrimary)
                                .lineLimit(1)
                            if hasDesc, let description = item.description {
                                Text(description)
                                    .font(theme.metaFont(12))
                                    .foregroundStyle(p.surface.inkTertiary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        if let onToggleVisibility, !item.locked {
                            LindoIconButton(
                                iconName: item.hidden ? "EyeOff" : "Eye",
                                label: item.hidden ? "显示 \(item.label)" : "隐藏 \(item.label)",
                                size: .sm,
                                action: { onToggleVisibility(item.id) }
                            )
                        }
                        LindoIconButton(
                            iconName: "ChevronUp",
                            label: "上移 \(item.label)",
                            size: .sm,
                            enabled: canMoveUp(at: idx),
                            action: { move(from: idx, to: idx - 1) }
                        )
                        LindoIconButton(
                            iconName: "ChevronDown",
                            label: "下移 \(item.label)",
                            size: .sm,
                            enabled: canMoveDown(at: idx),
                            action: { move(from: idx, to: idx + 1) }
                        )
                    }
                    .frame(minHeight: LindoTokens.mobileMinHitTarget)
                    .padding(.leading, 12)
                    .padding(.trailing, 4)
                    .padding(.vertical, 4)
                    .opacity(item.hidden ? 0.55 : 1.0)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: r, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
            }

            if let onReset {
                LindoButton(resetLabel, variant: .ghost, size: .sm, leadingIcon: "Undo", action: onReset)
            }
        }
    }
}

/// LD-APP-ICON-TILE: Selectable app-icon tile supporting Brand v4 variants & custom artwork, square in lightweight mode.
public struct LindoAppIconTile<Artwork: View>: View {
    @Environment(\.lindoTheme) private var theme

    public let label: String?
    public let subtitle: String?
    public let badge: String?
    public let brandVariant: LindoBrandVariant
    public let iconSize: CGFloat
    public let selected: Bool
    public let onClick: (() -> Void)?
    private let hasArtwork: Bool
    private let artwork: Artwork

    public init(
        label: String? = nil,
        subtitle: String? = nil,
        badge: String? = nil,
        brandVariant: LindoBrandVariant = .auto,
        iconSize: CGFloat = 44,
        selected: Bool = false,
        onClick: (() -> Void)? = nil,
        @ViewBuilder artwork: () -> Artwork
    ) {
        self.label = label
        self.subtitle = subtitle
        self.badge = badge
        self.brandVariant = brandVariant
        self.iconSize = iconSize
        self.selected = selected
        self.onClick = onClick
        self.hasArtwork = Artwork.self != EmptyView.self
        self.artwork = artwork()
    }

    public init(
        label: String? = nil,
        subtitle: String? = nil,
        badge: String? = nil,
        brandVariant: LindoBrandVariant = .auto,
        iconSize: CGFloat = 44,
        selected: Bool = false,
        onClick: (() -> Void)? = nil
    ) where Artwork == EmptyView {
        self.init(
            label: label,
            subtitle: subtitle,
            badge: badge,
            brandVariant: brandVariant,
            iconSize: iconSize,
            selected: selected,
            onClick: onClick,
            artwork: { EmptyView() }
        )
    }

    public var body: some View {
        let p = theme.palette
        let tileRadius: CGFloat = p.isLightweight ? 0 : iconSize * 0.25
        let frameRadius = p.radius(.sm)

        let tileBody = VStack(spacing: 6) {
            ZStack(alignment: .bottomTrailing) {
                ZStack {
                    p.surface.subtleSurface
                    if hasArtwork {
                        artwork
                    } else {
                        LindoBrandMark(variant: brandVariant, size: iconSize)
                    }
                }
                .frame(width: iconSize, height: iconSize)
                .clipShape(RoundedRectangle(cornerRadius: tileRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: tileRadius, style: .continuous)
                        .stroke(selected ? p.accent : p.surface.hairline, lineWidth: selected ? 1.5 : LindoTokens.hairlineWidth)
                }

                if selected {
                    ZStack {
                        Circle().fill(p.accent)
                        LindoIcon("Check", size: 10, color: p.publishFg)
                    }
                    .frame(width: 15, height: 15)
                    .padding(2)
                }
            }

            if !(label?.isEmpty ?? true) || !(badge?.isEmpty ?? true) {
                HStack(spacing: 4) {
                    if let label, !label.isEmpty {
                        Text(label)
                            .font(theme.metaFont(12, weight: .medium))
                            .foregroundStyle(selected ? p.surface.inkPrimary : p.surface.inkSecondary)
                            .lineLimit(1)
                    }
                    if let badge, !badge.isEmpty {
                        LindoBadge(tone: .accent, text: badge)
                    }
                }
            }

            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(theme.metaFont(11.5))
                    .foregroundStyle(p.surface.inkTertiary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(selected ? p.surface.selectedRowBg : .clear, in: RoundedRectangle(cornerRadius: frameRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: frameRadius, style: .continuous)
                .stroke(selected ? p.accent.opacity(0.45) : .clear, lineWidth: LindoTokens.hairlineWidth)
        }
        .contentShape(Rectangle())

        if let onClick {
            Button(action: onClick) {
                tileBody
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
        } else {
            tileBody
        }
    }
}
