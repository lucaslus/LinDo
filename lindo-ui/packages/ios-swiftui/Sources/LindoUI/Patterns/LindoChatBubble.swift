// Lindo UI iOS / macOS SwiftUI — L5 Patterns: LindoChatBubble (1:1 parity with Android Compose)
import SwiftUI

/// Reply preview reference shared between `LindoChatBubble` and `LindoChatComposerBar`.
public struct LindoChatReplyPreview: Sendable, Equatable {
    public let authorName: String
    public let excerpt: String
    public let onJump: (@Sendable () -> Void)?

    /// Creates a chat reply preview descriptor.
    public init(
        authorName: String,
        excerpt: String,
        onJump: (@Sendable () -> Void)? = nil
    ) {
        self.authorName = authorName
        self.excerpt = excerpt
        self.onJump = onJump
    }

    public static func == (lhs: LindoChatReplyPreview, rhs: LindoChatReplyPreview) -> Bool {
        lhs.authorName == rhs.authorName && lhs.excerpt == rhs.excerpt
    }
}

/// Delivery status for a chat message rendered in `LindoChatBubble`.
public enum LindoChatMessageStatus: String, Sendable, Equatable, Hashable, CaseIterable {
    case sending
    case sent
    case failed
}

/// Custom per-corner rounded rectangle supporting a subtle top-corner tail without iOS 17+ requirements.
private struct LindoChatBubbleShape: Shape {
    let topLeading: CGFloat
    let topTrailing: CGFloat
    let bottomLeading: CGFloat
    let bottomTrailing: CGFloat

    func path(in rect: CGRect) -> Path {
        let maxR = min(rect.width, rect.height) / 2
        let tl = min(maxR, max(0, topLeading))
        let tr = min(maxR, max(0, topTrailing))
        let bl = min(maxR, max(0, bottomLeading))
        let br = min(maxR, max(0, bottomTrailing))

        var p = Path()
        p.move(to: CGPoint(x: rect.minX + tl, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - tr, y: rect.minY))
        if tr > 0 {
            p.addArc(center: CGPoint(x: rect.maxX - tr, y: rect.minY + tr), radius: tr, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        }
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - br))
        if br > 0 {
            p.addArc(center: CGPoint(x: rect.maxX - br, y: rect.maxY - br), radius: br, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        }
        p.addLine(to: CGPoint(x: rect.minX + bl, y: rect.maxY))
        if bl > 0 {
            p.addArc(center: CGPoint(x: rect.minX + bl, y: rect.maxY - bl), radius: bl, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        }
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + tl))
        if tl > 0 {
            p.addArc(center: CGPoint(x: rect.minX + tl, y: rect.minY + tl), radius: tl, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        }
        p.closeSubpath()
        return p
    }
}

/// LD-CHAT-BUBBLE: Chat message bubble supporting continuous message grouping, optional date separator,
/// subtle tail corner, quoted reply preview with jump callback, left-swipe reply gesture (`>= 48pt`),
/// delivery status (`sending`/`sent`/`failed` with retry), and zero-`AnyView` avatar/actions slots.
public struct LindoChatBubble<AvatarContent: View, Actions: View, Content: View>: View {
    @Environment(\.lindoTheme) private var theme
    @GestureState private var swipeOffsetX: CGFloat = 0

    public let isOwn: Bool
    public let senderName: String?
    public let senderAvatar: String?
    public let timestamp: String?
    public let groupedWithPrevious: Bool
    public let dateSeparator: String?
    public let replyPreview: LindoChatReplyPreview?
    public let status: LindoChatMessageStatus
    public let onRetry: (() -> Void)?
    public let onReply: (() -> Void)?
    public let accessibilityId: String?

    private let hasCustomAvatar: Bool
    private let hasActions: Bool
    private let avatarContent: AvatarContent
    private let actions: Actions
    private let content: Content

