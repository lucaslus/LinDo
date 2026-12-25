// Lindo UI iOS / macOS SwiftUI — L4 Overlays: LindoInTopicFindBar (1:1 parity with Android Compose)
import SwiftUI

/// LD-FIND-BAR: Floating in-topic find bar (`Cmd/Ctrl+F`) with `activeMatch/totalMatches` tabular counter,
/// case-sensitivity toggle, Prev/Next navigation, Escape dismissal via `LindoOverlayEscapeStack`,
/// and `>= 44×44pt` controls on a crisp solid surface (zero blur).
public struct LindoInTopicFindBar: View {
    @Environment(\.lindoTheme) private var theme
    @FocusState private var isFocused: Bool

    public let open: Bool
    @Binding public var query: String
    public let onQueryChange: ((String) -> Void)?
    public let activeMatch: Int
    public let totalMatches: Int
    public let placeholder: String
    public let caseSensitive: Bool
    public let accessibilityId: String?
    public let onPrev: () -> Void
    public let onNext: () -> Void
    public let onClose: () -> Void
    public let onToggleCaseSensitive: (() -> Void)?

    /// Creates an in-topic find bar.
    public init(
        open: Bool = true,
        query: Binding<String>,
        onQueryChange: ((String) -> Void)? = nil,
        activeMatch: Int = 0,
        totalMatches: Int = 0,
        placeholder: String = "在帖内查找…",
        caseSensitive: Bool = false,
        accessibilityId: String? = nil,
        onPrev: @escaping () -> Void,
        onNext: @escaping () -> Void,
        onClose: @escaping () -> Void,
        onToggleCaseSensitive: (() -> Void)? = nil
    ) {
        self.open = open
        self._query = query
        self.onQueryChange = onQueryChange
        self.activeMatch = activeMatch
        self.totalMatches = max(0, totalMatches)
        self.placeholder = placeholder
        self.caseSensitive = caseSensitive
        self.accessibilityId = accessibilityId
        self.onPrev = onPrev
        self.onNext = onNext
        self.onClose = onClose
        self.onToggleCaseSensitive = onToggleCaseSensitive
    }

    /// Formats the match counter text (`"无匹配"` when non-empty query has 0 matches, `"X/Y"` when matches exist).
    public static func counterText(query: String, activeMatch: Int, totalMatches: Int) -> String? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let safeTotal = max(0, totalMatches)
        if safeTotal == 0 {
            return "无匹配"
        }
        let clampedActive = min(safeTotal, max(1, activeMatch))
        return "\(clampedActive)/\(safeTotal)"
    }

    public var body: some View {
        if open {
            let p = theme.palette
            let r = p.radius(.sm)
            let hasMatches = totalMatches > 0
            let counter = Self.counterText(query: query, activeMatch: activeMatch, totalMatches: totalMatches)

            HStack(spacing: 4) {
                LindoIcon("Search", size: 15, color: p.surface.inkTertiary)
                    .padding(.leading, 8)

                TextField(
                    "",
                    text: $query,
                    prompt: Text(placeholder).foregroundColor(p.surface.inkTertiary)
                )
                .textFieldStyle(.plain)
                .font(theme.readingFont(14))
                .foregroundStyle(p.surface.inkPrimary)
                .tint(p.accent)
                .focused($isFocused)
                .frame(minHeight: LindoTokens.mobileMinHitTarget)
                .onSubmit {
                    if hasMatches { onNext() }
                }
                .onChange(of: query) { next in
                    onQueryChange?(next)
                }

                if let counter {
                    Text(counter)
                        .font(theme.metaFont(12).monospacedDigit())
                        .foregroundStyle(hasMatches ? p.surface.inkSecondary : p.semantic.danger)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 4)
                }

                if let onToggleCaseSensitive {
                    Button(action: onToggleCaseSensitive) {
                        Text("Aa")
                            .font(theme.metaFont(12, weight: .semibold))
                            .foregroundStyle(caseSensitive ? p.activeChipFg : p.surface.inkSecondary)
                            .frame(minWidth: 32, minHeight: 32)
                            .background(
                                caseSensitive ? p.activeChipBg : .clear,
                                in: RoundedRectangle(cornerRadius: p.radius(.xs), style: .continuous)
                            )
                            .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("区分大小写")
                    .accessibilityAddTraits(caseSensitive ? [.isSelected] : [])
                }

                LindoIconButton(iconName: "ChevronUp", label: "上一处匹配", size: .sm, enabled: hasMatches, action: onPrev)
                LindoIconButton(iconName: "ChevronDown", label: "下一处匹配", size: .sm, enabled: hasMatches, action: onNext)
                LindoIconButton(iconName: "Close", label: "关闭查找栏", size: .sm, action: onClose)
            }
            .padding(.trailing, 4)
            .background(p.surface.elevatedSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
            }
            .shadow(color: p.semantic.scrimModal.opacity(p.isLightweight ? 0 : 0.16), radius: 8, y: 2)
            .overlay {
                if isFocused && hasMatches {
                    Button(action: onPrev) { EmptyView() }
                        .keyboardShortcut(.return, modifiers: .shift)
                        .frame(width: 0, height: 0)
                        .opacity(0.001)
                        .accessibilityHidden(true)
                }
            }
            .lindoEscapeDismiss(active: open, enabled: true, onDismiss: onClose)
            .lindoAccessibilityId(accessibilityId)
        }
    }
}
