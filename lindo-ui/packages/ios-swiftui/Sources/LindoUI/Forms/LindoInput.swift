// Lindo UI iOS / macOS SwiftUI — L2 Forms: LindoInput, LindoSearchInput, LindoTextArea (1:1 parity with Android Compose)
import SwiftUI

/// LD-INPUT: Canonical single-line input (`minHeight >= 44pt`, themed focus ring, clear button & error state).
public struct LindoInput<Trailing: View>: View {
    @Environment(\.lindoTheme) private var theme
    @FocusState private var isFocused: Bool

    @Binding public var value: String
    public let label: String?
    public let placeholder: String
    public let helperText: String?
    public let errorText: String?
    public let leadingIcon: String?
    public let clearable: Bool
    public let enabled: Bool
    /// Optional UI automation identifier exposed via `.accessibilityIdentifier(...)`.
    public let accessibilityId: String?
    public let onClear: (() -> Void)?
    public let onSubmit: ((String) -> Void)?
    private let trailing: Trailing

    public init(
        value: Binding<String>,
        label: String? = nil,
        placeholder: String = "",
        helperText: String? = nil,
        errorText: String? = nil,
        leadingIcon: String? = nil,
        clearable: Bool = false,
        enabled: Bool = true,
        accessibilityId: String? = nil,
        onClear: (() -> Void)? = nil,
        onSubmit: ((String) -> Void)? = nil,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self._value = value
        self.label = label
        self.placeholder = placeholder
        self.helperText = helperText
        self.errorText = errorText
        self.leadingIcon = leadingIcon
        self.clearable = clearable
        self.enabled = enabled
        self.accessibilityId = accessibilityId
        self.onClear = onClear
        self.onSubmit = onSubmit
        self.trailing = trailing()
    }

    public init(
        value: Binding<String>,
        label: String? = nil,
        placeholder: String = "",
        helperText: String? = nil,
        errorText: String? = nil,
        leadingIcon: String? = nil,
        clearable: Bool = false,
        enabled: Bool = true,
        accessibilityId: String? = nil,
        onClear: (() -> Void)? = nil,
        onSubmit: ((String) -> Void)? = nil
    ) where Trailing == EmptyView {
        self.init(
            value: value,
            label: label,
            placeholder: placeholder,
            helperText: helperText,
            errorText: errorText,
            leadingIcon: leadingIcon,
            clearable: clearable,
            enabled: enabled,
            accessibilityId: accessibilityId,
            onClear: onClear,
            onSubmit: onSubmit,
            trailing: { EmptyView() }
        )
    }

    public var body: some View {
        let p = theme.palette
        let hasError = !(errorText?.isEmpty ?? true)
        let r = p.radius(.sm)
        let borderColor: Color = hasError ? p.semantic.dangerBorder : (isFocused ? p.accent : p.surface.hairline)

        VStack(alignment: .leading, spacing: 6) {
            if let label, !label.isEmpty {
                Text(label)
                    .font(theme.metaFont(12.5, weight: .medium))
                    .foregroundStyle(p.surface.inkSecondary)
            }

            HStack(spacing: 8) {
                if let leadingIcon {
                    LindoIcon(leadingIcon, size: 16, color: p.surface.inkTertiary)
                }

                TextField(
                    "",
                    text: $value,
                    prompt: Text(placeholder).foregroundColor(p.surface.inkTertiary)
                )
                .textFieldStyle(.plain)
                .font(theme.readingFont(14))
                .foregroundStyle(p.surface.inkPrimary)
                .tint(p.accent)
                .focused($isFocused)
                .disabled(!enabled)
                .onSubmit { onSubmit?(value) }

                if clearable && !value.isEmpty && enabled {
                    Button(action: {
                        if let onClear { onClear() } else { value = "" }
                    }) {
                        LindoIcon("Close", size: 14, color: p.surface.inkTertiary)
                            .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清空输入")
                }

                trailing
            }
            .frame(minHeight: LindoTokens.mobileMinHitTarget)
            .padding(.horizontal, 12)
            .background(p.surface.subtleSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .stroke(borderColor, lineWidth: (isFocused || hasError) ? 1 : LindoTokens.hairlineWidth)
            }

            if hasError, let errorText {
                Text(errorText)
                    .font(theme.metaFont(12))
                    .foregroundStyle(p.semantic.danger)
            } else if let helperText, !helperText.isEmpty {
                Text(helperText)
                    .font(theme.metaFont(12))
                    .foregroundStyle(p.surface.inkTertiary)
            }
        }
        .opacity(enabled ? 1.0 : 0.5)
        .lindoAccessibilityId(accessibilityId)
    }
}

/// LD-SEARCH-INPUT: Search input with Search leading icon, clear button & optional shortcut hint.
public struct LindoSearchInput: View {
    @Binding public var value: String
    public let label: String?
    public let placeholder: String
    public let shortcutHint: String?
    public let clearable: Bool
    public let enabled: Bool
    /// Optional UI automation identifier exposed via `.accessibilityIdentifier(...)`.
    public let accessibilityId: String?
    public let onClear: (() -> Void)?
    public let onSubmit: ((String) -> Void)?

