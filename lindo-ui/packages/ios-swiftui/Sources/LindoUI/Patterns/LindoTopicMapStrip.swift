// Lindo UI iOS / macOS SwiftUI — L5 Patterns: LindoTopicMapStrip (LD-TOPIC-MAP, Wave 3 P2)
import SwiftUI

/// Active participant summary for `LindoTopicMapStrip`.
public struct LindoTopicParticipant: Identifiable, Sendable, Equatable, Hashable {
    public let username: String
    public let displayName: String?
    public let avatarSrc: String?
    public let postCount: Int?

    public var id: String { username }

    /// Creates a topic participant descriptor.
    public init(
        username: String,
        displayName: String? = nil,
        avatarSrc: String? = nil,
        postCount: Int? = nil
    ) {
        self.username = username
        self.displayName = displayName
        self.avatarSrc = avatarSrc
        self.postCount = postCount
    }
}

/// Popular link summary for `LindoTopicMapStrip`.
public struct LindoTopicPopularLink: Identifiable, Sendable, Equatable, Hashable {
    public let url: String
    public let title: String
    public let domain: String?
    public let clicks: Int?

    public var id: String { url }

    /// Creates a popular link descriptor.
    public init(
        url: String,
        title: String,
        domain: String? = nil,
        clicks: Int? = nil
    ) {
        self.url = url
        self.title = title
        self.domain = domain
        self.clicks = clicks
    }
}

/// LD-TOPIC-MAP: Pure data-driven topic overview strip composing `LindoMetricStrip`,
/// `LindoAvatar` active participants with tabular post counts, and a collapsible popular links list.
public struct LindoTopicMapStrip: View {
    @Environment(\.lindoTheme) private var theme

    public let metrics: [LindoMetricItem]
    public let participants: [LindoTopicParticipant]
    public let onSelectParticipant: ((String) -> Void)?
    public let links: [LindoTopicPopularLink]
    public let onOpenLink: ((String) -> Void)?
    public let linksExpanded: Bool?
    public let defaultLinksExpanded: Bool
    public let onLinksExpandedChange: ((Bool) -> Void)?
    public let accessibilityId: String?

    @State private var internalLinksExpanded: Bool

    /// Creates a topic overview map strip.
    public init(
        metrics: [LindoMetricItem],
        participants: [LindoTopicParticipant] = [],
        onSelectParticipant: ((String) -> Void)? = nil,
        links: [LindoTopicPopularLink] = [],
        onOpenLink: ((String) -> Void)? = nil,
        linksExpanded: Bool? = nil,
        defaultLinksExpanded: Bool = false,
        onLinksExpandedChange: ((Bool) -> Void)? = nil,
        accessibilityId: String? = nil
    ) {
        self.metrics = metrics
        self.participants = participants
        self.onSelectParticipant = onSelectParticipant
        self.links = links
        self.onOpenLink = onOpenLink
        self.linksExpanded = linksExpanded
        self.defaultLinksExpanded = defaultLinksExpanded
        self.onLinksExpandedChange = onLinksExpandedChange
        self.accessibilityId = accessibilityId
        self._internalLinksExpanded = State(initialValue: linksExpanded ?? defaultLinksExpanded)
    }

    private var isLinksExpanded: Bool {
        linksExpanded ?? internalLinksExpanded
    }

    /// Merged VoiceOver label for a participant avatar pill.
    public static func participantAccessibilityLabel(_ participant: LindoTopicParticipant) -> String {
        let label = (participant.displayName?.isEmpty == false ? participant.displayName : nil) ?? participant.username
        if let count = participant.postCount, count > 0 {
            return "\(label)，\(count) 帖"
        }
        return label
    }

    /// Merged VoiceOver label for a popular link row.
    public static func linkAccessibilityLabel(_ link: LindoTopicPopularLink) -> String {
        var parts = [link.title]
        if let domain = link.domain, !domain.isEmpty {
            parts.append(domain)
        }
        if let clicks = link.clicks, clicks > 0 {
            parts.append("\(clicks) 次点击")
        }
        return parts.joined(separator: "，")
    }

    private func toggleLinks() {
        let next = !isLinksExpanded
        if theme.reduceMotion {
            internalLinksExpanded = next
        } else {
            withAnimation(.easeOut(duration: 0.16)) {
                internalLinksExpanded = next
            }
        }
        onLinksExpandedChange?(next)
    }

