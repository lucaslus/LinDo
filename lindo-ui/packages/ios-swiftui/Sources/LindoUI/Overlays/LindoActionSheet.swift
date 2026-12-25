// Lindo UI iOS / macOS SwiftUI — L4 Overlays: LindoActionSheet (LD-ACTION-SHEET, Wave 3 P2)
import SwiftUI

/// Interaction kind for a row inside `LindoActionSheet`.
public enum LindoActionSheetItemKind: String, Sendable, Equatable, Hashable, CaseIterable {
    case action
    case toggle
}

/// Row descriptor for `LindoActionSheet`.
public struct LindoActionSheetItem: Identifiable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let subtitle: String?
    public let icon: String?
    public let kind: LindoActionSheetItemKind
    public let checked: Bool
    public let destructive: Bool
    public let disabled: Bool
    public let dividerBefore: Bool
    public let onSelect: (@MainActor @Sendable () -> Void)?
    public let onToggle: (@MainActor @Sendable (Bool) -> Void)?

    /// Creates an action or inline-toggle row for `LindoActionSheet`.
    public init(
        id: String,
        title: String,
        subtitle: String? = nil,
        icon: String? = nil,
        kind: LindoActionSheetItemKind = .action,
        checked: Bool = false,
        destructive: Bool = false,
        disabled: Bool = false,
        dividerBefore: Bool = false,
        onSelect: (@MainActor @Sendable () -> Void)? = nil,
        onToggle: (@MainActor @Sendable (Bool) -> Void)? = nil
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.kind = kind
        self.checked = checked
        self.destructive = destructive
        self.disabled = disabled
        self.dividerBefore = dividerBefore
        self.onSelect = onSelect
        self.onToggle = onToggle
    }

    public static func == (lhs: LindoActionSheetItem, rhs: LindoActionSheetItem) -> Bool {
        lhs.id == rhs.id &&
            lhs.title == rhs.title &&
            lhs.subtitle == rhs.subtitle &&
            lhs.icon == rhs.icon &&
            lhs.kind == rhs.kind &&
            lhs.checked == rhs.checked &&
            lhs.destructive == rhs.destructive &&
            lhs.disabled == rhs.disabled &&
            lhs.dividerBefore == rhs.dividerBefore
    }
}

/// LD-ACTION-SHEET: Structured mobile action sheet built strictly on `LindoBottomSheet`
/// (zero direct blur, zero raw `.sheet`), supporting flat hairline `>= 48pt` rows,
/// centered single-line alignment, destructive actions, and inline `LindoSwitch` toggles
/// that keep the sheet open without nested buttons.
public struct LindoActionSheet: View {
    @Environment(\.lindoTheme) private var theme

    public let open: Bool
    public let onDismiss: () -> Void
    public let title: String?
    public let subtitle: String?
    public let items: [LindoActionSheetItem]
    public let cancelLabel: String?
    public let closeOnAction: Bool
    public let accessibilityId: String?

    /// Creates a canonical Lindo action sheet driven by `open` + `onDismiss`.
    public init(
        open: Bool,
        onDismiss: @escaping () -> Void,
        title: String? = nil,
        subtitle: String? = nil,
        items: [LindoActionSheetItem],
        cancelLabel: String? = nil,
        closeOnAction: Bool = true,
        accessibilityId: String? = nil
    ) {
        self.open = open
        self.onDismiss = onDismiss
        self.title = title
        self.subtitle = subtitle
        self.items = items
        self.cancelLabel = cancelLabel
        self.closeOnAction = closeOnAction
        self.accessibilityId = accessibilityId
    }

    /// Convenience initializer binding directly to a SwiftUI `Binding<Bool>`.
    public init(
        isPresented: Binding<Bool>,
        title: String? = nil,
        subtitle: String? = nil,
        items: [LindoActionSheetItem],
        cancelLabel: String? = nil,
        closeOnAction: Bool = true,
        accessibilityId: String? = nil
    ) {
        self.init(
            open: isPresented.wrappedValue,
            onDismiss: { isPresented.wrappedValue = false },
            title: title,
            subtitle: subtitle,
            items: items,
            cancelLabel: cancelLabel,
            closeOnAction: closeOnAction,
            accessibilityId: accessibilityId
        )
    }

    /// Returns whether selecting an item of `kind` should automatically dismiss the sheet.
    /// Toggle rows always keep the sheet open; action rows dismiss when `closeOnAction` is `true`.
    public static func shouldAutoDismiss(for kind: LindoActionSheetItemKind, closeOnAction: Bool) -> Bool {
        kind == .action && closeOnAction
    }

    /// Resolves the single leading divider inset before row `index` (`nil` = no divider, `0` = full-width
    /// divider when `dividerBefore == true`, or icon/content inset between adjacent rows).
    /// Prevents double stacked dividers when `dividerBefore == true` on `index > 0`.
    public static func leadingDividerInset(at index: Int, dividerBefore: Bool, hasIcon: Bool) -> CGFloat? {
        if dividerBefore {
            return 0
        }
        guard index > 0 else { return nil }
        return hasIcon ? 46 : LindoTokens.pageHorizontalPadding
    }

