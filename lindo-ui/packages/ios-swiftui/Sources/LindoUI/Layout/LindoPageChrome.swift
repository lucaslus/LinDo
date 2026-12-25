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
/// Icon, description, value, badge, update dot, trailing, chevron are ALL optional; auto-centers vertically when `description == nil`.
public struct LindoSettingActionRow<Trailing: View>: View {
    @Environment(\.lindoTheme) private var theme

    public let title: String
    public let iconName: String?
    public let description: String?
    public let value: String?
    public let badgeText: String?
    public let dot: Bool
    public let highlightValue: Bool
    public let valueColor: Color?
    public let showChevron: Bool?
    public let destructive: Bool
    public let enabled: Bool
    public let showDivider: Bool
    public let accessibilityId: String?
    public let onClick: (() -> Void)?
    private let hasTrailing: Bool
    private let trailing: Trailing

    public init(
        _ title: String,
        iconName: String? = nil,
        description: String? = nil,
        value: String? = nil,
        badgeText: String? = nil,
        dot: Bool = false,
        highlightValue: Bool = false,
        valueColor: Color? = nil,
        showChevron: Bool? = nil,
        destructive: Bool = false,
        enabled: Bool = true,
        showDivider: Bool = true,
        accessibilityId: String? = nil,
        onClick: (() -> Void)? = nil,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.iconName = iconName
        self.description = description
        self.value = value
        self.badgeText = badgeText
        self.dot = dot
        self.highlightValue = highlightValue
        self.valueColor = valueColor
        self.showChevron = showChevron
        self.destructive = destructive
        self.enabled = enabled
        self.showDivider = showDivider
        self.accessibilityId = accessibilityId
        self.onClick = onClick
        self.hasTrailing = Trailing.self != EmptyView.self
        self.trailing = trailing()
    }

    public init(
        _ title: String,
        iconName: String? = nil,
        description: String? = nil,
        value: String? = nil,
        badgeText: String? = nil,
        dot: Bool = false,
        highlightValue: Bool = false,
        valueColor: Color? = nil,
        showChevron: Bool? = nil,
        destructive: Bool = false,
        enabled: Bool = true,
        showDivider: Bool = true,
        accessibilityId: String? = nil,
        onClick: (() -> Void)? = nil
    ) where Trailing == EmptyView {
        self.init(
            title,
            iconName: iconName,
            description: description,
            value: value,
            badgeText: badgeText,
            dot: dot,
            highlightValue: highlightValue,
            valueColor: valueColor,
            showChevron: showChevron,
            destructive: destructive,
            enabled: enabled,
            showDivider: showDivider,
            accessibilityId: accessibilityId,
            onClick: onClick,
            trailing: { EmptyView() }
        )
    }

