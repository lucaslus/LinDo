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

    static func format(_ date: Date) -> String {
        let comps = Calendar.current.dateComponents([.year, .month, .day], from: date)
        let y = comps.year ?? 2026
        let m = comps.month ?? 1
        let d = comps.day ?? 1
        return String(format: "%04d-%02d-%02d", y, m, d)
    }
}

/// LD-DATE: Fluid themed DatePicker with ISO trigger + `<= 6` quick preset chips + themed native SwiftUI DatePicker sheet.
public struct LindoDatePicker: View {
    @Environment(\.lindoTheme) private var theme
    @State private var sheetOpen = false
    @State private var draftDate = Date()

    @Binding public var valueIso: String
    public let label: String?
    public let presets: [LindoDatePreset]
    public let errorText: String?
    public let enabled: Bool
    public let onOpenPicker: (() -> Void)?

    public init(
        valueIso: Binding<String>,
        label: String? = nil,
        presets: [LindoDatePreset] = [],
        errorText: String? = nil,
        enabled: Bool = true,
        onOpenPicker: (() -> Void)? = nil
    ) {
        self._valueIso = valueIso
        self.label = label
        self.presets = presets
        self.errorText = errorText
        self.enabled = enabled
        self.onOpenPicker = onOpenPicker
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
                Button(action: {
                    guard enabled else { return }
                    if let onOpenPicker {
                        onOpenPicker()
                    } else {
                        draftDate = LindoISODateFormatter.parse(valueIso)
                        sheetOpen = true
                    }
                }) {
                    HStack(spacing: 8) {
                        LindoIcon("Calendar", size: 15, color: p.surface.inkSecondary)
                        Text(valueIso.trimmingCharacters(in: .whitespaces).isEmpty ? "选择日期" : valueIso)
                            .font(theme.readingFont(14))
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

                ForEach(Array(presets.prefix(6))) { preset in
                    LindoChip(
                        preset.label,
                        selected: preset.isoDate == valueIso,
                        enabled: enabled,
                        onClick: { valueIso = preset.isoDate }
                    )
                }
            }

            if hasError, let errorText {
                Text(errorText)
                    .font(theme.metaFont(12))
                    .foregroundStyle(p.semantic.danger)
            }
        }
        .sheet(isPresented: $sheetOpen) {
            VStack(spacing: 12) {
                HStack {
                    Text(label ?? "选择日期")
                        .font(theme.readingFont(16, weight: .semibold))
                        .foregroundStyle(p.surface.inkPrimary)
                    Spacer()
                    LindoIconButton(iconName: "Close", label: "关闭", size: .sm) {
                        sheetOpen = false
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)

                DatePicker("", selection: $draftDate, displayedComponents: [.date])
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .tint(p.accent)
                    .padding(.horizontal, 12)

                LindoDivider(soft: true)

                HStack(spacing: 8) {
                    Spacer()
                    LindoButton("取消", variant: .tonal) { sheetOpen = false }
                    LindoButton("确认日期", variant: .primary) {
                        valueIso = LindoISODateFormatter.format(draftDate)
                        sheetOpen = false
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            .background(p.surface.elevatedSurface)
            .environment(\.lindoTheme, theme)
            .presentationDetents([.medium])
        }
    }
}
