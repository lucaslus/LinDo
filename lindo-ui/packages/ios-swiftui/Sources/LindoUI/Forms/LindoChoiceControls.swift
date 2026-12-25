// Lindo UI iOS / macOS SwiftUI — L2 Forms: SegmentedControl, RadioGroup, DiscreteSlider, ThemeSwatchPicker (1:1 parity with Android Compose)
import SwiftUI

/// Layout mode for `LindoSegmentedControl`.
public enum LindoSegmentedLayout: String, Sendable, Equatable, Hashable, CaseIterable {
    case inline
    case grid
}

/// Option descriptor for `LindoSegmentedControl`.
public struct LindoSegmentOption<Value: Hashable & Sendable>: Identifiable, Sendable, Equatable {
    public let value: Value
    public let label: String
    public let iconName: String?
    public let symbolText: String?
    public let badgeText: String?
    public let enabled: Bool
    public var id: Value { value }

    public init(
        value: Value,
        label: String,
        iconName: String? = nil,
        symbolText: String? = nil,
        badgeText: String? = nil,
        enabled: Bool = true
    ) {
        self.value = value
        self.label = label
        self.iconName = iconName
        self.symbolText = symbolText
        self.badgeText = badgeText
        self.enabled = enabled
    }
}

/// LD-SEGMENT: Single canonical segmented track (2-5 exclusive modes) supporting `inline`, wrapping, `grid`,
/// and optional per-option `optionVisual` custom preview slot.
public struct LindoSegmentedControl<Value: Hashable & Sendable, OptionVisual: View>: View {
    @Environment(\.lindoTheme) private var theme

    public let options: [LindoSegmentOption<Value>]
    @Binding public var selected: Value
    public let fullWidth: Bool
    public let layout: LindoSegmentedLayout
    public let columns: Int
    public let wrap: Bool
    public let accessibilityId: String?
    public let onSelect: ((Value) -> Void)?
    private let hasOptionVisual: Bool
    private let optionVisual: ((LindoSegmentOption<Value>, Bool) -> OptionVisual)?

    /// Creates a segmented control with a custom per-option visual preview builder.
    public init(
        options: [LindoSegmentOption<Value>],
        selected: Binding<Value>,
        fullWidth: Bool = false,
        layout: LindoSegmentedLayout = .inline,
        columns: Int = 2,
        wrap: Bool = false,
        accessibilityId: String? = nil,
        onSelect: ((Value) -> Void)? = nil,
        @ViewBuilder optionVisual: @escaping (LindoSegmentOption<Value>, Bool) -> OptionVisual
    ) {
        self.options = options
        self._selected = selected
        self.fullWidth = fullWidth
        self.layout = layout
        self.columns = max(1, columns)
        self.wrap = wrap
        self.accessibilityId = accessibilityId
        self.onSelect = onSelect
        self.hasOptionVisual = OptionVisual.self != EmptyView.self
        self.optionVisual = optionVisual
    }

    /// Creates a standard segmented control without custom per-option visual views.
    public init(
        options: [LindoSegmentOption<Value>],
        selected: Binding<Value>,
        fullWidth: Bool = false,
        layout: LindoSegmentedLayout = .inline,
        columns: Int = 2,
        wrap: Bool = false,
        accessibilityId: String? = nil,
        onSelect: ((Value) -> Void)? = nil
    ) where OptionVisual == EmptyView {
        self.options = options
        self._selected = selected
        self.fullWidth = fullWidth
        self.layout = layout
        self.columns = max(1, columns)
        self.wrap = wrap
        self.accessibilityId = accessibilityId
        self.onSelect = onSelect
        self.hasOptionVisual = false
        self.optionVisual = nil
    }

