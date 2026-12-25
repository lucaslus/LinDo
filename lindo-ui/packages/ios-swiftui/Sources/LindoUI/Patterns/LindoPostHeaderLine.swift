// Lindo UI iOS / macOS SwiftUI — L5 Patterns: LindoPostHeaderLine (1:1 parity with Android Compose)
import SwiftUI

/// Adaptive 1-line / 2-line layout matching Compose `PostHeaderLine` (~108pt author threshold):
/// places author and trailing floor metadata on one row when remaining author space `>= minAuthorWidth`,
/// and cleanly stacks trailing metadata onto a second line on narrow viewports.
private struct LindoPostHeaderAdaptiveLayout: Layout {
    let gap: CGFloat
    let minAuthorWidth: CGFloat

    init(gap: CGFloat = 8, minAuthorWidth: CGFloat = 108) {
        self.gap = gap
        self.minAuthorWidth = minAuthorWidth
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count >= 2 else {
            return subviews.first?.sizeThatFits(proposal) ?? .zero
        }
        let width = proposal.width ?? 320
        let metaSize = subviews[1].sizeThatFits(.unspecified)
        let remaining = width - metaSize.width - gap
        let stacked = remaining < minAuthorWidth
        let authorProposal = ProposedViewSize(width: stacked ? width : max(0, remaining), height: nil)
        let authorSize = subviews[0].sizeThatFits(authorProposal)
        if stacked {
            return CGSize(width: width, height: authorSize.height + 2 + metaSize.height)
        }
        return CGSize(width: width, height: max(authorSize.height, metaSize.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count >= 2 else {
            subviews.first?.place(at: bounds.origin, proposal: proposal)
            return
        }
        let width = bounds.width
        let metaSize = subviews[1].sizeThatFits(.unspecified)
        let remaining = width - metaSize.width - gap
        let stacked = remaining < minAuthorWidth
        let authorProposal = ProposedViewSize(width: stacked ? width : max(0, remaining), height: nil)
        let authorSize = subviews[0].sizeThatFits(authorProposal)

        if stacked {
            subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.minY), proposal: authorProposal)
            subviews[1].place(
                at: CGPoint(x: max(bounds.minX, bounds.maxX - metaSize.width), y: bounds.minY + authorSize.height + 2),
                proposal: ProposedViewSize(metaSize)
            )
        } else {
            let height = max(authorSize.height, metaSize.height)
            subviews[0].place(
                at: CGPoint(x: bounds.minX, y: bounds.minY + (height - authorSize.height) / 2),
                proposal: authorProposal
            )
            subviews[1].place(
                at: CGPoint(x: bounds.maxX - metaSize.width, y: bounds.minY + (height - metaSize.height) / 2),
                proposal: ProposedViewSize(metaSize)
            )
        }
    }
}

/// LD-POST-HEADER: Adaptive 1-line / 2-line post floor header preventing author name and floor/timestamp
/// collisions on narrow screens (`minAuthorWidth = 108pt`), with strict sibling `>= 44×44pt` controls.
public struct LindoPostHeaderLine<Trailing: View>: View {
    @Environment(\.lindoTheme) private var theme

    public let authorName: String
    public let authorUsername: String?
    public let isOp: Bool
    public let titleTag: String?
    public let merchantGroupTitle: Bool
    public let floorNumber: Int?
    public let timestamp: String?
    public let edited: Bool
    public let accessibilityId: String?
    public let onAuthorClick: (() -> Void)?
    public let onInspectRevisions: (() -> Void)?
    private let hasTrailing: Bool
    private let trailing: Trailing

    /// Creates a post header line with a custom trailing slot.
    public init(
        authorName: String,
        authorUsername: String? = nil,
        isOp: Bool = false,
        titleTag: String? = nil,
        merchantGroupTitle: Bool = false,
        floorNumber: Int? = nil,
        timestamp: String? = nil,
        edited: Bool = false,
        accessibilityId: String? = nil,
        onAuthorClick: (() -> Void)? = nil,
        onInspectRevisions: (() -> Void)? = nil,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.authorName = authorName
        self.authorUsername = authorUsername
        self.isOp = isOp
        self.titleTag = titleTag
        self.merchantGroupTitle = merchantGroupTitle
        self.floorNumber = floorNumber
        self.timestamp = timestamp
        self.edited = edited
        self.accessibilityId = accessibilityId
        self.onAuthorClick = onAuthorClick
        self.onInspectRevisions = onInspectRevisions
        self.hasTrailing = Trailing.self != EmptyView.self
        self.trailing = trailing()
    }

