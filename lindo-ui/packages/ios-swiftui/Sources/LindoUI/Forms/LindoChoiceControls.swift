// Lindo UI iOS / macOS SwiftUI — L2 Forms: SegmentedControl, RadioGroup, DiscreteSlider, ThemeSwatchPicker (1:1 parity with Android Compose)
import SwiftUI

public struct LindoSegmentOption<Value: Hashable & Sendable>: Identifiable, Sendable {
    public let value: Value
    public let label: String
    public let iconName: String?
    public let enabled: Bool
    public var id: Value { value }

    public init(value: Value, label: String, iconName: String? = nil, enabled: Bool = true) {
        self.value = value
        self.label = label
        self.iconName = iconName
        self.enabled = enabled
    }
}

/// LD-SEGMENT: Single canonical segmented track (2-5 exclusive modes).
public struct LindoSegmentedControl<Value: Hashable & Sendable>: View {
    @Environment(\.lindoTheme) private var theme

    public let options: [LindoSegmentOption<Value>]
    @Binding public var selected: Value
    public let fullWidth: Bool
    public let onSelect: ((Value) -> Void)?

    public init(
        options: [LindoSegmentOption<Value>],
        selected: Binding<Value>,
        fullWidth: Bool = false,
        onSelect: ((Value) -> Void)? = nil
    ) {
        self.options = options
        self._selected = selected
        self.fullWidth = fullWidth
        self.onSelect = onSelect
    }

    public var body: some View {
        let p = theme.palette
        let r = p.radius(.xs)

        HStack(spacing: 2) {
            ForEach(options) { opt in
                let active = opt.value == selected
                let fg = active ? p.activeChipFg : p.surface.inkSecondary
                Button(action: {
                    guard opt.enabled else { return }
                    selected = opt.value
                    onSelect?(opt.value)
                }) {
                    HStack(spacing: 5) {
                        if let iconName = opt.iconName {
                            LindoIcon(iconName, size: 14, color: fg)
                        }
                        Text(opt.label)
                            .font(theme.chromeFont(13, weight: active ? .semibold : .regular))
                            .foregroundStyle(fg)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: 36)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(active ? p.activeChipBg : .clear, in: RoundedRectangle(cornerRadius: r, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!opt.enabled)
                .opacity(opt.enabled ? 1.0 : 0.45)
            }
        }
        .padding(2)
        .frame(maxWidth: fullWidth ? .infinity : nil)
        .background(p.surface.subtleSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
        }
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

/// LD-SLIDER: Ordered discrete slider (live local preview during drag, global commit on release).
public struct LindoDiscreteSlider: View {
    @Environment(\.lindoTheme) private var theme
    @State private var sliderIndex: Double = 0
    @State private var isDragging = false

    public let steps: [LindoDiscreteStep]
    public let value: CGFloat
    public let label: String?
    public let showLabels: Bool
    public let enabled: Bool
    public let onPreviewChange: ((CGFloat) -> Void)?
    public let onCommit: (CGFloat) -> Void

    public init(
        steps: [LindoDiscreteStep],
        value: CGFloat,
        label: String? = nil,
        showLabels: Bool = true,
        enabled: Bool = true,
        onPreviewChange: ((CGFloat) -> Void)? = nil,
        onCommit: @escaping (CGFloat) -> Void
    ) {
        self.steps = steps
        self.value = value
        self.label = label
        self.showLabels = showLabels
        self.enabled = enabled
        self.onPreviewChange = onPreviewChange
        self.onCommit = onCommit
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

            VStack(alignment: .leading, spacing: 4) {
                if let label, !label.isEmpty {
                    Text(label)
                        .font(theme.metaFont(12.5, weight: .medium))
                        .foregroundStyle(p.surface.inkSecondary)
                }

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
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 4)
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
