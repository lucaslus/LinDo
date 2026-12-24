// Lindo UI iOS / macOS SwiftUI — L3 Layout: LindoExpandableSettingRow & LindoSwitchSettingRow (1:1 parity with Android Compose)
import SwiftUI

/// LD-SETTING-EXPAND: Signature Lindo inline expandable setting row:
/// `[Icon?] [Title + Subtitle?] [valueVisual? value?] [Chevron]` → inline indented controls.
public struct LindoExpandableSettingRow<ValueVisual: View, HeaderAction: View, Content: View>: View {
    @Environment(\.lindoTheme) private var theme
    @State private var expanded: Bool

    public let title: String
    public let iconName: String?
    public let subtitle: String?
    public let value: String?
    public let fullWidth: Bool
    public let showDivider: Bool

    private let hasValueVisual: Bool
    private let hasHeaderAction: Bool
    private let valueVisual: ValueVisual
    private let headerAction: HeaderAction
    private let content: Content

    public init(
        _ title: String,
        iconName: String? = nil,
        subtitle: String? = nil,
        value: String? = nil,
        initialExpanded: Bool = false,
        fullWidth: Bool = false,
        showDivider: Bool = true,
        @ViewBuilder valueVisual: () -> ValueVisual,
        @ViewBuilder headerAction: () -> HeaderAction,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.iconName = iconName
        self.subtitle = subtitle
        self.value = value
        self._expanded = State(initialValue: initialExpanded)
        self.fullWidth = fullWidth
        self.showDivider = showDivider
        self.hasValueVisual = ValueVisual.self != EmptyView.self
        self.hasHeaderAction = HeaderAction.self != EmptyView.self
        self.valueVisual = valueVisual()
        self.headerAction = headerAction()
        self.content = content()
    }

    public init(
        _ title: String,
        iconName: String? = nil,
        subtitle: String? = nil,
        value: String? = nil,
        initialExpanded: Bool = false,
        fullWidth: Bool = false,
        showDivider: Bool = true,
        @ViewBuilder content: () -> Content
    ) where ValueVisual == EmptyView, HeaderAction == EmptyView {
        self.init(
            title,
            iconName: iconName,
            subtitle: subtitle,
            value: value,
            initialExpanded: initialExpanded,
            fullWidth: fullWidth,
            showDivider: showDivider,
            valueVisual: { EmptyView() },
            headerAction: { EmptyView() },
            content: content
        )
    }

    public var body: some View {
        let p = theme.palette
        let hasSub = !(subtitle?.isEmpty ?? true)
        let inset: CGFloat = iconName != nil ? 50 : LindoTokens.pageHorizontalPadding

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Button(action: {
                    if theme.reduceMotion {
                        expanded.toggle()
                    } else {
                        withAnimation(.easeOut(duration: 0.18)) {
                            expanded.toggle()
                        }
                    }
                }) {
                    HStack(spacing: 14) {
                        if let iconName {
                            LindoIcon(iconName, size: 19, color: p.surface.inkSecondary)
                        }
                        VStack(alignment: .leading, spacing: hasSub ? 2 : 0) {
                            Text(title)
                                .font(theme.readingFont(15, weight: .medium))
                                .foregroundStyle(p.surface.inkPrimary)
                                .lineLimit(1)
                            if hasSub, let subtitle {
                                Text(subtitle)
                                    .font(theme.metaFont(12))
                                    .foregroundStyle(p.surface.inkTertiary)
                                    .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        if !expanded && (!(value?.isEmpty ?? true) || hasValueVisual) {
                            HStack(spacing: 6) {
                                if hasValueVisual { valueVisual }
                                if let value, !value.isEmpty {
                                    Text(value)
                                        .font(theme.metaFont(12.5))
                                        .foregroundStyle(p.surface.inkTertiary)
                                        .lineLimit(1)
                                        .frame(maxWidth: 120, alignment: .trailing)
                                }
                            }
                        }

                        LindoIcon(expanded ? "ChevronUp" : "ChevronDown", size: 14, color: p.surface.inkTertiary)
                    }
                    .frame(minHeight: LindoTokens.settingRowMinHeight)
                    .padding(.leading, LindoTokens.pageHorizontalPadding)
                    .padding(.trailing, (expanded && hasHeaderAction) ? 4 : LindoTokens.pageHorizontalPadding)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if expanded && hasHeaderAction {
                    headerAction
                        .padding(.trailing, LindoTokens.pageHorizontalPadding)
                }
            }

            if expanded {
                VStack(alignment: .leading, spacing: 8) {
                    content
                }
                .frame(maxWidth: fullWidth ? .infinity : LindoTokens.settingsMaxWidth, alignment: .leading)
                .padding(.leading, inset)
                .padding(.trailing, LindoTokens.pageHorizontalPadding)
                .padding(.bottom, 14)
            }

            if showDivider {
                LindoDivider(soft: true, insetStart: inset)
            }
        }
    }
}

/// LD-SETTING-SWITCH: Whole-row tappable instant switch setting row (`minHeight >= 48pt`).
public struct LindoSwitchSettingRow: View {
    @Environment(\.lindoTheme) private var theme
    @State private var infoOpen = false