    public init(
        value: Binding<String>,
        label: String? = nil,
        placeholder: String = "搜索话题、#标签、@用户 或粘贴帖子链接…",
        shortcutHint: String? = nil,
        clearable: Bool = true,
        enabled: Bool = true,
        accessibilityId: String? = nil,
        onClear: (() -> Void)? = nil,
        onSubmit: ((String) -> Void)? = nil
    ) {
        self._value = value
        self.label = label
        self.placeholder = placeholder
        self.shortcutHint = shortcutHint
        self.clearable = clearable
        self.enabled = enabled
        self.accessibilityId = accessibilityId
        self.onClear = onClear
        self.onSubmit = onSubmit
    }

    public var body: some View {
        LindoInput(
            value: $value,
            label: label,
            placeholder: placeholder,
            leadingIcon: "Search",
            clearable: clearable,
            enabled: enabled,
            accessibilityId: accessibilityId,
            onClear: onClear,
            onSubmit: onSubmit
        ) {
            if let shortcutHint, !shortcutHint.isEmpty {
                LindoKbd(shortcutHint)
            }
        }
    }
}

/// LD-TEXTAREA: Multi-line composer text area with optional char counter, CJK baseline alignment,
/// error feedback, and `Cmd+Return` quick submit (`onQuickSubmit`).
public struct LindoTextArea: View {
    @Environment(\.lindoTheme) private var theme
    @FocusState private var isFocused: Bool

    @Binding public var value: String
    public let label: String?
    public let placeholder: String
    public let helperText: String?
    public let errorText: String?
    public let minLines: Int
    public let maxLength: Int?
    public let showCount: Bool
    public let enabled: Bool
    /// Optional UI automation identifier exposed via `.lindoAccessibilityId(...)`.
    public let accessibilityId: String?
    /// Optional quick-submit callback triggered on `Cmd+Return` while focused.
    public let onQuickSubmit: ((String) -> Void)?

    public init(
        value: Binding<String>,
        label: String? = nil,
        placeholder: String = "",
        helperText: String? = nil,
        errorText: String? = nil,
        minLines: Int = 3,
        maxLength: Int? = nil,
        showCount: Bool = false,
        enabled: Bool = true,
        accessibilityId: String? = nil,
        onQuickSubmit: ((String) -> Void)? = nil
    ) {
        self._value = value
        self.label = label
        self.placeholder = placeholder
        self.helperText = helperText
        self.errorText = errorText
        self.minLines = minLines
        self.maxLength = maxLength
        self.showCount = showCount
        self.enabled = enabled
        self.accessibilityId = accessibilityId
        self.onQuickSubmit = onQuickSubmit
    }

    public var body: some View {
        let p = theme.palette
        let hasError = !(errorText?.isEmpty ?? true)
        let r = p.radius(.sm)
        let borderColor: Color = hasError ? p.semantic.dangerBorder : (isFocused ? p.accent : p.surface.hairline)

        VStack(alignment: .leading, spacing: 6) {
            if let label, !label.isEmpty {
                Text(label)
                    .font(theme.metaFont(12.5, weight: .medium))
                    .foregroundStyle(p.surface.inkSecondary)
            }

            ZStack(alignment: .topLeading) {
                if value.isEmpty && !placeholder.isEmpty {
                    Text(placeholder)
                        .font(theme.readingFont(15))
                        .foregroundStyle(p.surface.inkTertiary)
                        .lineSpacing(3)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $value)
                    .scrollContentBackground(.hidden)
                    .font(theme.readingFont(15))
                    .lineSpacing(3)
                    .foregroundStyle(p.surface.inkPrimary)
                    .tint(p.accent)
                    .focused($isFocused)
                    .disabled(!enabled)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .frame(minHeight: CGFloat(max(1, minLines)) * 24 + 20)
                    .onChange(of: value) { next in
                        if let maxLength, next.count > maxLength {
                            value = String(next.prefix(maxLength))
                        }
                    }
            }
            .background(p.surface.subtleSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .stroke(borderColor, lineWidth: (isFocused || hasError) ? 1 : LindoTokens.hairlineWidth)
            }
            .overlay {
                if isFocused && enabled, let onQuickSubmit {
                    Button(action: { onQuickSubmit(value) }) { EmptyView() }
                        .keyboardShortcut(.return, modifiers: .command)
                        .frame(width: 0, height: 0)
                        .opacity(0.001)
                        .accessibilityHidden(true)
                }
            }

            if hasError || !(helperText?.isEmpty ?? true) || showCount {
                HStack {
                    Text(errorText ?? helperText ?? "")
                        .font(theme.metaFont(12))
                        .foregroundStyle(hasError ? p.semantic.danger : p.surface.inkTertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if showCount {
                        let countLabel = maxLength.map { "\(value.count) / \($0)" } ?? "\(value.count)"
                        Text(countLabel)
                            .font(theme.metaFont(12).monospacedDigit())
                            .foregroundStyle(p.surface.inkTertiary)
                    }
                }
            }
        }
        .opacity(enabled ? 1.0 : 0.5)
        .lindoAccessibilityId(accessibilityId)
    }
}