    /// Creates a chat bubble with custom `avatarContent`, `actions`, and `content` slots.
    public init(
        isOwn: Bool = false,
        senderName: String? = nil,
        senderAvatar: String? = nil,
        timestamp: String? = nil,
        groupedWithPrevious: Bool = false,
        dateSeparator: String? = nil,
        replyPreview: LindoChatReplyPreview? = nil,
        status: LindoChatMessageStatus = .sent,
        onRetry: (() -> Void)? = nil,
        onReply: (() -> Void)? = nil,
        accessibilityId: String? = nil,
        @ViewBuilder avatarContent: () -> AvatarContent,
        @ViewBuilder actions: () -> Actions,
        @ViewBuilder content: () -> Content
    ) {
        self.isOwn = isOwn
        self.senderName = senderName
        self.senderAvatar = senderAvatar
        self.timestamp = timestamp
        self.groupedWithPrevious = groupedWithPrevious
        self.dateSeparator = dateSeparator
        self.replyPreview = replyPreview
        self.status = status
        self.onRetry = onRetry
        self.onReply = onReply
        self.accessibilityId = accessibilityId
        self.hasCustomAvatar = AvatarContent.self != EmptyView.self
        self.hasActions = Actions.self != EmptyView.self
        self.avatarContent = avatarContent()
        self.actions = actions()
        self.content = content()
    }

    /// Creates a chat bubble with a trailing `actions` slot.
    public init(
        isOwn: Bool = false,
        senderName: String? = nil,
        senderAvatar: String? = nil,
        timestamp: String? = nil,
        groupedWithPrevious: Bool = false,
        dateSeparator: String? = nil,
        replyPreview: LindoChatReplyPreview? = nil,
        status: LindoChatMessageStatus = .sent,
        onRetry: (() -> Void)? = nil,
        onReply: (() -> Void)? = nil,
        accessibilityId: String? = nil,
        @ViewBuilder actions: () -> Actions,
        @ViewBuilder content: () -> Content
    ) where AvatarContent == EmptyView {
        self.init(
            isOwn: isOwn,
            senderName: senderName,
            senderAvatar: senderAvatar,
            timestamp: timestamp,
            groupedWithPrevious: groupedWithPrevious,
            dateSeparator: dateSeparator,
            replyPreview: replyPreview,
            status: status,
            onRetry: onRetry,
            onReply: onReply,
            accessibilityId: accessibilityId,
            avatarContent: { EmptyView() },
            actions: actions,
            content: content
        )
    }

    /// Creates a standard chat bubble without extra slots.
    public init(
        isOwn: Bool = false,
        senderName: String? = nil,
        senderAvatar: String? = nil,
        timestamp: String? = nil,
        groupedWithPrevious: Bool = false,
        dateSeparator: String? = nil,
        replyPreview: LindoChatReplyPreview? = nil,
        status: LindoChatMessageStatus = .sent,
        onRetry: (() -> Void)? = nil,
        onReply: (() -> Void)? = nil,
        accessibilityId: String? = nil,
        @ViewBuilder content: () -> Content
    ) where AvatarContent == EmptyView, Actions == EmptyView {
        self.init(
            isOwn: isOwn,
            senderName: senderName,
            senderAvatar: senderAvatar,
            timestamp: timestamp,
            groupedWithPrevious: groupedWithPrevious,
            dateSeparator: dateSeparator,
            replyPreview: replyPreview,
            status: status,
            onRetry: onRetry,
            onReply: onReply,
            accessibilityId: accessibilityId,
            avatarContent: { EmptyView() },
            actions: { EmptyView() },
            content: content
        )
    }