    public let title: String
    @Binding public var isOn: Bool
    public let iconName: String?
    public let description: String?
    public let info: String?
    public let statusNote: String?
    public let enabled: Bool
    public let showDivider: Bool
    public let onChange: ((Bool) -> Void)?

    public init(
        _ title: String,
        isOn: Binding<Bool>,
        iconName: String? = nil,
        description: String? = nil,
        info: String? = nil,
        statusNote: String? = nil,
        enabled: Bool = true,
        showDivider: Bool = true,
        onChange: ((Bool) -> Void)? = nil
    ) {
        self.title = title
        self._isOn = isOn
        self.iconName = iconName
        self.description = description
        self.info = info
        self.statusNote = statusNote
        self.enabled = enabled
        self.showDivider = showDivider
        self.onChange = onChange
    }

    public var body: some View {
        let p = theme.palette
        let hasSecondary = !(description?.isEmpty ?? true) || !(statusNote?.isEmpty ?? true)
        let inset: CGFloat = iconName != nil ? 50 : LindoTokens.pageHorizontalPadding

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Button(action: {
                    guard enabled else { return }
                    isOn.toggle()
                    onChange?(isOn)
                }) {
                    HStack(spacing: 14) {
                        if let iconName {
                            LindoIcon(iconName, size: 19, color: p.surface.inkSecondary)
                        }

                        VStack(alignment: .leading, spacing: hasSecondary ? 2 : 0) {
                            Text(title)
                                .font(theme.readingFont(15, weight: .medium))
                                .foregroundStyle(p.surface.inkPrimary)
                                .lineLimit(1)
                            if let description, !description.isEmpty {
                                Text(description)
                                    .font(theme.metaFont(12))
                                    .foregroundStyle(p.surface.inkTertiary)
                            }
                            if let statusNote, !statusNote.isEmpty {
                                Text(statusNote)
                                    .font(theme.metaFont(12))
                                    .foregroundStyle(p.accent)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(minHeight: LindoTokens.settingRowMinHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!enabled)

                if let info, !info.isEmpty {
                    Button(action: { infoOpen.toggle() }) {
                        LindoIcon("InfoCircle", size: 15, color: p.surface.inkTertiary, accessibilityLabel: "查看说明")
                            .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("lindo.switch_row.info")
                }

                LindoSwitch(isOn: $isOn, enabled: enabled, onChange: onChange)
            }
            .frame(minHeight: LindoTokens.settingRowMinHeight)
            .padding(.horizontal, LindoTokens.pageHorizontalPadding)
            .padding(.vertical, 6)
            .opacity(enabled ? 1.0 : 0.45)

            if let info, !info.isEmpty, infoOpen {
                Text(info)
                    .font(theme.metaFont(12))
                    .foregroundStyle(p.surface.inkSecondary)
                    .padding(.leading, inset)
                    .padding(.trailing, LindoTokens.pageHorizontalPadding)
                    .padding(.bottom, 12)
            }

            if showDivider {
                LindoDivider(soft: true, insetStart: inset)
            }
        }
    }
}