    /// Creates a post header line without a custom trailing slot.
    public init(
        authorName: String,
        authorUsername: String? = nil,
        isOp: Bool = false,
        titleTag: String? = nil,
        merchantGroupTitle: Bool = false,
        floorNumber: Int? = nil,
        timestamp: String? = nil,
        edited: Bool = false,
        accessibilityId: String? = nil,
        onAuthorClick: (() -> Void)? = nil,
        onInspectRevisions: (() -> Void)? = nil
    ) where Trailing == EmptyView {
        self.init(
            authorName: authorName,
            authorUsername: authorUsername,
            isOp: isOp,
            titleTag: titleTag,
            merchantGroupTitle: merchantGroupTitle,
            floorNumber: floorNumber,
            timestamp: timestamp,
            edited: edited,
            accessibilityId: accessibilityId,
            onAuthorClick: onAuthorClick,
            onInspectRevisions: onInspectRevisions,
            trailing: { EmptyView() }
        )
    }

    public var body: some View {
        let p = theme.palette
        let handle = authorUsername.map { LindoUserIdentityLockup<EmptyView, EmptyView>.normalizedHandle($0) } ?? ""
        let showSecondaryHandle = !handle.isEmpty && handle.dropFirst().lowercased() != authorName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let hasTitleTag = !(titleTag?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)

        let authorPrimary = HStack(spacing: 6) {
            Text(authorName)
                .font(theme.readingFont(14, weight: .semibold))
                .foregroundStyle(p.surface.inkPrimary)
                .lineLimit(1)
            if isOp {
                LindoBadge(tone: .accent, text: "楼主")
            }
        }

        let authorSlot = Group {
            if let onAuthorClick {
                Button(action: onAuthorClick) {
                    authorPrimary
                        .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("查看作者 \(authorName)")
            } else {
                authorPrimary
            }
        }

        let metaParts: [String] = [
            floorNumber.flatMap { $0 > 0 ? "#\($0)" : nil },
            timestamp.flatMap { $0.isEmpty ? nil : $0 },
        ].compactMap { $0 }

        let trailingMetaSlot = HStack(spacing: 4) {
            if !metaParts.isEmpty {
                Text(metaParts.joined(separator: " · "))
                    .font(theme.metaFont(12).monospacedDigit())
                    .foregroundStyle(p.surface.inkTertiary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            if edited {
                if let onInspectRevisions {
                    Button(action: onInspectRevisions) {
                        HStack(spacing: 2) {
                            LindoIcon("Edit", size: 12, color: p.surface.inkTertiary)
                            Text("已编辑")
                                .font(theme.metaFont(11.5))
                                .foregroundStyle(p.surface.inkTertiary)
                                .lineLimit(1)
                        }
                        .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                        .padding(.horizontal, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("查看编辑历史")
                } else {
                    LindoIcon("Edit", size: 12, color: p.surface.inkTertiary, accessibilityLabel: "已编辑")
                }
            }
            if hasTrailing {
                trailing
            }
        }

        VStack(alignment: .leading, spacing: 2) {
            LindoPostHeaderAdaptiveLayout(gap: 8, minAuthorWidth: 108) {
                authorSlot
                trailingMetaSlot
            }

            if showSecondaryHandle || hasTitleTag {
                LindoFlowLayout(horizontalSpacing: 6, verticalSpacing: 2) {
                    if showSecondaryHandle {
                        Text(handle)
                            .font(theme.metaFont(12))
                            .foregroundStyle(p.surface.inkTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if hasTitleTag, let titleTag {
                        LindoUserTitleTag(titleTag, merchantGroupTitle: merchantGroupTitle)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lindoAccessibilityId(accessibilityId)
    }
}