    @ViewBuilder
    private func participantChip(_ participant: LindoTopicParticipant) -> some View {
        let p = theme.palette
        let display = (participant.displayName?.isEmpty == false ? participant.displayName : nil) ?? participant.username
        let chipShape = RoundedRectangle(cornerRadius: p.radius(.pill), style: .continuous)
        let chipVisual = HStack(spacing: 5) {
            LindoAvatar(
                name: display,
                username: participant.username,
                size: 24,
                imageURL: participant.avatarSrc.flatMap(URL.init(string:))
            )
            if let count = participant.postCount, count > 0 {
                Text("\(count)")
                    .font(theme.metaFont(11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(p.surface.inkSecondary)
                    .lineLimit(1)
            }
        }
        .padding(.leading, 3)
        .padding(.trailing, (participant.postCount ?? 0) > 0 ? 7 : 3)
        .padding(.vertical, 3)
        .background(p.surface.cardSurface, in: chipShape)
        .overlay {
            chipShape.stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
        }
        .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
        .contentShape(Rectangle())

        if let onSelectParticipant {
            Button(action: { onSelectParticipant(participant.username) }) {
                chipVisual
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Self.participantAccessibilityLabel(participant))
        } else {
            chipVisual
                .accessibilityElement(children: .combine)
                .accessibilityLabel(Self.participantAccessibilityLabel(participant))
        }
    }

    @ViewBuilder
    private func linkRow(_ link: LindoTopicPopularLink) -> some View {
        let p = theme.palette
        let rowVisual = HStack(alignment: .center, spacing: 8) {
            LindoIcon("ExternalLink", size: 13, color: p.surface.inkTertiary)

            VStack(alignment: .leading, spacing: !(link.domain?.isEmpty ?? true) ? 1 : 0) {
                Text(link.title)
                    .font(theme.readingFont(13.5))
                    .foregroundStyle(p.surface.inkPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                if let domain = link.domain, !domain.isEmpty {
                    Text(domain)
                        .font(theme.metaFont(11.5))
                        .foregroundStyle(p.surface.inkTertiary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let clicks = link.clicks, clicks > 0 {
                Text("\(clicks)")
                    .font(theme.metaFont(11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(p.surface.inkSecondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        p.surface.tonalPill,
                        in: RoundedRectangle(cornerRadius: p.radius(.xs), style: .continuous)
                    )
            }
        }
        .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .contentShape(Rectangle())

        if let onOpenLink {
            Button(action: { onOpenLink(link.url) }) {
                rowVisual
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Self.linkAccessibilityLabel(link))
        } else {
            rowVisual
                .accessibilityElement(children: .combine)
                .accessibilityLabel(Self.linkAccessibilityLabel(link))
        }
    }

    public var body: some View {
        let p = theme.palette
        let cardRadius = p.radius(.md)
        let pillShape = RoundedRectangle(cornerRadius: p.radius(.pill), style: .continuous)

        VStack(alignment: .leading, spacing: 0) {
            if !metrics.isEmpty || !links.isEmpty {
                HStack(alignment: .center, spacing: 8) {
                    if !metrics.isEmpty {
                        LindoMetricStrip(items: metrics, layout: .inline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Spacer(minLength: 0)
                    }

                    if !links.isEmpty {
                        Button(action: toggleLinks) {
                            HStack(spacing: 4) {
                                LindoIcon("Link", size: 12, color: p.accent)
                                Text("热门链接 (\(links.count))")
                                    .font(theme.metaFont(11.5, weight: .medium).monospacedDigit())
                                    .foregroundStyle(p.activeChipFg)
                                    .lineLimit(1)
                                LindoIcon(
                                    isLinksExpanded ? "ChevronUp" : "ChevronDown",
                                    size: 12,
                                    color: p.activeChipFg
                                )
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(p.activeChipBg, in: pillShape)
                            .overlay {
                                pillShape.stroke(p.accent.opacity(0.28), lineWidth: LindoTokens.hairlineWidth)
                            }
                            .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .fixedSize(horizontal: true, vertical: false)
                        .accessibilityLabel("热门链接，共 \(links.count) 条")
                        .accessibilityValue(isLinksExpanded ? "已展开" : "已折叠")
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
            }

            if !participants.isEmpty {
                if !metrics.isEmpty || !links.isEmpty {
                    LindoDivider(soft: true)
                }
                LindoFlowLayout(horizontalSpacing: 6, verticalSpacing: 4) {
                    ForEach(participants) { participant in
                        participantChip(participant)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
            }

            if !links.isEmpty && isLinksExpanded {
                LindoDivider(soft: true)
                VStack(spacing: 0) {
                    ForEach(Array(links.enumerated()), id: \.element.id) { index, link in
                        linkRow(link)
                        if index < links.count - 1 {
                            LindoDivider(soft: true, insetStart: 14)
                        }
                    }
                }
            }
        }
        .background(p.surface.subtleSurface, in: RoundedRectangle(cornerRadius: cardRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
                .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
        }
        .lindoAccessibilityId(accessibilityId)
        .onChange(of: linksExpanded) { next in
            if let next {
                internalLinksExpanded = next
            }
        }
    }
}
