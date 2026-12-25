// Lindo UI iOS / macOS SwiftUI — L2 Forms: LindoTagMultiInput (1:1 parity with Android Compose)
import SwiftUI

/// LD-TAG-MULTI-INPUT: Multi-tag editor reusing `LindoTagChip`, supporting Enter/comma submission,
/// case-insensitive deduplication, `maxTags` limit, `#` normalization, and filtered suggestion chips.
public struct LindoTagMultiInput: View {
    @Environment(\.lindoTheme) private var theme
    @FocusState private var isFocused: Bool
    @State private var draft = ""

    @Binding public var tags: [String]
    public let onChange: (([String]) -> Void)?
    public let suggestions: [String]
    public let maxTags: Int
    public let label: String?
    public let placeholder: String
    public let helperText: String?
    public let errorText: String?
    public let allowCustom: Bool
    public let enabled: Bool
    public let accessibilityId: String?

    /// Creates a multi-tag input component.
    public init(
        tags: Binding<[String]>,
        onChange: (([String]) -> Void)? = nil,
        suggestions: [String] = [],
        maxTags: Int = 5,
        label: String? = nil,
        placeholder: String = "输入标签后回车添加…",
        helperText: String? = nil,
        errorText: String? = nil,
        allowCustom: Bool = true,
        enabled: Bool = true,
        accessibilityId: String? = nil
    ) {
        self._tags = tags
        self.onChange = onChange
        self.suggestions = suggestions
        self.maxTags = max(1, maxTags)
        self.label = label
        self.placeholder = placeholder
        self.helperText = helperText
        self.errorText = errorText
        self.allowCustom = allowCustom
        self.enabled = enabled
        self.accessibilityId = accessibilityId
    }

    /// Normalizes a raw tag input by trimming whitespace and stripping leading `#` prefixes.
    public static func normalizeTag(_ raw: String) -> String {
        var clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while clean.hasPrefix("#") {
            clean = String(clean.dropFirst()).trimmingCharacters(in: .whitespaces)
        }
        return clean
    }

    /// Returns a new tag list after safely adding `raw` with case-insensitive deduplication and `maxTags`/`allowCustom` enforcement.
    public static func addingTag(
        _ raw: String,
        to current: [String],
        maxTags: Int,
        allowCustom: Bool = true,
        suggestions: [String] = []
    ) -> [String] {
        let clean = normalizeTag(raw)
        guard !clean.isEmpty, current.count < max(1, maxTags) else { return current }
        let lower = clean.lowercased()
        guard !current.contains(where: { normalizeTag($0).lowercased() == lower }) else { return current }
        if !allowCustom {
            guard let matched = suggestions.first(where: { normalizeTag($0).lowercased() == lower }) else {
                return current
            }
            return current + [normalizeTag(matched)]
        }
        return current + [clean]
    }

    /// Filters suggestion candidates by excluding tags already selected (case-insensitive).
    public static func availableSuggestions(_ suggestions: [String], excluding current: [String]) -> [String] {
        let existing = Set(current.map { normalizeTag($0).lowercased() })
        var seen = Set<String>()
        var result: [String] = []
        for s in suggestions {
            let clean = normalizeTag(s)
            let lower = clean.lowercased()
            if !clean.isEmpty && !existing.contains(lower) && !seen.contains(lower) {
                seen.insert(lower)
                result.append(clean)
            }
        }
        return result
    }

    private func commitTag(_ raw: String) {
        let updated = Self.addingTag(
            raw,
            to: tags,
            maxTags: maxTags,
            allowCustom: allowCustom,
            suggestions: suggestions
        )
        if updated != tags {
            tags = updated
            onChange?(updated)
        }
        draft = ""
    }

    private func removeTag(_ target: String) {
        let lower = Self.normalizeTag(target).lowercased()
        let updated = tags.filter { Self.normalizeTag($0).lowercased() != lower }
        if updated != tags {
            tags = updated
            onChange?(updated)
        }
    }

    private func removeLastTag() {
        guard !tags.isEmpty else { return }
        let updated = Array(tags.dropLast())
        tags = updated
        onChange?(updated)
    }

    public var body: some View {
        let p = theme.palette
        let hasError = !(errorText?.isEmpty ?? true)
        let r = p.radius(.sm)
        let atLimit = tags.count >= maxTags
        let borderColor: Color = hasError ? p.semantic.dangerBorder : (isFocused ? p.accent : p.surface.hairline)
        let filteredSuggestions = Self.availableSuggestions(suggestions, excluding: tags)

        VStack(alignment: .leading, spacing: 6) {
            if let label, !label.isEmpty {
                HStack {
                    Text(label)
                        .font(theme.metaFont(12.5, weight: .medium))
                        .foregroundStyle(p.surface.inkSecondary)
                    Spacer(minLength: 0)
                    Text("\(tags.count)/\(maxTags)")
                        .font(theme.metaFont(11.5).monospacedDigit())
                        .foregroundStyle(atLimit ? p.accent : p.surface.inkTertiary)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                if !tags.isEmpty {
                    LindoFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                        ForEach(tags, id: \.self) { tag in
                            LindoTagChip(
                                tag,
                                onRemove: enabled ? { removeTag(tag) } : nil
                            )
                        }
                    }
                }

                if !atLimit {
                    HStack(spacing: 6) {
                        TextField(
                            "",
                            text: $draft,
                            prompt: Text(placeholder).foregroundColor(p.surface.inkTertiary)
                        )
                        .textFieldStyle(.plain)
                        .font(theme.readingFont(14))
                        .foregroundStyle(p.surface.inkPrimary)
                        .tint(p.accent)
                        .focused($isFocused)
                        .disabled(!enabled)
                        .frame(minHeight: LindoTokens.mobileMinHitTarget)
                        .onSubmit {
                            commitTag(draft)
                        }
                        .onChange(of: draft) { next in
                            if next.contains(",") || next.contains("，") {
                                let pieces = next
                                    .replacingOccurrences(of: "，", with: ",")
                                    .split(separator: ",", omittingEmptySubsequences: true)
                                    .map(String.init)
                                var working = tags
                                for piece in pieces {
                                    working = Self.addingTag(
                                        piece,
                                        to: working,
                                        maxTags: maxTags,
                                        allowCustom: allowCustom,
                                        suggestions: suggestions
                                    )
                                }
                                if working != tags {
                                    tags = working
                                    onChange?(working)
                                }
                                draft = ""
                            }
                        }

                        if !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            LindoButton("添加", variant: .tonal, size: .sm, enabled: enabled) {
                                commitTag(draft)
                            }
                        } else if !tags.isEmpty && enabled {
                            LindoIconButton(iconName: "ArrowLeft", label: "删除最后一个标签", size: .sm) {
                                removeLastTag()
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(p.surface.subtleSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .stroke(borderColor, lineWidth: (isFocused || hasError) ? 1 : LindoTokens.hairlineWidth)
            }

            if !filteredSuggestions.isEmpty && !atLimit && enabled {
                LindoFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                    ForEach(filteredSuggestions, id: \.self) { suggestion in
                        LindoTagChip(suggestion, compact: true, onClick: { commitTag(suggestion) })
                    }
                }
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
