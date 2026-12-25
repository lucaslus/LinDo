// Lindo UI iOS / macOS SwiftUI — L2 Forms: LindoDateRangeBar (1:1 parity with Android Compose — 429-safe)
import SwiftUI

/// Quick date-range preset chip descriptor for `LindoDateRangeBar`.
public struct LindoDateRangePreset: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let label: String
    public let afterIso: String
    public let beforeIso: String

    /// Creates a quick date-range preset.
    public init(id: String, label: String, afterIso: String, beforeIso: String) {
        self.id = id
        self.label = label
        self.afterIso = afterIso
        self.beforeIso = beforeIso
    }
}

/// LD-DATE-RANGE-BAR: 429-safe custom date range filter bar with separate `after`/`before` `±1 day` steppers,
/// quick preset chips (`7d`/`30d`/`90d`), automatic inverted-range validation, and explicit Apply button.
///
/// Editing draft dates or stepping days NEVER triggers `onApply` until the explicit Apply CTA is clicked
/// (unless `applyOnPreset == true` when tapping a preset chip).
public struct LindoDateRangeBar: View {
    @Environment(\.lindoTheme) private var theme
    @State private var draftAfter: String
    @State private var draftBefore: String

    public let afterIso: String
    public let beforeIso: String
    public let presets: [LindoDateRangePreset]
    public let applyOnPreset: Bool
    public let showDayStepper: Bool
    public let applyLabel: String
    public let resetLabel: String
    public let errorText: String?
    public let enabled: Bool
    public let accessibilityId: String?
    public let onApply: (_ afterIso: String, _ beforeIso: String) -> Void
    public let onReset: (() -> Void)?

    /// Creates a 429-safe date range filter bar.
    public init(
        afterIso: String,
        beforeIso: String,
        presets: [LindoDateRangePreset] = [],
        applyOnPreset: Bool = false,
        showDayStepper: Bool = true,
        applyLabel: String = "应用",
        resetLabel: String = "重置",
        errorText: String? = nil,
        enabled: Bool = true,
        accessibilityId: String? = nil,
        onApply: @escaping (_ afterIso: String, _ beforeIso: String) -> Void,
        onReset: (() -> Void)? = nil
    ) {
        self.afterIso = afterIso
        self.beforeIso = beforeIso
        self._draftAfter = State(initialValue: afterIso)
        self._draftBefore = State(initialValue: beforeIso)
        self.presets = presets
        self.applyOnPreset = applyOnPreset
        self.showDayStepper = showDayStepper
        self.applyLabel = applyLabel
        self.resetLabel = resetLabel
        self.errorText = errorText
        self.enabled = enabled
        self.accessibilityId = accessibilityId
        self.onApply = onApply
        self.onReset = onReset
    }

    /// Strictly validates an ISO-8601 calendar date string (`YYYY-MM-DD`).
    public static func isValidIsoDate(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3,
              parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              (1...12).contains(month), (1...31).contains(day) else {
            return false
        }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        guard let date = cal.date(from: comps) else { return false }
        let check = cal.dateComponents([.year, .month, .day], from: date)
        return check.year == year && check.month == month && check.day == day
    }

    /// Returns `true` when both dates are valid ISO dates and `afterIso > beforeIso`.
    public static func isRangeInverted(afterIso: String, beforeIso: String) -> Bool {
        let a = afterIso.trimmingCharacters(in: .whitespacesAndNewlines)
        let b = beforeIso.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValidIsoDate(a), isValidIsoDate(b) else { return false }
        return a > b
    }

    /// Evaluates whether the current draft range is valid and eligible to be submitted via Apply.
    public static func canApply(afterIso: String, beforeIso: String, enabled: Bool) -> Bool {
        guard enabled else { return false }
        let a = afterIso.trimmingCharacters(in: .whitespacesAndNewlines)
        let b = beforeIso.trimmingCharacters(in: .whitespacesAndNewlines)
        return isValidIsoDate(a) && isValidIsoDate(b) && !isRangeInverted(afterIso: a, beforeIso: b)
    }

    public var body: some View {
        let p = theme.palette
        let r = p.radius(.sm)
        let inverted = Self.isRangeInverted(afterIso: draftAfter, beforeIso: draftBefore)
        let effectiveError: String? = {
            if let errorText, !errorText.isEmpty { return errorText }
            if inverted { return "开始日期不能晚于结束日期" }
            return nil
        }()
        let applyAllowed = Self.canApply(afterIso: draftAfter, beforeIso: draftBefore, enabled: enabled)

        VStack(alignment: .leading, spacing: 10) {
            LindoDatePicker(
                valueIso: $draftAfter,
                mode: .range,
                endValueIso: $draftBefore,
                showDayStepper: showDayStepper,
                errorText: effectiveError,
                enabled: enabled
            )

            if !presets.isEmpty {
                LindoFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                    ForEach(presets) { preset in
                        let active = preset.afterIso == draftAfter && preset.beforeIso == draftBefore
                        LindoChip(
                            preset.label,
                            selected: active,
                            enabled: enabled,
                            onClick: {
                                draftAfter = preset.afterIso
                                draftBefore = preset.beforeIso
                                if applyOnPreset && Self.canApply(afterIso: preset.afterIso, beforeIso: preset.beforeIso, enabled: enabled) {
                                    onApply(preset.afterIso, preset.beforeIso)
                                }
                            }
                        )
                    }
                }
            }

            HStack(spacing: 8) {
                Spacer(minLength: 0)
                if let onReset {
                    LindoButton(resetLabel, variant: .ghost, size: .sm, enabled: enabled) {
                        draftAfter = afterIso
                        draftBefore = beforeIso
                        onReset()
                    }
                    .frame(minWidth: LindoTokens.mobileMinHitTarget)
                }
                LindoButton(
                    applyLabel,
                    variant: .primary,
                    size: .sm,
                    enabled: applyAllowed,
                    accessibilityId: "lindo.dateRange.apply"
                ) {
                    if applyAllowed {
                        onApply(draftAfter, draftBefore)
                    }
                }
                .frame(minWidth: LindoTokens.mobileMinHitTarget)
            }
        }
        .padding(12)
        .background(p.surface.subtleSurface, in: RoundedRectangle(cornerRadius: r, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
        }
        .opacity(enabled ? 1.0 : 0.5)
        .lindoAccessibilityId(accessibilityId)
        .onChange(of: afterIso) { next in
            draftAfter = next
        }
        .onChange(of: beforeIso) { next in
            draftBefore = next
        }
    }
}
