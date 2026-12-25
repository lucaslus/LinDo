// Lindo UI iOS / macOS SwiftUI — L2 Forms: LindoSelect & LindoDatePicker (1:1 parity with Android Compose)
import SwiftUI

public struct LindoSelectOption<Value: Hashable & Sendable>: Identifiable, Sendable {
    public let value: Value
    public let label: String
    public let description: String?
    public var id: Value { value }

    public init(value: Value, label: String, description: String? = nil) {
        self.value = value
        self.label = label
        self.description = description
    }
}

/// LD-SELECT: Themed selector using `sm(10pt)` trigger + adaptive `.popover` (macOS/iPad) / `.sheet` (iPhone).
public struct LindoSelect<Value: Hashable & Sendable>: View {
    @Environment(\.lindoTheme) private var theme
    @State private var isPresented = false

    public let options: [LindoSelectOption<Value>]
    @Binding public var selected: Value
    public let label: String?
    public let placeholder: String
    public let enabled: Bool
    public let onSelect: ((Value) -> Void)?

    public init(
        options: [LindoSelectOption<Value>],
        selected: Binding<Value>,
        label: String? = nil,
        placeholder: String = "请选择",
        enabled: Bool = true,
        onSelect: ((Value) -> Void)? = nil
    ) {
        self.options = options
        self._selected = selected
        self.label = label
        self.placeholder = placeholder
        self.enabled = enabled
        self.onSelect = onSelect
    }

