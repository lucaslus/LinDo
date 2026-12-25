// Lindo UI iOS / macOS SwiftUI — L3 Layout: LindoExpandableSettingRow & LindoSwitchSettingRow (1:1 parity with Android Compose)
import SwiftUI

/// LD-SETTING-EXPAND: Signature Lindo inline expandable setting row supporting both uncontrolled (`initialExpanded`)
/// and controlled (`expanded` + `onExpandedChange`) expansion:
/// `[Icon?] [Title + Subtitle?] [valueVisual? value?] [Chevron]` → inline indented controls.
public struct LindoExpandableSettingRow<ValueVisual: View, HeaderAction: View, Content: View>: View {
    @Environment(\.lindoTheme) private var theme
    @State private var innerExpanded: Bool

    public let title: String
    public let iconName: String?
    public let subtitle: String?
    public let value: String?
    public let expanded: Bool?
    public let onExpandedChange: ((Bool) -> Void)?
    public let fullWidth: Bool
    public let showDivider: Bool
    public let accessibilityId: String?

    private let hasValueVisual: Bool
    private let hasHeaderAction: Bool
    private let valueVisual: ValueVisual
    private let headerAction: HeaderAction
    private let content: Content

    /// Creates an expandable setting row with value visual, header action, and body content slots.
    public init(
        _ title: String,
        iconName: String? = nil,
        subtitle: String? = nil,
        value: String? = nil,
        initialExpanded: Bool = false,
        expanded: Bool? = nil,
        onExpandedChange: ((Bool) -> Void)? = nil,
        fullWidth: Bool = false,
        showDivider: Bool = true,
        accessibilityId: String? = nil,
        @ViewBuilder valueVisual: () -> ValueVisual,
        @ViewBuilder headerAction: () -> HeaderAction,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.iconName = iconName
        self.subtitle = subtitle
        self.value = value
        self._innerExpanded = State(initialValue: expanded ?? initialExpanded)
        self.expanded = expanded
        self.onExpandedChange = onExpandedChange
        self.fullWidth = fullWidth
        self.showDivider = showDivider
        self.accessibilityId = accessibilityId
        self.hasValueVisual = ValueVisual.self != EmptyView.self
        self.hasHeaderAction = HeaderAction.self != EmptyView.self
        self.valueVisual = valueVisual()
        self.headerAction = headerAction()
        self.content = content()
    }

    /// Creates an expandable setting row with body content slot only.
    public init(
        _ title: String,
        iconName: String? = nil,
        subtitle: String? = nil,
        value: String? = nil,
        initialExpanded: Bool = false,
        expanded: Bool? = nil,
        onExpandedChange: ((Bool) -> Void)? = nil,
        fullWidth: Bool = false,
        showDivider: Bool = true,
        accessibilityId: String? = nil,
        @ViewBuilder content: () -> Content
    ) where ValueVisual == EmptyView, HeaderAction == EmptyView {
        self.init(
            title,
            iconName: iconName,
            subtitle: subtitle,
            value: value,
            initialExpanded: initialExpanded,
            expanded: expanded,
            onExpandedChange: onExpandedChange,
            fullWidth: fullWidth,
            showDivider: showDivider,
            accessibilityId: accessibilityId,
            valueVisual: { EmptyView() },
            headerAction: { EmptyView() },
            content: content
        )
    }

    private var isExpanded: Bool {
        expanded ?? innerExpanded
    }

    private func toggleExpanded() {
        let next = !isExpanded
        let apply = {
            if expanded == nil {
                innerExpanded = next
            }
            onExpandedChange?(next)
        }
        if theme.reduceMotion {
            apply()
        } else {
            withAnimation(.easeOut(duration: 0.18)) {
                apply()
            }
        }
    }

    public var body: some View {
        let p = theme.palette
        let hasSub = !(subtitle?.isEmpty ?? true)
        let inset: CGFloat = iconName != nil ? 50 : LindoTokens.pageHorizontalPadding
        let currentlyExpanded = isExpanded

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Button(action: toggleExpanded) {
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

                        if !currentlyExpanded && (!(value?.isEmpty ?? true) || hasValueVisual) {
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

                        LindoIcon(currentlyExpanded ? "ChevronUp" : "ChevronDown", size: 14, color: p.surface.inkTertiary)
                    }
                    .frame(minHeight: LindoTokens.settingRowMinHeight)
                    .padding(.leading, LindoTokens.pageHorizontalPadding)
                    .padding(.trailing, (currentlyExpanded && hasHeaderAction) ? 4 : LindoTokens.pageHorizontalPadding)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if currentlyExpanded && hasHeaderAction {
                    headerAction
                        .padding(.trailing, LindoTokens.pageHorizontalPadding)
                }
            }

            if currentlyExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    content
                }
                .frame(maxWidth: fullWidth ? .infinity : LindoTokens.settingsMaxWidth, alignment: .leading)
                .padding(.leading, inset)
                .padding(.trailing, LindoTokens.pageHorizontalPadding)
                .padding(.bottom, 14)
                .transition(theme.reduceMotion ? .identity : .opacity)
            }

            if showDivider {
                LindoDivider(soft: true, insetStart: inset)
            }
        }
        .lindoAccessibilityId(accessibilityId)
    }
}

/// LD-SETTING-SWITCH: Whole-row tappable instant switch setting row (`minHeight >= 48pt`),
/// supporting single-line `inlineStatusNote` and `reduceMotion`-aware animated `info` disclosure.
public struct LindoSwitchSettingRow: View {
    @Environment(\.lindoTheme) private var theme
    @State private var infoOpen = false

    public let title: String
    @Binding public var isOn: Bool
    public let iconName: String?
    public let description: String?
    public let info: String?
    public let statusNote: String?
    public let inlineStatusNote: String?
    public let enabled: Bool
    public let showDivider: Bool
    public let accessibilityId: String?
    public let onChange: ((Bool) -> Void)?

    /// Creates a switch setting row.
    public init(
        _ title: String,
        isOn: Binding<Bool>,
        iconName: String? = nil,
        description: String? = nil,
        info: String? = nil,
        statusNote: String? = nil,
        inlineStatusNote: String? = nil,
        enabled: Bool = true,
        showDivider: Bool = true,
        accessibilityId: String? = nil,
        onChange: ((Bool) -> Void)? = nil
    ) {
        self.title = title
        self._isOn = isOn
        self.iconName = iconName
        self.description = description
        self.info = info
        self.statusNote = statusNote
        self.inlineStatusNote = inlineStatusNote
        self.enabled = enabled
        self.showDivider = showDivider
        self.accessibilityId = accessibilityId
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
                            HStack(spacing: 6) {
                                Text(title)
                                    .font(theme.readingFont(15, weight: .medium))
                                    .foregroundStyle(p.surface.inkPrimary)
                                    .lineLimit(1)
                                if let inlineStatusNote, !inlineStatusNote.isEmpty {
                                    LindoBadge(tone: .accent, text: inlineStatusNote)
                                }
                            }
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
                    Button(action: {
                        if theme.reduceMotion {
                            infoOpen.toggle()
                        } else {
                            withAnimation(.easeOut(duration: LindoTokens.motionNormalSeconds)) {
                                infoOpen.toggle()
                            }
                        }
                    }) {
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
                    .transition(theme.reduceMotion ? .identity : .opacity.combined(with: .move(edge: .top)))
            }

            if showDivider {
                LindoDivider(soft: true, insetStart: inset)
            }
        }
        .lindoAccessibilityId(accessibilityId)
    }
}
