// Lindo UI iOS / macOS SwiftUI — L2 Forms: LindoSwitch & LindoCheckbox (1:1 parity with Android Compose)
import SwiftUI

/// LD-SWITCH: Instant-effect toggle switch (pill track, accent on / tonalPill off, >= 44pt touch target).
/// Automatically centers vertically (`.center`) when `description == nil`, top-aligns when present.
public struct LindoSwitch: View {
    @Environment(\.lindoTheme) private var theme

    @Binding public var isOn: Bool
    public let label: String?
    public let description: String?
    public let showLabel: Bool
    public let enabled: Bool
    /// Optional UI automation identifier exposed via `.accessibilityIdentifier(...)`.
    public let accessibilityId: String?
    public let onChange: ((Bool) -> Void)?

    public init(
        isOn: Binding<Bool>,
        label: String? = nil,
        description: String? = nil,
        showLabel: Bool = false,
        enabled: Bool = true,
        accessibilityId: String? = nil,
        onChange: ((Bool) -> Void)? = nil
    ) {
        self._isOn = isOn
        self.label = label
        self.description = description
        self.showLabel = showLabel
        self.enabled = enabled
        self.accessibilityId = accessibilityId
        self.onChange = onChange
    }

    private func toggle() {
        guard enabled else { return }
        if theme.reduceMotion {
            isOn.toggle()
        } else {
            withAnimation(.easeOut(duration: 0.14)) {
                isOn.toggle()
            }
        }
        onChange?(isOn)
    }

    private var trackView: some View {
        let p = theme.palette
        return ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule()
                .fill(isOn ? p.accent : p.surface.tonalPill)
                .frame(width: 38, height: 22)
            Circle()
                .fill(isOn ? p.publishFg : p.surface.elevatedSurface)
                .frame(width: 18, height: 18)
                .padding(2)
        }
        .frame(width: 38, height: 22)
    }

    public var body: some View {
        let p = theme.palette
        let hasDesc = !(description?.isEmpty ?? true)
        let renderText = showLabel || hasDesc

        Button(action: toggle) {
            if !renderText {
                trackView
                    .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                    .contentShape(Rectangle())
            } else {
                HStack(alignment: hasDesc ? .top : .center, spacing: 10) {
                    trackView
                        .padding(.top, hasDesc ? 2 : 0)
                    VStack(alignment: .leading, spacing: hasDesc ? 2 : 0) {
                        if let label, !label.isEmpty {
                            Text(label)
                                .font(theme.readingFont(14))
                                .foregroundStyle(p.surface.inkPrimary)
                        }
                        if hasDesc, let description {
                            Text(description)
                                .font(theme.metaFont(12))
                                .foregroundStyle(p.surface.inkTertiary)
                        }
                    }
                }
                .frame(minHeight: LindoTokens.mobileMinHitTarget)
                .padding(4)
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1.0 : 0.45)
        .accessibilityLabel(label ?? (isOn ? "已开启" : "已关闭"))
        .accessibilityValue(isOn ? "开" : "关")
        .lindoAccessibilityId(accessibilityId)
    }
}

/// LD-CHECKBOX: Semantic custom checkbox (`1.25pt inkTertiary` unchecked border for crisp dark contrast).
/// Automatically centers vertically (`.center`) when `description == nil`, top-aligns when present.
public struct LindoCheckbox: View {
    @Environment(\.lindoTheme) private var theme

    @Binding public var checked: Bool
    public let label: String?
    public let description: String?
    public let indeterminate: Bool
    public let enabled: Bool
    /// Optional UI automation identifier exposed via `.accessibilityIdentifier(...)`.
    public let accessibilityId: String?
    public let onChange: ((Bool) -> Void)?

    public init(
        checked: Binding<Bool>,
        label: String? = nil,
        description: String? = nil,
        indeterminate: Bool = false,
        enabled: Bool = true,
        accessibilityId: String? = nil,
        onChange: ((Bool) -> Void)? = nil
    ) {
        self._checked = checked
        self.label = label
        self.description = description
        self.indeterminate = indeterminate
        self.enabled = enabled
        self.accessibilityId = accessibilityId
        self.onChange = onChange
    }

    public var body: some View {
        let p = theme.palette
        let hasDesc = !(description?.isEmpty ?? true)
        let filled = checked || indeterminate
        let r = p.radius(.xs)

        Button(action: {
            guard enabled else { return }
            checked.toggle()
            onChange?(checked)
        }) {
            HStack(alignment: hasDesc ? .top : .center, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: r, style: .continuous)
                        .fill(filled ? p.accent : p.surface.subtleSurface)
                    RoundedRectangle(cornerRadius: r, style: .continuous)
                        .stroke(filled ? p.accent : p.surface.inkTertiary, lineWidth: 1.25)
                    if indeterminate {
                        Rectangle()
                            .fill(p.publishFg)
                            .frame(width: 9, height: 2)
                    } else if checked {
                        LindoIcon("Check", size: 12, color: p.publishFg)
                    }
                }
                .frame(width: 18, height: 18)
                .padding(.top, hasDesc ? 2 : 0)

                if !(label?.isEmpty ?? true) || hasDesc {
                    VStack(alignment: .leading, spacing: hasDesc ? 2 : 0) {
                        if let label, !label.isEmpty {
                            Text(label)
                                .font(theme.readingFont(14))
                                .foregroundStyle(p.surface.inkPrimary)
                        }
                        if hasDesc, let description {
                            Text(description)
                                .font(theme.metaFont(12))
                                .foregroundStyle(p.surface.inkTertiary)
                        }
                    }
                }
            }
            .frame(minHeight: LindoTokens.mobileMinHitTarget)
            .padding(4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1.0 : 0.45)
        .accessibilityLabel(label ?? "复选框")
        .accessibilityValue(indeterminate ? "部分选中" : (checked ? "已选中" : "未选中"))
        .lindoAccessibilityId(accessibilityId)
    }
}