    public var body: some View {
        let p = theme.palette
        let current = options.first { $0.value == selected }
        let r = p.radius(.sm)

        VStack(alignment: .leading, spacing: 6) {
            if let label, !label.isEmpty {
                Text(label)
                    .font(theme.metaFont(12.5, weight: .medium))
                    .foregroundStyle(p.surface.inkSecondary)
            }

            Button(action: {
                if enabled { isPresented = true }
            }) {
                HStack(spacing: 8) {
                    Text(current?.label ?? placeholder)
                        .font(theme.readingFont(14))
                        .foregroundStyle(current != nil ? p.surface.inkPrimary : p.surface.inkTertiary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    LindoIcon(isPresented ? "ChevronUp" : "ChevronDown", size: 14, color: p.surface.inkTertiary)
                }
                .frame(minWidth: 148, minHeight: LindoTokens.mobileMinHitTarget)
                .padding(.horizontal, 12)
                .background(p.surface.subtleSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: r, style: .continuous)
                        .stroke(isPresented ? p.accent : p.surface.hairline, lineWidth: isPresented ? 1 : LindoTokens.hairlineWidth)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!enabled)
            .opacity(enabled ? 1.0 : 0.45)
            .popover(isPresented: $isPresented) {
                optionListView
                    .frame(minWidth: 220)
                    .background(p.surface.elevatedSurface)
                    .environment(\.lindoTheme, theme)
            }
        }
    }

    private var optionListView: some View {
        let p = theme.palette
        return VStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.element.id) { idx, opt in
                if idx > 0 { LindoDivider(soft: true) }
                let active = opt.value == selected
                let hasDesc = !(opt.description?.isEmpty ?? true)
                Button(action: {
                    selected = opt.value
                    onSelect?(opt.value)
                    isPresented = false
                }) {
                    HStack(alignment: hasDesc ? .top : .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: hasDesc ? 2 : 0) {
                            Text(opt.label)
                                .font(theme.readingFont(14, weight: active ? .medium : .regular))
                                .foregroundStyle(active ? p.accent : p.surface.inkPrimary)
                            if hasDesc, let desc = opt.description {
                                Text(desc)
                                    .font(theme.metaFont(12))
                                    .foregroundStyle(p.surface.inkTertiary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if active {
                            LindoIcon("Check", size: 14, color: p.accent)
                        }
                    }
                    .frame(minHeight: LindoTokens.mobileMinHitTarget)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(active ? p.surface.selectedRowBg : .clear)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

public struct LindoDatePreset: Sendable, Hashable, Identifiable {
    public let label: String
    public let isoDate: String
    public var id: String { "\(label)_\(isoDate)" }

    public init(label: String, isoDate: String) {
        self.label = label
        self.isoDate = isoDate
    }
}

/// Selection mode for `LindoDatePicker`.
public enum LindoDatePickerMode: String, Sendable, Equatable, Hashable, CaseIterable {
    case single
    case range
}

private enum LindoISODateFormatter {
    static func parse(_ iso: String) -> Date {
        let parts = iso.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "-")
        if parts.count == 3, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) {
            var comps = DateComponents()
            comps.year = y
            comps.month = m
            comps.day = d
            if let date = Calendar.current.date(from: comps) {
                return date
            }
        }
        return Date()
    }

    static func parseDateAndTime(iso: String, time: String?) -> Date {
        let base = parse(iso)
        guard let time, !time.isEmpty else { return base }
        let parts = time.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":")
        if parts.count >= 2, let h = Int(parts[0]), let minVal = Int(parts[1]) {
            var comps = Calendar.current.dateComponents([.year, .month, .day], from: base)
            comps.hour = min(23, max(0, h))
            comps.minute = min(59, max(0, minVal))
            if let combined = Calendar.current.date(from: comps) {
                return combined
            }
        }
        return base
    }

    static func format(_ date: Date) -> String {
        let comps = Calendar.current.dateComponents([.year, .month, .day], from: date)
        let y = comps.year ?? 2026
        let m = comps.month ?? 1
        let d = comps.day ?? 1
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    static func formatTime(_ date: Date) -> String {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", comps.hour ?? 0, comps.minute ?? 0)
    }

    static func shiftDays(_ iso: String, by delta: Int) -> String {
        let base = parse(iso)
        let shifted = Calendar.current.date(byAdding: .day, value: delta, to: base) ?? base
        return format(shifted)
    }
}

/// LD-DATE: Fluid themed DatePicker with ISO trigger, optional `±1 day` stepper, optional time picker,
/// single/range modes, `<= 6` quick preset chips, and native SwiftUI DatePicker sheet.
public struct LindoDatePicker: View {
    @Environment(\.lindoTheme) private var theme
    @State private var sheetOpen = false
    @State private var editingEnd = false
    @State private var draftDate = Date()

    @Binding public var valueIso: String
    public let label: String?
    public let presets: [LindoDatePreset]
    public let includeTime: Bool
    public let timeValue: Binding<String>?
    public let mode: LindoDatePickerMode
    public let endValueIso: Binding<String>?
    public let onRangeChange: ((_ startIso: String, _ endIso: String) -> Void)?
    public let showDayStepper: Bool
    public let errorText: String?
    public let enabled: Bool
    public let accessibilityId: String?
    public let onOpenPicker: (() -> Void)?

    /// Creates a themed single or range date picker.
    public init(
        valueIso: Binding<String>,
        label: String? = nil,
        presets: [LindoDatePreset] = [],
        includeTime: Bool = false,
        timeValue: Binding<String>? = nil,
        mode: LindoDatePickerMode = .single,
        endValueIso: Binding<String>? = nil,
        onRangeChange: ((_ startIso: String, _ endIso: String) -> Void)? = nil,
        showDayStepper: Bool = false,
        errorText: String? = nil,
        enabled: Bool = true,
        accessibilityId: String? = nil,
        onOpenPicker: (() -> Void)? = nil
    ) {
        self._valueIso = valueIso
        self.label = label
        self.presets = presets
        self.includeTime = includeTime
        self.timeValue = timeValue
        self.mode = mode
        self.endValueIso = endValueIso
        self.onRangeChange = onRangeChange
        self.showDayStepper = showDayStepper
        self.errorText = errorText
        self.enabled = enabled
        self.accessibilityId = accessibilityId
        self.onOpenPicker = onOpenPicker
    }

    /// Shifts an ISO date string (`YYYY-MM-DD`) by `delta` days.
    public static func shiftIsoDate(_ iso: String, byDays delta: Int) -> String {
        LindoISODateFormatter.shiftDays(iso, by: delta)
    }

    private func openDateSheet(forEnd: Bool) {
        guard enabled else { return }
        if let onOpenPicker, !forEnd {
            onOpenPicker()
        } else {
            editingEnd = forEnd
            let targetIso = forEnd ? (endValueIso?.wrappedValue ?? valueIso) : valueIso
            draftDate = LindoISODateFormatter.parseDateAndTime(iso: targetIso, time: timeValue?.wrappedValue)
            sheetOpen = true
        }
    }

    private func stepPrimaryDay(_ delta: Int) {
        guard enabled else { return }
        let next = LindoISODateFormatter.shiftDays(valueIso, by: delta)
        valueIso = next
        if mode == .range {
            onRangeChange?(next, endValueIso?.wrappedValue ?? "")
        }
    }

    private func stepEndDay(_ delta: Int) {
        guard enabled, let endBinding = endValueIso else { return }
        let nextEnd = LindoISODateFormatter.shiftDays(endBinding.wrappedValue, by: delta)
        endBinding.wrappedValue = nextEnd
        onRangeChange?(valueIso, nextEnd)
    }

    private func triggerDisplayText(iso: String, placeholder: String) -> String {
        let trimmed = iso.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return placeholder }
        if includeTime, let t = timeValue?.wrappedValue, !t.isEmpty, mode == .single {
            return "\(trimmed) \(t)"
        }
        return trimmed
    }

    public var body: some View {
        let p = theme.palette
        let hasError = !(errorText?.isEmpty ?? true)
        let r = p.radius(.sm)

        VStack(alignment: .leading, spacing: 8) {
            if let label, !label.isEmpty {
                Text(label)
                    .font(theme.metaFont(12.5, weight: .medium))
                    .foregroundStyle(p.surface.inkSecondary)
            }

            LindoFlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
                HStack(spacing: 4) {
                    if showDayStepper {
                        LindoIconButton(
                            iconName: "ChevronLeft",
                            label: mode == .range ? "开始日期前一天" : "前一天",
                            size: .sm,
                            enabled: enabled,
                            accessibilityId: "lindo.date.prevDay"
                        ) {
                            stepPrimaryDay(-1)
                        }
                    }

                    Button(action: { openDateSheet(forEnd: false) }) {
                        HStack(spacing: 8) {
                            LindoIcon("Calendar", size: 15, color: p.surface.inkSecondary)
                            Text(triggerDisplayText(iso: valueIso, placeholder: mode == .range ? "开始日期" : "选择日期"))
                                .font(theme.readingFont(14).monospacedDigit())
                                .foregroundStyle(valueIso.isEmpty ? p.surface.inkTertiary : p.surface.inkPrimary)
                        }
                        .frame(minWidth: 148, minHeight: LindoTokens.mobileMinHitTarget)
                        .padding(.horizontal, 12)
                        .background(p.surface.subtleSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: r, style: .continuous)
                                .stroke(hasError ? p.semantic.dangerBorder : p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!enabled)
                    .opacity(enabled ? 1.0 : 0.45)

                    if showDayStepper {
                        LindoIconButton(
                            iconName: "ChevronRight",
                            label: mode == .range ? "开始日期后一天" : "后一天",
                            size: .sm,
                            enabled: enabled,
                            accessibilityId: "lindo.date.nextDay"
                        ) {
                            stepPrimaryDay(1)
                        }
                    }
                }

                if mode == .range, let endBinding = endValueIso {
                    HStack(spacing: 4) {
                        Text("—")
                            .font(theme.metaFont(12))
                            .foregroundStyle(p.surface.inkTertiary)

                        if showDayStepper {
                            LindoIconButton(
                                iconName: "ChevronLeft",
                                label: "结束日期前一天",
                                size: .sm,
                                enabled: enabled,
                                accessibilityId: "lindo.date.endPrevDay"
                            ) {
                                stepEndDay(-1)
                            }
                        }

                        Button(action: { openDateSheet(forEnd: true) }) {
                            HStack(spacing: 8) {
                                LindoIcon("Calendar", size: 15, color: p.surface.inkSecondary)
                                Text(triggerDisplayText(iso: endBinding.wrappedValue, placeholder: "结束日期"))
                                    .font(theme.readingFont(14).monospacedDigit())
                                    .foregroundStyle(endBinding.wrappedValue.isEmpty ? p.surface.inkTertiary : p.surface.inkPrimary)
                            }
                            .frame(minWidth: 140, minHeight: LindoTokens.mobileMinHitTarget)
                            .padding(.horizontal, 12)
                            .background(p.surface.subtleSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: r, style: .continuous)
                                    .stroke(hasError ? p.semantic.dangerBorder : p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!enabled)
                        .opacity(enabled ? 1.0 : 0.45)

                        if showDayStepper {
                            LindoIconButton(
                                iconName: "ChevronRight",
                                label: "结束日期后一天",
                                size: .sm,
                                enabled: enabled,
                                accessibilityId: "lindo.date.endNextDay"
                            ) {
                                stepEndDay(1)
                            }
                        }
                    }
                }

                ForEach(Array(presets.prefix(6))) { preset in
                    LindoChip(
                        preset.label,
                        selected: preset.isoDate == valueIso,
                        enabled: enabled,
                        onClick: {
                            valueIso = preset.isoDate
                            if mode == .range {
                                onRangeChange?(preset.isoDate, endValueIso?.wrappedValue ?? "")
                            }
                        }
                    )
                }
            }

            if hasError, let errorText {
                Text(errorText)
                    .font(theme.metaFont(12))
                    .foregroundStyle(p.semantic.danger)
            }
        }
        .lindoAccessibilityId(accessibilityId)
        .sheet(isPresented: $sheetOpen) {
            VStack(spacing: 12) {
                HStack {
                    Text(editingEnd ? "选择结束日期" : (label ?? "选择日期"))
                        .font(theme.readingFont(16, weight: .semibold))
                        .foregroundStyle(p.surface.inkPrimary)
                    Spacer()
                    LindoIconButton(iconName: "Close", label: "关闭", size: .sm) {
                        sheetOpen = false
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)

                DatePicker(
                    "",
                    selection: $draftDate,
                    displayedComponents: includeTime ? [.date, .hourAndMinute] : [.date]
                )
                .datePickerStyle(.graphical)
                .labelsHidden()
                .tint(p.accent)
                .padding(.horizontal, 12)

                LindoDivider(soft: true)

                HStack(spacing: 8) {
                    Spacer()
                    LindoButton("取消", variant: .tonal) { sheetOpen = false }
                    LindoButton("确认日期", variant: .primary) {
                        let formatted = LindoISODateFormatter.format(draftDate)
                        if editingEnd {
                            endValueIso?.wrappedValue = formatted
                            onRangeChange?(valueIso, formatted)
                        } else {
                            valueIso = formatted
                            if includeTime {
                                timeValue?.wrappedValue = LindoISODateFormatter.formatTime(draftDate)
                            }
                            if mode == .range {
                                onRangeChange?(formatted, endValueIso?.wrappedValue ?? "")
                            }
                        }
                        sheetOpen = false
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            .background(p.surface.elevatedSurface)
            .environment(\.lindoTheme, theme)
            .presentationDetents(includeTime ? [.medium, .large] : [.medium])
        }
    }
}
