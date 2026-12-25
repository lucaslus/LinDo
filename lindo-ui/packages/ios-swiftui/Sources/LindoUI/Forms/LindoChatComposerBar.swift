// Lindo UI iOS / macOS SwiftUI — L2 Forms: LindoChatComposerBar (1:1 parity with Android Compose)
import SwiftUI

/// LD-CHAT-COMPOSER: Adaptive chat input bar with `+` tools toggle, reply preview strip,
/// `LindoUploadStatusBar` host slot, adaptive multiline editor, and round send/spinner action button.
public struct LindoChatComposerBar<LeadingSlot: View, UploadStatusSlot: View, ToolsSlot: View>: View {
    @Environment(\.lindoTheme) private var theme
    @FocusState private var isFocused: Bool

    @Binding public var value: String
    public let onChange: ((String) -> Void)?
    public let onSend: () -> Void
    public let placeholder: String
    public let sending: Bool
    public let enabled: Bool
    public let canSend: Bool?
    public let submitOnEnter: Bool
    public let replyPreview: LindoChatReplyPreview?
    public let onCancelReply: (() -> Void)?
    public let onToggleTools: (() -> Void)?
    public let toolsOpen: Bool
    public let maxLines: Int
    public let sendLabel: String
    public let accessibilityId: String?

    private let hasLeadingSlot: Bool
    private let hasUploadStatusSlot: Bool
    private let hasToolsSlot: Bool
    private let leadingSlot: LeadingSlot
    private let uploadStatusSlot: UploadStatusSlot
    private let toolsSlot: ToolsSlot

    /// Creates a chat composer bar with `leadingSlot`, `uploadStatusSlot`, and `toolsSlot`.
    public init(
        value: Binding<String>,
        onChange: ((String) -> Void)? = nil,
        onSend: @escaping () -> Void,
        placeholder: String = "输入消息…",
        sending: Bool = false,
        enabled: Bool = true,
        canSend: Bool? = nil,
        submitOnEnter: Bool = true,
        replyPreview: LindoChatReplyPreview? = nil,
        onCancelReply: (() -> Void)? = nil,
        onToggleTools: (() -> Void)? = nil,
        toolsOpen: Bool = false,
        maxLines: Int = 5,
        sendLabel: String = "发送",
        accessibilityId: String? = nil,
        @ViewBuilder leadingSlot: () -> LeadingSlot,
        @ViewBuilder uploadStatusSlot: () -> UploadStatusSlot,
        @ViewBuilder toolsSlot: () -> ToolsSlot
    ) {
        self._value = value
        self.onChange = onChange
        self.onSend = onSend
        self.placeholder = placeholder
        self.sending = sending
        self.enabled = enabled
        self.canSend = canSend
        self.submitOnEnter = submitOnEnter
        self.replyPreview = replyPreview
        self.onCancelReply = onCancelReply
        self.onToggleTools = onToggleTools
        self.toolsOpen = toolsOpen
        self.maxLines = max(1, maxLines)
        self.sendLabel = sendLabel
        self.accessibilityId = accessibilityId
        self.hasLeadingSlot = LeadingSlot.self != EmptyView.self
        self.hasUploadStatusSlot = UploadStatusSlot.self != EmptyView.self
        self.hasToolsSlot = ToolsSlot.self != EmptyView.self
        self.leadingSlot = leadingSlot()
        self.uploadStatusSlot = uploadStatusSlot()
        self.toolsSlot = toolsSlot()
    }

    /// Creates a chat composer bar with an `uploadStatusSlot`.
    public init(
        value: Binding<String>,
        onChange: ((String) -> Void)? = nil,
        onSend: @escaping () -> Void,
        placeholder: String = "输入消息…",
        sending: Bool = false,
        enabled: Bool = true,
        canSend: Bool? = nil,
        submitOnEnter: Bool = true,
        replyPreview: LindoChatReplyPreview? = nil,
        onCancelReply: (() -> Void)? = nil,
        onToggleTools: (() -> Void)? = nil,
        toolsOpen: Bool = false,
        maxLines: Int = 5,
        sendLabel: String = "发送",
        accessibilityId: String? = nil,
        @ViewBuilder uploadStatusSlot: () -> UploadStatusSlot
    ) where LeadingSlot == EmptyView, ToolsSlot == EmptyView {
        self.init(
            value: value,
            onChange: onChange,
            onSend: onSend,
            placeholder: placeholder,
            sending: sending,
            enabled: enabled,
            canSend: canSend,
            submitOnEnter: submitOnEnter,
            replyPreview: replyPreview,
            onCancelReply: onCancelReply,
            onToggleTools: onToggleTools,
            toolsOpen: toolsOpen,
            maxLines: maxLines,
            sendLabel: sendLabel,
            accessibilityId: accessibilityId,
            leadingSlot: { EmptyView() },
            uploadStatusSlot: uploadStatusSlot,
            toolsSlot: { EmptyView() }
        )
    }