    @ViewBuilder
    private func segmentButton(_ opt: LindoSegmentOption<Value>, expandWidth: Bool) -> some View {
        let p = theme.palette
        let r = p.radius(.xs)
        let active = opt.value == selected
        let fg = active ? p.activeChipFg : p.surface.inkSecondary

        Button(action: {
            guard opt.enabled else { return }
            selected = opt.value
            onSelect?(opt.value)
        }) {
            HStack(spacing: 5) {
                if hasOptionVisual, let optionVisual {
                    optionVisual(opt, active)
                } else if let iconName = opt.iconName {
                    LindoIcon(iconName, size: 14, color: fg)
                } else if let symbolText = opt.symbolText, !symbolText.isEmpty {
                    Text(symbolText)
                        .font(theme.metaFont(12, weight: .semibold))
                        .foregroundStyle(fg)
                }
                Text(opt.label)
                    .font(theme.chromeFont(13, weight: active ? .semibold : .regular))
                    .foregroundStyle(fg)
                    .lineLimit(1)
                if let badgeText = opt.badgeText, !badgeText.isEmpty {
                    Text(badgeText)
                        .font(theme.metaFont(11.5))
                        .foregroundStyle(active ? p.accent : p.surface.inkTertiary)
                }
            }
            .frame(maxWidth: expandWidth ? .infinity : nil, minHeight: LindoTokens.mobileMinHitTarget)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(active ? p.activeChipBg : .clear, in: RoundedRectangle(cornerRadius: r, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!opt.enabled)
        .opacity(opt.enabled ? 1.0 : 0.45)
        .accessibilityAddTraits(active ? [.isSelected] : [])
    }

    public var body: some View {
        let p = theme.palette
        let r = p.radius(.xs)

        Group {
            if layout == .grid {
                let gridColumns = Array(repeating: GridItem(.flexible(), spacing: 4), count: columns)
                LazyVGrid(columns: gridColumns, spacing: 4) {
                    ForEach(options) { opt in
                        segmentButton(opt, expandWidth: true)
                    }
                }
            } else if wrap {
                LindoFlowLayout(horizontalSpacing: 4, verticalSpacing: 4) {
                    ForEach(options) { opt in
                        segmentButton(opt, expandWidth: false)
                    }
                }
            } else {
                HStack(spacing: 2) {
                    ForEach(options) { opt in
                        segmentButton(opt, expandWidth: fullWidth)
                    }
                }
            }
        }
        .padding(2)
        .frame(maxWidth: (fullWidth || layout == .grid) ? .infinity : nil)
        .background(p.surface.subtleSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
        }
        .lindoAccessibilityId(accessibilityId)
    }
}

public enum LindoRadioIndicator: String, Sendable, Hashable {
    case radio, check
}

public struct LindoRadioOption<Value: Hashable & Sendable>: Identifiable, Sendable {
    public let value: Value
    public let label: String
    /// Optional description; when omitted, the row auto-centers vertically for a crisp single-line look.
    public let description: String?
    public let enabled: Bool
    public var id: Value { value }

    public init(value: Value, label: String, description: String? = nil, enabled: Bool = true) {
        self.value = value
        self.label = label
        self.description = description
        self.enabled = enabled
    }
}

/// LD-RADIO-GROUP: Flat hairline-separated exclusive radio rows replacing nested cards inside modals.
/// Automatically centers vertically (`.center`) when `description == nil`, and top-aligns when present.
public struct LindoRadioGroup<Value: Hashable & Sendable>: View {
    @Environment(\.lindoTheme) private var theme

    public let options: [LindoRadioOption<Value>]
    @Binding public var selected: Value
    public let indicator: LindoRadioIndicator
    public let showDividers: Bool
    public let dense: Bool
    public let onSelect: ((Value) -> Void)?

    public init(
        options: [LindoRadioOption<Value>],
        selected: Binding<Value>,
        indicator: LindoRadioIndicator = .radio,
        showDividers: Bool = true,
        dense: Bool = false,
        onSelect: ((Value) -> Void)? = nil
    ) {
        self.options = options
        self._selected = selected
        self.indicator = indicator
        self.showDividers = showDividers
        self.dense = dense
        self.onSelect = onSelect
    }

    public var body: some View {
        let p = theme.palette
        VStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.element.id) { idx, opt in
                if showDividers && idx > 0 {
                    LindoDivider(soft: true)
                }
                let active = opt.value == selected
                let hasDesc = !(opt.description?.isEmpty ?? true)

                Button(action: {
                    guard opt.enabled else { return }
                    selected = opt.value
                    onSelect?(opt.value)
                }) {
                    HStack(alignment: hasDesc ? .top : .center, spacing: 12) {
                        if indicator == .radio {
                            ZStack {
                                Circle()
                                    .stroke(active ? p.accent : p.surface.inkTertiary, lineWidth: 1.5)
                                    .frame(width: 16, height: 16)
                                if active {
                                    Circle()
                                        .fill(p.accent)
                                        .frame(width: 8, height: 8)
                                }
                            }
                            .padding(.top, hasDesc ? 2 : 0)
                        }

                        VStack(alignment: .leading, spacing: hasDesc ? 2 : 0) {
                            Text(opt.label)
                                .font(theme.readingFont(14, weight: .medium))
                                .foregroundStyle(
                                    (indicator == .check && active)
                                        ? p.activeChipFg
                                        : (active ? p.surface.inkPrimary : p.surface.inkBody)
                                )
                            if hasDesc, let description = opt.description {
                                Text(description)
                                    .font(theme.metaFont(12))
                                    .foregroundStyle(p.surface.inkTertiary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        if indicator == .check && active {
                            LindoIcon("Check", size: 15, color: p.accent)
                        }
                    }
                    .frame(minHeight: dense ? 42 : (hasDesc ? 52 : LindoTokens.mobileMinHitTarget))
                    .padding(.horizontal, 12)
                    .padding(.vertical, dense ? 8 : 10)
                    .background(active ? p.surface.selectedRowBg : .clear)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!opt.enabled)
                .opacity(opt.enabled ? 1.0 : 0.45)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

public struct LindoDiscreteStep: Sendable, Hashable, Identifiable {
    public let value: CGFloat
    public let label: String
    public var id: String { "\(value)_\(label)" }

    public init(value: CGFloat, label: String) {
        self.value = value
        self.label = label
    }
}

/// LD-SLIDER: Ordered discrete slider (live local preview during drag, global commit on release,
/// optional discrete tick dots, edge labels, and live `previewContent` slot).
public struct LindoDiscreteSlider<PreviewContent: View>: View {
    @Environment(\.lindoTheme) private var theme
    @State private var sliderIndex: Double = 0
    @State private var isDragging = false

    public let steps: [LindoDiscreteStep]
    public let value: CGFloat
    public let label: String?
    public let showLabels: Bool
    public let showTicks: Bool
    public let startLabel: String?
    public let endLabel: String?
    public let enabled: Bool
    public let accessibilityId: String?
    public let onPreviewChange: ((CGFloat) -> Void)?
    public let onCommit: (CGFloat) -> Void
    private let hasPreviewContent: Bool
    private let previewContent: ((CGFloat) -> PreviewContent)?

    /// Creates a discrete slider with a live preview view driven by the active/dragged value.
    public init(
        steps: [LindoDiscreteStep],
        value: CGFloat,
        label: String? = nil,
        showLabels: Bool = true,
        showTicks: Bool = true,
        startLabel: String? = nil,
        endLabel: String? = nil,
        enabled: Bool = true,
        accessibilityId: String? = nil,
        onPreviewChange: ((CGFloat) -> Void)? = nil,
        onCommit: @escaping (CGFloat) -> Void,
        @ViewBuilder previewContent: @escaping (CGFloat) -> PreviewContent
    ) {
        self.steps = steps
        self.value = value
        self.label = label
        self.showLabels = showLabels
        self.showTicks = showTicks
        self.startLabel = startLabel
        self.endLabel = endLabel
        self.enabled = enabled
        self.accessibilityId = accessibilityId
        self.onPreviewChange = onPreviewChange
        self.onCommit = onCommit
        self.hasPreviewContent = PreviewContent.self != EmptyView.self
        self.previewContent = previewContent
    }

    /// Creates a standard discrete slider without a custom preview slot.
    public init(
        steps: [LindoDiscreteStep],
        value: CGFloat,
        label: String? = nil,
        showLabels: Bool = true,
        showTicks: Bool = true,
        startLabel: String? = nil,
        endLabel: String? = nil,
        enabled: Bool = true,
        accessibilityId: String? = nil,
        onPreviewChange: ((CGFloat) -> Void)? = nil,
        onCommit: @escaping (CGFloat) -> Void
    ) where PreviewContent == EmptyView {
        self.steps = steps
        self.value = value
        self.label = label
        self.showLabels = showLabels
        self.showTicks = showTicks
        self.startLabel = startLabel
        self.endLabel = endLabel
        self.enabled = enabled
        self.accessibilityId = accessibilityId
        self.onPreviewChange = onPreviewChange
        self.onCommit = onCommit
        self.hasPreviewContent = false
        self.previewContent = nil
    }

    private func closestIndex(for target: CGFloat) -> Int {
        guard !steps.isEmpty else { return 0 }
        var best = 0
        var bestDiff = abs(steps[0].value - target)
        for i in 1..<steps.count {
            let diff = abs(steps[i].value - target)
            if diff < bestDiff {
                bestDiff = diff
                best = i
            }
        }
        return best
    }

    public var body: some View {
        let p = theme.palette
        if !steps.isEmpty {
            let maxIdx = max(1, steps.count - 1)
            let activeIdx = min(steps.count - 1, max(0, Int(sliderIndex.rounded())))
            let liveValue = steps[activeIdx].value

            VStack(alignment: .leading, spacing: 6) {
                if let label, !label.isEmpty {
                    Text(label)
                        .font(theme.metaFont(12.5, weight: .medium))
                        .foregroundStyle(p.surface.inkSecondary)
                }

                if hasPreviewContent, let previewContent {
                    previewContent(liveValue)
                }

                HStack(spacing: 8) {
                    if let startLabel, !startLabel.isEmpty {
                        Text(startLabel)
                            .font(theme.metaFont(12, weight: .medium))
                            .foregroundStyle(p.surface.inkSecondary)
                    }

                    VStack(spacing: 2) {
                        Slider(
                            value: $sliderIndex,
                            in: 0...Double(maxIdx),
                            step: 1,
                            onEditingChanged: { editing in
                                isDragging = editing
                                let idx = min(steps.count - 1, max(0, Int(sliderIndex.rounded())))
                                if !editing {
                                    onCommit(steps[idx].value)
                                }
                            }
                        )
                        .tint(p.accent)
                        .disabled(!enabled)
                        .onChange(of: sliderIndex) { next in
                            let idx = min(steps.count - 1, max(0, Int(next.rounded())))
                            if isDragging {
                                onPreviewChange?(steps[idx].value)
                            }
                        }

                        if showTicks && steps.count > 1 {
                            HStack(spacing: 0) {
                                ForEach(Array(steps.enumerated()), id: \.element.id) { idx, _ in
                                    Circle()
                                        .fill(idx <= activeIdx ? p.accent : p.surface.inkTertiary.opacity(0.45))
                                        .frame(width: idx == activeIdx ? 6 : 4, height: idx == activeIdx ? 6 : 4)
                                    if idx < steps.count - 1 {
                                        Spacer(minLength: 0)
                                    }
                                }
                            }
                            .padding(.horizontal, 10)
                            .accessibilityHidden(true)
                        }
                    }

                    if let endLabel, !endLabel.isEmpty {
                        Text(endLabel)
                            .font(theme.metaFont(12, weight: .medium))
                            .foregroundStyle(p.surface.inkSecondary)
                    }
                }

                if showLabels {
                    HStack {
                        ForEach(Array(steps.enumerated()), id: \.element.id) { idx, step in
                            let current = idx == activeIdx
                            Button(action: {
                                guard enabled else { return }
                                sliderIndex = Double(idx)
                                onPreviewChange?(step.value)
                                onCommit(step.value)
                            }) {
                                Text(step.label)
                                    .font(theme.metaFont(12, weight: current ? .semibold : .regular))
                                    .foregroundStyle(current ? p.accent : p.surface.inkTertiary)
                                    .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                                    .padding(.horizontal, 4)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if idx < steps.count - 1 {
                                Spacer(minLength: 0)
                            }
                        }
                    }
                }
            }
            .opacity(enabled ? 1.0 : 0.45)
            .lindoAccessibilityId(accessibilityId)
            .onAppear {
                sliderIndex = Double(closestIndex(for: value))
            }
            .onChange(of: value) { newVal in
                if !isDragging {
                    sliderIndex = Double(closestIndex(for: newVal))
                }
            }
        }
    }
}

/// LD-SWATCH: Compact 7-color brand theme swatch picker (`48pt` tap target, square in lightweight mode).
public struct LindoThemeSwatchPicker: View {
    @Environment(\.lindoTheme) private var theme

    @Binding public var selected: LindoBrandTheme
    public let themes: [LindoBrandTheme]
    public let onSelect: ((LindoBrandTheme) -> Void)?

    public init(
        selected: Binding<LindoBrandTheme>,
        themes: [LindoBrandTheme] = LindoBrandTheme.allCases,
        onSelect: ((LindoBrandTheme) -> Void)? = nil
    ) {
        self._selected = selected
        self.themes = themes
        self.onSelect = onSelect
    }

    private func checkmarkColor(for brand: LindoBrandTheme) -> Color {
        switch brand {
        case .officialGold, .warmOrange:
            return LindoTokens.onLightInk
        default:
            return LindoTokens.onDarkInk
        }
    }

    public var body: some View {
        let p = theme.palette
        let isLightweight = p.isLightweight

        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(themes) { item in
                    let active = item == selected
                    let radius: CGFloat = isLightweight ? 0 : 999
                    Button(action: {
                        selected = item
                        onSelect?(item)
                    }) {
                        ZStack {
                            RoundedRectangle(cornerRadius: radius, style: .continuous)
                                .stroke(active ? p.accent : .clear, lineWidth: 1.5)
                                .frame(width: 30, height: 30)
                            RoundedRectangle(cornerRadius: radius, style: .continuous)
                                .fill(item.swatch)
                                .frame(width: 22, height: 22)
                            if active {
                                LindoIcon("Check", size: 13, color: checkmarkColor(for: item))
                            }
                        }
                        .frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.label)
                    .accessibilityAddTraits(active ? [.isSelected] : [])
                }
            }
        }
    }
}
