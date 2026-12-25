// Lindo UI iOS / macOS SwiftUI — L5 Patterns: LindoPollCard (1:1 parity with Android Compose)
import SwiftUI

/// Single poll choice option rendered inside `LindoPollCard`.
public struct LindoPollOption: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let label: String
    public let votes: Int
    public let percent: CGFloat?

    /// Creates a poll option descriptor.
    public init(
        id: String,
        label: String,
        votes: Int = 0,
        percent: CGFloat? = nil
    ) {
        self.id = id
        self.label = label
        self.votes = max(0, votes)
        self.percent = percent
    }
}

/// LD-POLL-CARD: Data-driven single/multi-select poll card reusing `LindoProgressBar` for result bars,
/// enforcing `minSelections...maxSelections` validation, revoke/toggle-results actions, and `tabular-nums`.
public struct LindoPollCard: View {
    @Environment(\.lindoTheme) private var theme

    public let title: String
    public let options: [LindoPollOption]
    public let multiple: Bool
    public let minSelections: Int
    public let maxSelections: Int
    public let selectedIds: Set<String>
    public let totalVotes: Int
    public let hasVoted: Bool
    public let showResults: Bool
    public let closed: Bool
    public let submitting: Bool
    public let errorText: String?
    public let accessibilityId: String?
    public let onToggleOption: (String) -> Void
    public let onSubmitVote: (() -> Void)?
    public let onRevokeVote: (() -> Void)?
    public let onToggleResults: (() -> Void)?

    /// Creates a poll card.
    public init(
        title: String = "投票",
        options: [LindoPollOption],
        multiple: Bool = false,
        minSelections: Int = 1,
        maxSelections: Int? = nil,
        selectedIds: Set<String>,
        totalVotes: Int = 0,
        hasVoted: Bool = false,
        showResults: Bool = false,
        closed: Bool = false,
        submitting: Bool = false,
        errorText: String? = nil,
        accessibilityId: String? = nil,
        onToggleOption: @escaping (String) -> Void,
        onSubmitVote: (() -> Void)? = nil,
        onRevokeVote: (() -> Void)? = nil,
        onToggleResults: (() -> Void)? = nil
    ) {
        self.title = title
        self.options = options
        self.multiple = multiple
        let safeMin = max(1, minSelections)
        self.minSelections = safeMin
        let defaultMax = multiple ? max(safeMin, options.count) : 1
        self.maxSelections = max(safeMin, maxSelections ?? defaultMax)
        self.selectedIds = selectedIds
        self.totalVotes = max(0, totalVotes)
        self.hasVoted = hasVoted
        self.showResults = showResults
        self.closed = closed
        self.submitting = submitting
        self.errorText = errorText
        self.accessibilityId = accessibilityId
        self.onToggleOption = onToggleOption
        self.onSubmitVote = onSubmitVote
        self.onRevokeVote = onRevokeVote
        self.onToggleResults = onToggleResults
    }

    /// Computes a clamped `0...100` percentage for `option` using explicit override or `votes / totalVotes`.
    public static func resolvedPercent(for option: LindoPollOption, totalVotes: Int) -> CGFloat {
        if let explicit = option.percent, explicit.isFinite {
            return min(100, max(0, explicit))
        }
        guard totalVotes > 0 else { return 0 }
        return min(100, max(0, (CGFloat(option.votes) / CGFloat(totalVotes)) * 100))
    }

    /// Evaluates whether the current selection count satisfies the poll's min/max and lifecycle constraints.
    public static func canSubmit(
        selectedCount: Int,
        minSelections: Int,
        maxSelections: Int,
        closed: Bool,
        submitting: Bool
    ) -> Bool {
        !closed && !submitting && selectedCount >= max(1, minSelections) && selectedCount <= max(1, maxSelections)
    }