    /// Creates a standard chat composer bar without custom slots.
    public init(
        value: Binding<String>,
        onChange: ((String) -> Void)? = nil,
        onSend: @escaping () -> Void,
        placeholder: String = "输入消息…",
        sending: Bool = false,
        enabled: Bool = true,
        canSend: Bool? = nil,
        submitOnEnter: Bool = true,
        replyPreview: LindoChatReplyPreview? = nil,
        onCancelReply: (() -> Void)? = nil,
        onToggleTools: (() -> Void)? = nil,
        toolsOpen: Bool = false,
        maxLines: Int = 5,
        sendLabel: String = "发送",
        accessibilityId: String? = nil
    ) where LeadingSlot == EmptyView, UploadStatusSlot == EmptyView, ToolsSlot == EmptyView {
        self.init(
            value: value,
            onChange: onChange,
            onSend: onSend,
            placeholder: placeholder,
            sending: sending,
            enabled: enabled,
            canSend: canSend,
            submitOnEnter: submitOnEnter,
            replyPreview: replyPreview,
            onCancelReply: onCancelReply,
            onToggleTools: onToggleTools,
            toolsOpen: toolsOpen,
            maxLines: maxLines,
            sendLabel: sendLabel,
            accessibilityId: accessibilityId,
            leadingSlot: { EmptyView() },
            uploadStatusSlot: { EmptyView() },
            toolsSlot: { EmptyView() }
        )
    }

    /// Pure send-readiness resolver matching the cross-platform Wave 2 contract.
    public static func resolvesCanSend(value: String, sending: Bool, enabled: Bool, override: Bool?) -> Bool {
        if let override { return override && !sending && enabled }
        return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !sending && enabled
    }

    private var effectiveCanSend: Bool {
        Self.resolvesCanSend(value: value, sending: sending, enabled: enabled, override: canSend)
    }

    public var body: some View {
        let p = theme.palette
        let inputRadius: CGFloat = p.isLightweight ? 4 : 20
        let sendReady = effectiveCanSend

        VStack(alignment: .leading, spacing: 0) {
            LindoDivider(soft: true)

            if let replyPreview {
                HStack(spacing: 8) {
                    Rectangle()
                        .fill(p.accent)
                        .frame(width: 2.5, height: 28)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("回复 \(replyPreview.authorName)")
                            .font(theme.metaFont(12, weight: .semibold))
                            .foregroundStyle(p.surface.inkPrimary)
                            .lineLimit(1)
                        Text(replyPreview.excerpt)
                            .font(theme.metaFont(12))
                            .foregroundStyle(p.surface.inkTertiary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if let onCancelReply {
                        LindoIconButton(iconName: "Close", label: "取消回复", size: .sm, enabled: !sending, action: onCancelReply)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)
            }

            if hasUploadStatusSlot {
                uploadStatusSlot
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
            }

            HStack(alignment: .bottom, spacing: 6) {
                if let onToggleTools {
                    LindoIconButton(
                        iconName: toolsOpen ? "Close" : "Plus",
                        label: toolsOpen ? "收起工具栏" : "展开聊天工具",
                        size: .md,
                        active: toolsOpen,
                        enabled: enabled,
                        action: onToggleTools
                    )
                }

                if hasLeadingSlot {
                    leadingSlot
                }

                TextField(
                    "",
                    text: $value,
                    prompt: Text(placeholder).foregroundColor(p.surface.inkTertiary),
                    axis: .vertical
                )
                .lineLimit(1...maxLines)
                .textFieldStyle(.plain)
                .font(theme.readingFont(14.5))
                .foregroundStyle(p.surface.inkPrimary)
                .tint(p.accent)
                .focused($isFocused)
                .disabled(!enabled || sending)
                .onSubmit {
                    if submitOnEnter && sendReady {
                        onSend()
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(minHeight: LindoTokens.mobileMinHitTarget)
                .background(p.surface.subtleSurface, in: RoundedRectangle(cornerRadius: inputRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: inputRadius, style: .continuous)
                        .stroke(isFocused ? p.accent : p.surface.hairline, lineWidth: isFocused ? 1 : LindoTokens.hairlineWidth)
                }

                Button(action: {
                    if sendReady { onSend() }
                }) {
                    ZStack {
                        let highlightSend = sendReady || sending
                        let sendFill = highlightSend ? p.activeChipBg : p.surface.tonalPill
                        let sendBorder = highlightSend ? p.accent.opacity(0.45) : p.surface.hairline
                        Group {
                            if p.isLightweight {
                                Rectangle()
                                    .fill(sendFill)
                                    .overlay(Rectangle().stroke(sendBorder, lineWidth: LindoTokens.hairlineWidth))
                            } else {
                                Circle()
                                    .fill(sendFill)
                                    .overlay(Circle().stroke(sendBorder, lineWidth: LindoTokens.hairlineWidth))
                            }
                        }
                        .frame(width: 36, height: 36)

                        if sending {
                            LindoSpinner(size: 14, color: p.accent, label: "发送中")
                        } else {
                            LindoIcon("Send", size: 16, color: sendReady ? p.accent : p.surface.inkTertiary)
                        }
                    }
                    .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!sendReady)
                .accessibilityLabel(sending ? "正在发送" : sendLabel)
                .lindoAccessibilityId("lindo.chatComposer.send")
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)

            if toolsOpen && hasToolsSlot {
                LindoDivider(soft: true)
                toolsSlot
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
            }
        }
        .background(p.surface.canvas)
        .opacity(enabled ? 1.0 : 0.5)
        .lindoAccessibilityId(accessibilityId)
        .onChange(of: value) { next in
            onChange?(next)
        }
    }
}