    private var sheetBinding: Binding<Bool> {
        Binding(
            get: { open },
            set: { next in
                if !next {
                    onDismiss()
                }
            }
        )
    }

    @ViewBuilder
    private func itemRow(_ item: LindoActionSheetItem, index: Int) -> some View {
        let p = theme.palette
        let hasSubtitle = !(item.subtitle?.isEmpty ?? true)
        let tint: Color = item.destructive ? p.semantic.danger : p.surface.inkPrimary
        let iconTint: Color = item.destructive ? p.semantic.danger : p.surface.inkSecondary
        let dividerInset = Self.leadingDividerInset(
            at: index,
            dividerBefore: item.dividerBefore,
            hasIcon: item.icon != nil
        )

        VStack(spacing: 0) {
            if let dividerInset {
                LindoDivider(soft: true, insetStart: dividerInset)
            }

            if item.kind == .toggle {
                let toggleBinding = Binding<Bool>(
                    get: { item.checked },
                    set: { next in
                        guard !item.disabled else { return }
                        item.onToggle?(next)
                    }
                )
                HStack(alignment: hasSubtitle ? .top : .center, spacing: 12) {
                    Button(action: {
                        guard !item.disabled else { return }
                        item.onToggle?(!item.checked)
                    }) {
                        HStack(alignment: hasSubtitle ? .top : .center, spacing: 12) {
                            if let icon = item.icon {
                                LindoIcon(icon, size: 18, color: iconTint)
                                    .padding(.top, hasSubtitle ? 2 : 0)
                            }
                            VStack(alignment: .leading, spacing: hasSubtitle ? 2 : 0) {
                                Text(item.title)
                                    .font(theme.readingFont(15, weight: .medium))
                                    .foregroundStyle(tint)
                                    .lineLimit(1)
                                if hasSubtitle, let subtitle = item.subtitle {
                                    Text(subtitle)
                                        .font(theme.metaFont(12))
                                        .foregroundStyle(p.surface.inkTertiary)
                                        .lineLimit(2)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(item.disabled)
                    .accessibilityLabel(item.title)
                    .accessibilityValue(item.checked ? "已开启" : "已关闭")

                    LindoSwitch(
                        isOn: toggleBinding,
                        label: item.title,
                        showLabel: false,
                        enabled: !item.disabled
                    )
                }
                .padding(.horizontal, LindoTokens.pageHorizontalPadding)
                .padding(.vertical, 6)
                .opacity(item.disabled ? 0.45 : 1.0)
            } else {
                Button(action: {
                    guard !item.disabled else { return }
                    item.onSelect?()
                    if Self.shouldAutoDismiss(for: item.kind, closeOnAction: closeOnAction) {
                        onDismiss()
                    }
                }) {
                    HStack(alignment: hasSubtitle ? .top : .center, spacing: 12) {
                        if let icon = item.icon {
                            LindoIcon(icon, size: 18, color: iconTint)
                                .padding(.top, hasSubtitle ? 2 : 0)
                        }
                        VStack(alignment: .leading, spacing: hasSubtitle ? 2 : 0) {
                            Text(item.title)
                                .font(theme.readingFont(15, weight: .medium))
                                .foregroundStyle(tint)
                                .lineLimit(1)
                            if hasSubtitle, let subtitle = item.subtitle {
                                Text(subtitle)
                                    .font(theme.metaFont(12))
                                    .foregroundStyle(p.surface.inkTertiary)
                                    .lineLimit(2)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        if item.checked {
                            LindoIcon("Check", size: 15, color: p.accent)
                        }
                    }
                    .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: 48)
                    .padding(.horizontal, LindoTokens.pageHorizontalPadding)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(item.disabled)
                .opacity(item.disabled ? 0.45 : 1.0)
                .accessibilityLabel(item.title)
            }
        }
    }

    public var body: some View {
        let hasCancel = !(cancelLabel?.isEmpty ?? true)
        if hasCancel, let cancelLabel {
            LindoBottomSheet(
                isPresented: sheetBinding,
                title: title,
                subtitle: subtitle,
                headerActions: { EmptyView() },
                footer: {
                    LindoButton(cancelLabel, variant: .tonal, fullWidth: true, action: onDismiss)
                },
                content: {
                    VStack(spacing: 0) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            itemRow(item, index: index)
                        }
                    }
                    .lindoAccessibilityId(accessibilityId)
                }
            )
        } else {
            LindoBottomSheet(
                isPresented: sheetBinding,
                title: title,
                subtitle: subtitle
            ) {
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        itemRow(item, index: index)
                    }
                }
                .lindoAccessibilityId(accessibilityId)
            }
        }
    }
}