    public var body: some View {
        let p = theme.palette
        let cardRadius = p.radius(.md)
        let rowRadius = p.radius(.sm)
        let displayingResults = showResults || hasVoted || closed
        let canVote = Self.canSubmit(
            selectedCount: selectedIds.count,
            minSelections: minSelections,
            maxSelections: maxSelections,
            closed: closed,
            submitting: submitting
        )

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                LindoIcon("BarChartPoll", size: 15, color: p.accent)
                Text(title)
                    .font(theme.readingFont(14.5, weight: .semibold))
                    .foregroundStyle(p.surface.inkPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if closed {
                    LindoBadge(tone: .neutral, text: "已结束")
                } else if hasVoted {
                    LindoBadge(tone: .success, text: "已投票")
                } else if multiple {
                    LindoBadge(tone: .info, text: "多选 \(minSelections)–\(maxSelections)")
                }
                if let onToggleResults, !closed {
                    Button(action: {
                        if !submitting { onToggleResults() }
                    }) {
                        Text(showResults ? "返回投票" : "查看结果")
                            .font(theme.metaFont(12, weight: .medium))
                            .foregroundStyle(p.activeChipFg)
                            .lineLimit(1)
                            .padding(.horizontal, 8)
                            .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(submitting)
                    .opacity(submitting ? 0.45 : 1.0)
                }
            }

            LindoDivider(soft: true)

            VStack(spacing: 6) {
                ForEach(options) { option in
                    let selected = selectedIds.contains(option.id)
                    let pct = Self.resolvedPercent(for: option, totalVotes: totalVotes)
                    let pctInt = Int(pct.rounded())
                    let rowShape = RoundedRectangle(cornerRadius: rowRadius, style: .continuous)

                    Button(action: {
                        guard !closed && !submitting else { return }
                        onToggleOption(option.id)
                    }) {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 10) {
                                ZStack {
                                    if multiple {
                                        RoundedRectangle(cornerRadius: p.isLightweight ? 0 : 4, style: .continuous)
                                            .fill(selected ? p.accent : .clear)
                                            .frame(width: 17, height: 17)
                                        RoundedRectangle(cornerRadius: p.isLightweight ? 0 : 4, style: .continuous)
                                            .stroke(selected ? p.accent : p.surface.inkTertiary, lineWidth: 1.5)
                                            .frame(width: 17, height: 17)
                                        if selected {
                                            LindoIcon("Check", size: 11, color: p.publishFg)
                                        }
                                    } else {
                                        Circle()
                                            .stroke(selected ? p.accent : p.surface.inkTertiary, lineWidth: 1.5)
                                            .frame(width: 18, height: 18)
                                        if selected {
                                            Circle()
                                                .fill(p.accent)
                                                .frame(width: 8.5, height: 8.5)
                                        }
                                    }
                                }

                                Text(option.label)
                                    .font(theme.readingFont(14, weight: selected ? .medium : .regular))
                                    .foregroundStyle(p.surface.inkPrimary)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                if displayingResults {
                                    Text("\(pctInt)% (\(option.votes))")
                                        .font(theme.metaFont(12, weight: selected ? .semibold : .regular).monospacedDigit())
                                        .foregroundStyle(selected ? p.accent : p.surface.inkSecondary)
                                        .lineLimit(1)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 9)

                            if displayingResults {
                                LindoProgressBar(
                                    progress: pct / 100.0,
                                    height: 2.5,
                                    tone: selected ? .accent : .neutral
                                )
                            }
                        }
                        .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                        .background {
                            ZStack(alignment: .leading) {
                                p.surface.cardSurface
                                if displayingResults {
                                    GeometryReader { geo in
                                        Rectangle()
                                            .fill(selected ? p.accent.opacity(0.16) : p.surface.inkTertiary.opacity(0.12))
                                            .frame(width: max(0, geo.size.width * min(1, max(0, pct / 100.0))))
                                    }
                                }
                            }
                            .clipShape(rowShape)
                        }
                        .overlay {
                            rowShape.stroke(
                                selected ? p.accent.opacity(0.45) : p.surface.hairline.opacity(0.75),
                                lineWidth: LindoTokens.hairlineWidth
                            )
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(closed || submitting)
                    .accessibilityLabel(displayingResults ? "\(option.label)，\(pctInt)%，\(option.votes) 票" : option.label)
                    .accessibilityAddTraits(selected ? [.isSelected] : [])
                }
            }

            if let errorText, !errorText.isEmpty {
                LindoStatusBanner(kind: .error, title: errorText, variant: .inline)
            }

            HStack(spacing: 8) {
                Text("共 \(totalVotes) 票")
                    .font(theme.metaFont(12).monospacedDigit())
                    .foregroundStyle(p.surface.inkTertiary)
                Spacer(minLength: 0)

                if hasVoted, let onRevokeVote, !closed {
                    LindoButton("撤销投票", variant: .tonal, size: .sm, loading: submitting, action: onRevokeVote)
                }
                if !closed, let onSubmitVote {
                    LindoButton(
                        hasVoted ? "更新投票" : "投票",
                        variant: .primary,
                        size: .sm,
                        loading: submitting,
                        enabled: canVote,
                        action: onSubmitVote
                    )
                }
            }
        }
        .padding(14)
        .background(p.surface.subtleSurface, in: RoundedRectangle(cornerRadius: cardRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
                .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
        }
        .lindoAccessibilityId(accessibilityId)
    }
}
