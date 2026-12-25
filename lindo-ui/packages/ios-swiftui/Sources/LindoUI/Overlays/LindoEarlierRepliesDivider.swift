// Lindo UI iOS / macOS SwiftUI — L4 Overlays: LindoEarlierRepliesDivider (LD-EARLIER-DIVIDER, Wave 3 P2)
import SwiftUI

/// Lifecycle state for `LindoEarlierRepliesDivider`.
public enum LindoEarlierRepliesState: String, Sendable, Equatable, Hashable, CaseIterable {
    case idle
    case loading
    case error
}

/// LD-EARLIER-DIVIDER: Centered hairline divider with an anti-flash delayed loading pill and
/// semantic error retry trigger for loading earlier topic replies.
public struct LindoEarlierRepliesDivider: View {
    @Environment(\.lindoTheme) private var theme

    public let state: LindoEarlierRepliesState
    public let label: String
    public let loadingLabel: String
    public let errorText: String
    public let retryLabel: String
    public let remainingCount: Int?
    public let delayMs: Int
    public let onLoadEarlier: (() -> Void)?
    public let onRetry: (() -> Void)?
    public let accessibilityId: String?

    @State private var showLoadingVisual: Bool = false
    @State private var delayTask: Task<Void, Never>? = nil

    /// Creates an earlier-replies hairline divider.
    public init(
        state: LindoEarlierRepliesState = .idle,
        label: String = "加载更早回复",
        loadingLabel: String = "正在加载更早回复…",
        errorText: String = "加载更早回复失败",
        retryLabel: String = "重试",
        remainingCount: Int? = nil,
        delayMs: Int = 140,
        onLoadEarlier: (() -> Void)? = nil,
        onRetry: (() -> Void)? = nil,
        accessibilityId: String? = nil
    ) {
        self.state = state
        self.label = label
        self.loadingLabel = loadingLabel
        self.errorText = errorText
        self.retryLabel = retryLabel
        self.remainingCount = remainingCount
        self.delayMs = delayMs
        self.onLoadEarlier = onLoadEarlier
        self.onRetry = onRetry
        self.accessibilityId = accessibilityId
    }

    /// Normalizes anti-flash delay milliseconds to a non-negative integer.
    public static func normalizedDelayMs(_ raw: Int) -> Int {
        max(0, raw)
    }

    /// Formats the idle pill label with an optional positive remaining reply count.
    public static func formattedIdleLabel(label: String, remainingCount: Int?) -> String {
        if let count = remainingCount, count > 0 {
            return "\(label) (\(count))"
        }
        return label
    }

    private func syncLoadingState(_ next: LindoEarlierRepliesState) {
        delayTask?.cancel()
        delayTask = nil

        guard next == .loading else {
            showLoadingVisual = false
            return
        }

        let safeDelay = Self.normalizedDelayMs(delayMs)
        if safeDelay == 0 {
            showLoadingVisual = true
            return
        }

        showLoadingVisual = false
        delayTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(safeDelay) * 1_000_000)
            guard !Task.isCancelled else { return }
            showLoadingVisual = true
        }
    }

    public var body: some View {
        let p = theme.palette
        let pillRadius = p.radius(.pill)

        HStack(spacing: 10) {
            LindoDivider(soft: true)
                .frame(minWidth: 12)

            Group {
                switch state {
                case .idle:
                    idleButton(pillRadius: pillRadius, interactive: onLoadEarlier != nil)
                        .layoutPriority(1)
                case .loading:
                    if showLoadingVisual {
                        HStack(spacing: 6) {
                            LindoSpinner(size: 13, color: p.surface.inkSecondary, label: nil)
                            Text(loadingLabel)
                                .font(theme.metaFont(12.5, weight: .medium))
                                .foregroundStyle(p.surface.inkSecondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .frame(minHeight: LindoTokens.mobileMinHitTarget)
                        .background(
                            p.surface.subtleSurface,
                            in: RoundedRectangle(cornerRadius: pillRadius, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: pillRadius, style: .continuous)
                                .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(loadingLabel)
                    } else {
                        idleButton(pillRadius: pillRadius, interactive: false)
                    }
                case .error:
                    HStack(spacing: 6) {
                        HStack(spacing: 4) {
                            LindoIcon("AlertTriangle", size: 13, color: p.semantic.danger)
                            Text(errorText)
                                .font(theme.metaFont(12.5, weight: .medium))
                                .foregroundStyle(p.semantic.danger)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        if let onRetry {
                            Button(action: onRetry) {
                                Text(retryLabel)
                                    .font(theme.metaFont(12, weight: .medium))
                                    .foregroundStyle(p.surface.inkPrimary)
                                    .lineLimit(1)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(
                                        p.surface.subtleSurface,
                                        in: RoundedRectangle(cornerRadius: pillRadius, style: .continuous)
                                    )
                                    .overlay {
                                        RoundedRectangle(cornerRadius: pillRadius, style: .continuous)
                                            .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
                                    }
                                    .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .fixedSize(horizontal: true, vertical: false)
                            .layoutPriority(1)
                            .accessibilityLabel("\(errorText)，\(retryLabel)")
                        }
                    }
                }
            }

            LindoDivider(soft: true)
                .frame(minWidth: 12)
        }
        .padding(.vertical, 4)
        .lindoAccessibilityId(accessibilityId)
        .onAppear {
            syncLoadingState(state)
        }
        .onChange(of: state) { next in
            syncLoadingState(next)
        }
        .onChange(of: delayMs) { _ in
            syncLoadingState(state)
        }
        .onDisappear {
            delayTask?.cancel()
            delayTask = nil
        }
    }

    @ViewBuilder
    private func idleButton(pillRadius: CGFloat, interactive: Bool) -> some View {
        let p = theme.palette
        let pillBody = HStack(spacing: 5) {
            LindoIcon("ChevronUp", size: 13, color: p.surface.inkSecondary)
            Text(label)
                .font(theme.metaFont(12.5, weight: .medium))
                .foregroundStyle(p.surface.inkSecondary)
                .lineLimit(1)
            if let count = remainingCount, count > 0 {
                Text("\(count)")
                    .font(theme.metaFont(11.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(p.surface.inkTertiary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(
                        p.surface.tonalPill,
                        in: RoundedRectangle(cornerRadius: p.radius(.xs), style: .continuous)
                    )
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            p.surface.subtleSurface,
            in: RoundedRectangle(cornerRadius: pillRadius, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: pillRadius, style: .continuous)
                .stroke(p.surface.hairline, lineWidth: LindoTokens.hairlineWidth)
        }
        .frame(minWidth: LindoTokens.mobileMinHitTarget, minHeight: LindoTokens.mobileMinHitTarget)
        .contentShape(Rectangle())

        if interactive, let onLoadEarlier {
            Button(action: onLoadEarlier) {
                pillBody
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Self.formattedIdleLabel(label: label, remainingCount: remainingCount))
        } else {
            pillBody
                .opacity(state == .loading ? 0.72 : 1.0)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(Self.formattedIdleLabel(label: label, remainingCount: remainingCount))
        }
    }
}