    @ViewBuilder
    private func replyPreviewBlock(_ preview: LindoChatReplyPreview) -> some View {
        let p = theme.palette
        let r = p.radius(.xs)
        let block = HStack(spacing: 0) {
            Rectangle()
                .fill(p.accent)
                .frame(width: 2.5)
            VStack(alignment: .leading, spacing: 2) {
                Text(preview.authorName)
                    .font(theme.metaFont(12, weight: .semibold))
                    .foregroundStyle(p.surface.inkPrimary)
                    .lineLimit(1)
                Text(preview.excerpt)
                    .font(theme.metaFont(12))
                    .foregroundStyle(p.surface.inkSecondary)
                    .lineLimit(2)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(p.surface.canvas.opacity(0.6), in: RoundedRectangle(cornerRadius: r, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: r, style: .continuous))

        if let onJump = preview.onJump {
            Button(action: onJump) {
                block
                    .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("定位到 \(preview.authorName) 的原消息")
        } else {
            block
        }
    }

    public var body: some View {
        let p = theme.palette
        let mainRadius: CGFloat = p.isLightweight ? 0 : 13
        let tailRadius: CGFloat = p.isLightweight ? 0 : 4
        let bubbleShape = LindoChatBubbleShape(
            topLeading: isOwn ? mainRadius : tailRadius,
            topTrailing: isOwn ? tailRadius : mainRadius,
            bottomLeading: mainRadius,
            bottomTrailing: mainRadius
        )
        let bubbleFill: Color = isOwn
            ? (p.isLightweight ? p.surface.tonalPill : p.accent.opacity(0.15))
            : p.surface.subtleSurface
        let avatarURL = senderAvatar.flatMap { $0.isEmpty ? nil : URL(string: $0) }

        VStack(alignment: isOwn ? .trailing : .leading, spacing: 6) {
            if let dateSeparator, !dateSeparator.isEmpty {
                HStack(spacing: 10) {
                    LindoDivider(soft: true)
                    Text(dateSeparator)
                        .font(theme.metaFont(11.5))
                        .foregroundStyle(p.surface.inkTertiary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    LindoDivider(soft: true)
                }
                .padding(.vertical, 6)
            }

            ZStack(alignment: .trailing) {
                if swipeOffsetX < -12 {
                    LindoIcon("Reply", size: 16, color: p.surface.inkSecondary)
                        .padding(.trailing, 8)
                        .accessibilityHidden(true)
                }

                HStack(alignment: .top, spacing: 8) {
                    if isOwn {
                        Spacer(minLength: 32)
                        if status == .sending {
                            LindoSpinner(size: 13, color: p.surface.inkTertiary, label: "发送中")
                                .padding(.top, 8)
                        } else if status == .failed {
                            if let onRetry {
                                LindoIconButton(
                                    iconName: "AlertTriangle",
                                    label: "发送失败，点击重试",
                                    size: .sm,
                                    tone: .danger,
                                    action: onRetry
                                )
                            } else {
                                LindoIcon("AlertTriangle", size: 15, color: p.semantic.danger, accessibilityLabel: "发送失败")
                                    .padding(.top, 8)
                            }
                        }
                        if hasActions { actions }
                        if let onReply {
                            LindoIconButton(iconName: "Reply", label: "回复消息", size: .sm, action: onReply)
                        }
                    } else {
                        if !groupedWithPrevious {
                            if hasCustomAvatar {
                                avatarContent
                                    .frame(width: 32, height: 32)
                                    .clipShape(Circle())
                            } else {
                                LindoAvatar(
                                    name: senderName ?? "?",
                                    username: senderName,
                                    size: 32,
                                    imageURL: avatarURL
                                )
                            }
                        } else {
                            Color.clear
                                .frame(width: 32, height: 1)
                                .accessibilityHidden(true)
                        }
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        if !isOwn && !groupedWithPrevious, let senderName, !senderName.isEmpty {
                            Text(senderName)
                                .font(theme.metaFont(12, weight: .semibold))
                                .foregroundStyle(p.surface.inkPrimary)
                                .lineLimit(1)
                        }

                        if let replyPreview {
                            replyPreviewBlock(replyPreview)
                        }

                        content

                        if let timestamp, !timestamp.isEmpty {
                            HStack(spacing: 4) {
                                Spacer(minLength: 0)
                                Text(timestamp)
                                    .font(theme.metaFont(10.5).monospacedDigit())
                                    .foregroundStyle(p.surface.inkTertiary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: 520, alignment: .leading)
                    .background(bubbleFill, in: bubbleShape)
                    .overlay {
                        if status == .failed {
                            bubbleShape.stroke(
                                p.semantic.dangerBorder,
                                lineWidth: LindoTokens.hairlineWidth
                            )
                        }
                    }

                    if !isOwn {
                        if let onReply {
                            LindoIconButton(iconName: "Reply", label: "回复消息", size: .sm, action: onReply)
                        }
                        if hasActions { actions }
                        Spacer(minLength: 24)
                    }
                }
                .offset(x: swipeOffsetX)
                .animation(theme.reduceMotion ? nil : .easeOut(duration: LindoTokens.motionFastSeconds), value: swipeOffsetX == 0)
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 12, coordinateSpace: .global)
                    .updating($swipeOffsetX) { value, state, _ in
                        guard onReply != nil,
                              abs(value.translation.width) > abs(value.translation.height) else {
                            state = 0
                            return
                        }
                        state = value.translation.width < 0 ? max(-60, value.translation.width) : 0
                    }
                    .onEnded { value in
                        let triggered = onReply != nil
                            && abs(value.translation.width) > abs(value.translation.height)
                            && value.translation.width <= -48
                        if triggered {
                            onReply?()
                        }
                    },
                including: onReply != nil ? .all : .none
            )
        }
        .padding(.top, groupedWithPrevious ? 4 : 12)
        .lindoAccessibilityId(accessibilityId)
    }
}