    public var body: some View {
        let p = theme.palette
        let hasDesc = !(description?.isEmpty ?? true)
        let chevron = showChevron ?? (onClick != nil && !hasTrailing)
        let inset: CGFloat = iconName != nil ? 50 : LindoTokens.pageHorizontalPadding
        let resolvedValueColor: Color = valueColor ?? (highlightValue ? p.accent : p.surface.inkTertiary)

        let rowContent = HStack(alignment: hasDesc ? .top : .center, spacing: 14) {
            if let iconName {
                LindoIcon(iconName, size: 19, color: destructive ? p.semantic.danger : p.surface.inkSecondary)
                    .padding(.top, hasDesc ? 2 : 0)
            }
            VStack(alignment: .leading, spacing: hasDesc ? 2 : 0) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(theme.readingFont(15, weight: .medium))
                        .foregroundStyle(destructive ? p.semantic.danger : p.surface.inkPrimary)
                        .lineLimit(1)
                    if let badgeText, !badgeText.isEmpty {
                        LindoBadge(tone: .accent, text: badgeText)
                    }
                }
                if hasDesc, let description {
                    Text(description)
                        .font(theme.metaFont(12))
                        .foregroundStyle(p.surface.inkTertiary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if dot {
                LindoBadge(kind: .dot, tone: .accent)
            }

            if let value, !value.isEmpty {
                Text(value)
                    .font(theme.metaFont(12.5, weight: highlightValue ? .medium : .regular))
                    .foregroundStyle(resolvedValueColor)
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
        .lindoAccessibilityId(accessibilityId)
    }
}

/// Layout mode for `LindoMetricStrip`.
public enum LindoMetricLayout: String, Sendable, Equatable, Hashable, CaseIterable {
    case inline
    case cells
    case wrapGrid = "wrap-grid"
    case scroll
}

public struct LindoMetricItem: Identifiable, Sendable, Equatable {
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

/// LD-METRIC-STRIP: Tabular stat strip supporting `inline`, equal-width `cells`, responsive `wrap-grid`,
/// and horizontally scrollable `scroll` layouts.
public struct LindoMetricStrip: View {
    @Environment(\.lindoTheme) private var theme

    public let items: [LindoMetricItem]
    public let layout: LindoMetricLayout
    public let columns: Int
    public let accessibilityId: String?
    public let onSelectItem: ((LindoMetricItem) -> Void)?

    public init(
        items: [LindoMetricItem],
        layout: LindoMetricLayout = .cells,
        columns: Int = 3,
        accessibilityId: String? = nil,
        onSelectItem: ((LindoMetricItem) -> Void)? = nil
    ) {
        self.items = items
        self.layout = layout
        self.columns = max(1, columns)
        self.accessibilityId = accessibilityId
        self.onSelectItem = onSelectItem
    }

    @ViewBuilder
    private func cellCard(_ item: LindoMetricItem, minWidth: CGFloat? = nil) -> some View {
        let p = theme.palette
        let r = p.radius(.sm)
        let card = VStack(alignment: .leading, spacing: 2) {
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
        .frame(minWidth: minWidth, maxWidth: minWidth == nil ? .infinity : nil, minHeight: LindoTokens.mobileMinHitTarget, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(p.surface.subtleSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))

        if let onSelectItem {
            Button(action: { onSelectItem(item) }) {
                card.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            card
        }
    }

    public var body: some View {
        let p = theme.palette
        Group {
            switch layout {
            case .inline:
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
                                    itemView
                                        .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            } else {
                                itemView
                            }
                        }
                    }
                }
            case .cells:
                HStack(spacing: 8) {
                    ForEach(items) { item in
                        cellCard(item)
                    }
                }
            case .wrapGrid:
                let cols = Array(repeating: GridItem(.flexible(minimum: 88), spacing: 8), count: min(columns, max(1, items.count)))
                LazyVGrid(columns: cols, spacing: 8) {
                    ForEach(items) { item in
                        cellCard(item)
                    }
                }
            case .scroll:
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(items) { item in
                            cellCard(item, minWidth: 76)
                        }
                    }
                }
            }
        }
        .lindoAccessibilityId(accessibilityId)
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

/// LD-REORDER-LIST: Accessible Up/Down + 6-dot drag handle reorder + optional visibility toggle + dirty-aware reset.
public struct LindoReorderableList: View {
    @Environment(\.lindoTheme) private var theme
    @State private var draggingId: String? = nil
    @State private var dragOffsetY: CGFloat = 0
    @State private var lastStepTranslationY: CGFloat = 0

    public let items: [LindoReorderableItem]
    public let showDragHandle: Bool
    public let showResetOnlyWhenDirty: Bool
    public let isDirty: Bool
    public let onReorder: ([String]) -> Void
    public let onToggleVisibility: ((String) -> Void)?
    public let onReset: (() -> Void)?
    public let resetLabel: String
    public let accessibilityId: String?

    public init(
        items: [LindoReorderableItem],
        showDragHandle: Bool = true,
        showResetOnlyWhenDirty: Bool = false,
        isDirty: Bool = false,
        onReorder: @escaping ([String]) -> Void,
        onToggleVisibility: ((String) -> Void)? = nil,
        onReset: (() -> Void)? = nil,
        resetLabel: String = "恢复默认顺序",
        accessibilityId: String? = nil
    ) {
        self.items = items
        self.showDragHandle = showDragHandle
        self.showResetOnlyWhenDirty = showResetOnlyWhenDirty
        self.isDirty = isDirty
        self.onReorder = onReorder
        self.onToggleVisibility = onToggleVisibility
        self.onReset = onReset
        self.resetLabel = resetLabel
        self.accessibilityId = accessibilityId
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

    private var sixDotGrip: some View {
        let dotColor = theme.palette.surface.inkTertiary
        return VStack(spacing: 3) {
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: 3) {
                    Circle().fill(dotColor).frame(width: 2.5, height: 2.5)
                    Circle().fill(dotColor).frame(width: 2.5, height: 2.5)
                }
            }
        }
        .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
        .contentShape(Rectangle())
    }

    public var body: some View {
        let p = theme.palette
        let r = p.radius(.sm)
        let shouldShowReset = onReset != nil && (!showResetOnlyWhenDirty || isDirty)

        VStack(alignment: .trailing, spacing: 8) {
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                    if idx > 0 { LindoDivider(soft: true) }
                    let hasDesc = !(item.description?.isEmpty ?? true)
                    let isDragging = draggingId == item.id
                    HStack(alignment: hasDesc ? .top : .center, spacing: 8) {
                        if showDragHandle && !item.locked {
                            sixDotGrip
                                .gesture(
                                    DragGesture(minimumDistance: 4)
                                        .onChanged { value in
                                            if draggingId != item.id {
                                                draggingId = item.id
                                                lastStepTranslationY = 0
                                            }
                                            guard let currentIdx = items.firstIndex(where: { $0.id == item.id }) else { return }
                                            let delta = value.translation.height - lastStepTranslationY
                                            if delta <= -32 && canMoveUp(at: currentIdx) {
                                                move(from: currentIdx, to: currentIdx - 1)
                                                lastStepTranslationY -= 32
                                            } else if delta >= 32 && canMoveDown(at: currentIdx) {
                                                move(from: currentIdx, to: currentIdx + 1)
                                                lastStepTranslationY += 32
                                            }
                                            dragOffsetY = value.translation.height - lastStepTranslationY
                                        }
                                        .onEnded { _ in
                                            draggingId = nil
                                            dragOffsetY = 0
                                            lastStepTranslationY = 0
                                        }
                                )
                                .accessibilityLabel("拖动排序 \(item.label)")
                        }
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
                    .padding(.leading, showDragHandle && !item.locked ? 6 : 12)
                    .padding(.trailing, 4)
                    .padding(.vertical, 4)
                    .background(isDragging ? p.surface.selectedRowBg : .clear)
                    .offset(y: isDragging ? min(20, max(-20, dragOffsetY * 0.4)) : 0)
                    .opacity(item.hidden ? 0.55 : 1.0)
                    .accessibilityAction(named: "上移") {
                        if canMoveUp(at: idx) { move(from: idx, to: idx - 1) }
                    }
                    .accessibilityAction(named: "下移") {
                        if canMoveDown(at: idx) { move(from: idx, to: idx + 1) }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: r, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
            }

            if shouldShowReset, let onReset {
                LindoButton(resetLabel, variant: .ghost, size: .sm, leadingIcon: "Undo", action: onReset)
            }
        }
        .lindoAccessibilityId(accessibilityId)
    }
}

/// LD-APP-ICON-TILE: Selectable app-icon tile supporting Brand v4 variants, dual-layer image artwork
/// (`baseImageUrl` + `expressionImageUrl`), `respectHideMascot`, `systemDark` preview, and custom artwork.
public struct LindoAppIconTile<Artwork: View>: View {
    @Environment(\.lindoTheme) private var theme

    public let label: String?
    public let subtitle: String?
    public let badge: String?
    public let brandVariant: LindoBrandVariant
    public let baseImageUrl: String?
    public let expressionImageUrl: String?
    public let respectHideMascot: Bool
    public let systemDark: Bool?
    public let iconSize: CGFloat
    public let selected: Bool
    public let accessibilityId: String?
    public let onClick: (() -> Void)?
    private let hasArtwork: Bool
    private let artwork: Artwork

    public init(
        label: String? = nil,
        subtitle: String? = nil,
        badge: String? = nil,
        brandVariant: LindoBrandVariant = .auto,
        baseImageUrl: String? = nil,
        expressionImageUrl: String? = nil,
        respectHideMascot: Bool = false,
        systemDark: Bool? = nil,
        iconSize: CGFloat = 44,
        selected: Bool = false,
        accessibilityId: String? = nil,
        onClick: (() -> Void)? = nil,
        @ViewBuilder artwork: () -> Artwork
    ) {
        self.label = label
        self.subtitle = subtitle
        self.badge = badge
        self.brandVariant = brandVariant
        self.baseImageUrl = baseImageUrl
        self.expressionImageUrl = expressionImageUrl
        self.respectHideMascot = respectHideMascot
        self.systemDark = systemDark
        self.iconSize = iconSize
        self.selected = selected
        self.accessibilityId = accessibilityId
        self.onClick = onClick
        self.hasArtwork = Artwork.self != EmptyView.self
        self.artwork = artwork()
    }

    public init(
        label: String? = nil,
        subtitle: String? = nil,
        badge: String? = nil,
        brandVariant: LindoBrandVariant = .auto,
        baseImageUrl: String? = nil,
        expressionImageUrl: String? = nil,
        respectHideMascot: Bool = false,
        systemDark: Bool? = nil,
        iconSize: CGFloat = 44,
        selected: Bool = false,
        accessibilityId: String? = nil,
        onClick: (() -> Void)? = nil
    ) where Artwork == EmptyView {
        self.init(
            label: label,
            subtitle: subtitle,
            badge: badge,
            brandVariant: brandVariant,
            baseImageUrl: baseImageUrl,
            expressionImageUrl: expressionImageUrl,
            respectHideMascot: respectHideMascot,
            systemDark: systemDark,
            iconSize: iconSize,
            selected: selected,
            accessibilityId: accessibilityId,
            onClick: onClick,
            artwork: { EmptyView() }
        )
    }

    private var resolvedBrandVariant: LindoBrandVariant {
        if brandVariant != .auto { return brandVariant }
        if let systemDark {
            return systemDark ? .amberDawn : .ivoryGlass
        }
        return .auto
    }

    public var body: some View {
        let p = theme.palette
        let tileRadius: CGFloat = p.isLightweight ? 0 : iconSize * 0.25
        let frameRadius = p.radius(.sm)
        let baseURL = baseImageUrl.flatMap { $0.isEmpty ? nil : URL(string: $0) }
        let exprURL = (!respectHideMascot ? expressionImageUrl : nil).flatMap { $0.isEmpty ? nil : URL(string: $0) }

        let tileBody = VStack(spacing: 6) {
            ZStack(alignment: .bottomTrailing) {
                ZStack {
                    p.surface.subtleSurface
                    if hasArtwork {
                        artwork
                    } else if let baseURL {
                        ZStack {
                            AsyncImage(url: baseURL) { phase in
                                if case .success(let img) = phase {
                                    img.resizable().scaledToFill()
                                } else {
                                    LindoBrandMark(variant: resolvedBrandVariant, size: iconSize)
                                }
                            }
                            if let exprURL {
                                AsyncImage(url: exprURL) { phase in
                                    if case .success(let img) = phase {
                                        img.resizable().scaledToFit()
                                    }
                                }
                            }
                        }
                    } else {
                        LindoBrandMark(variant: resolvedBrandVariant, size: iconSize)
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

        Group {
            if let onClick {
                Button(action: onClick) {
                    tileBody
                        .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            } else {
                tileBody
            }
        }
        .lindoAccessibilityId(accessibilityId)
    }
}
