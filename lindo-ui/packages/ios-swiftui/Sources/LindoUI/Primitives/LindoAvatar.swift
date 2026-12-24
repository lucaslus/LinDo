// Lindo UI iOS / macOS SwiftUI — L1 Primitives: LindoAvatar (1:1 parity with Android Compose SmartAvatar)
import SwiftUI

public enum LindoAvatarSize: CGFloat, Sendable {
    case xs = 20
    case sm = 28
    case md = 36
    case lg = 48
    case xl = 64
}

public enum LindoAvatarShape: String, Sendable, Hashable {
    case circle, rounded, square
}

public enum LindoAvatarRing: String, Sendable, Hashable {
    case none, accent, subtle
}

public struct LindoAvatarFlair: Sendable {
    public let iconName: String?
    public let bgColor: Color?
    public let fgColor: Color?
    public let label: String?

    public init(iconName: String? = nil, bgColor: Color? = nil, fgColor: Color? = nil, label: String? = nil) {
        self.iconName = iconName
        self.bgColor = bgColor
        self.fgColor = fgColor
        self.label = label
    }
}

/// LD-AVATAR: Canonical SmartAvatar with automatic LINUX DO site rules (`@neo` 12% square + ice-blue glow, `g-merchant` gold glow).
public struct LindoAvatar<ImageContent: View>: View {
    @Environment(\.lindoTheme) private var theme

    public let name: String
    public let username: String?
    public let primaryGroupName: String?
    public let autoSiteRules: Bool?
    public let size: CGFloat
    public let shape: LindoAvatarShape?
    public let glow: LindoAvatarGlow?
    public let ring: LindoAvatarRing
    public let flair: LindoAvatarFlair?
    public let statusEmoji: String?
    public let online: Bool
    public let imageURL: URL?
    public let onClick: (() -> Void)?
    private let hasCustomImage: Bool
    private let imageContent: ImageContent

    public init(
        name: String,
        username: String? = nil,
        primaryGroupName: String? = nil,
        autoSiteRules: Bool? = nil,
        size: CGFloat = LindoAvatarSize.md.rawValue,
        shape: LindoAvatarShape? = nil,
        glow: LindoAvatarGlow? = nil,
        ring: LindoAvatarRing = .none,
        flair: LindoAvatarFlair? = nil,
        statusEmoji: String? = nil,
        online: Bool = false,
        imageURL: URL? = nil,
        onClick: (() -> Void)? = nil,
        @ViewBuilder imageContent: () -> ImageContent
    ) {
        self.name = name
        self.username = username
        self.primaryGroupName = primaryGroupName
        self.autoSiteRules = autoSiteRules
        self.size = size
        self.shape = shape
        self.glow = glow
        self.ring = ring
        self.flair = flair
        self.statusEmoji = statusEmoji
        self.online = online
        self.imageURL = imageURL
        self.onClick = onClick
        self.hasCustomImage = true
        self.imageContent = imageContent()
    }

    public init(
        name: String,
        username: String? = nil,
        primaryGroupName: String? = nil,
        autoSiteRules: Bool? = nil,
        size: CGFloat = LindoAvatarSize.md.rawValue,
        shape: LindoAvatarShape? = nil,
        glow: LindoAvatarGlow? = nil,
        ring: LindoAvatarRing = .none,
        flair: LindoAvatarFlair? = nil,
        statusEmoji: String? = nil,
        online: Bool = false,
        imageURL: URL? = nil,
        onClick: (() -> Void)? = nil
    ) where ImageContent == EmptyView {
        self.name = name
        self.username = username
        self.primaryGroupName = primaryGroupName
        self.autoSiteRules = autoSiteRules
        self.size = size
        self.shape = shape
        self.glow = glow
        self.ring = ring
        self.flair = flair
        self.statusEmoji = statusEmoji
        self.online = online
        self.imageURL = imageURL
        self.onClick = onClick
        self.hasCustomImage = false
        self.imageContent = EmptyView()
    }

    private var initialLetter: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.first.map { String($0).uppercased() } ?? "?"
    }

    public var body: some View {
        let p = theme.palette
        let effectiveAuto = autoSiteRules ?? theme.defaults.avatarAutoSiteRules
        let handle = username ?? name
        let isSquare = shape != nil ? (shape == .square) : (effectiveAuto && isLindoSquareAvatarUser(handle))
        let effectiveGlow: LindoAvatarGlow = {
            if p.isLightweight { return .none }
            if let glow { return glow }
            return effectiveAuto ? resolveLindoAvatarGlow(username: handle, primaryGroupName: primaryGroupName) : .none
        }()
        let glowColor = effectiveGlow.color
        let cornerRadius: CGFloat = {
            if p.isLightweight { return 0 }
            if shape == .rounded { return 6 }
            if isSquare { return (size * 0.12).rounded() }
            return size / 2
        }()
        let clipShape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        let avatarView = ZStack(alignment: .bottomTrailing) {
            ZStack {
                p.surface.subtleSurface
                if hasCustomImage {
                    imageContent
                        .frame(width: size, height: size)
                } else if let imageURL {
                    AsyncImage(url: imageURL) { phase in
                        if case .success(let image) = phase {
                            image.resizable().scaledToFill()
                        } else {
                            initialFallback
                        }
                    }
                    .frame(width: size, height: size)
                } else {
                    initialFallback
                }
            }
            .frame(width: size, height: size)
            .clipShape(clipShape)
            .overlay {
                clipShape.stroke(
                    ring == .accent
                        ? p.accent
                        : (glowColor?.opacity(0.6) ?? p.surface.hairline),
                    lineWidth: ring == .accent ? 1.5 : ((glowColor != nil || ring == .subtle) ? 1 : LindoTokens.hairlineWidth)
                )
            }
            .shadow(color: glowColor?.opacity(0.45) ?? .clear, radius: glowColor != nil ? min(8, max(3, size * 0.16)) : 0)

            if !p.isLightweight, let flair, size >= 28 {
                let fSize: CGFloat = size >= 60 ? 24 : (size >= 48 ? 20 : (size >= 36 ? 17 : 14))
                ZStack {
                    Circle().fill(flair.bgColor ?? p.surface.elevatedSurface)
                    if let iconName = flair.iconName {
                        LindoIcon(iconName, size: fSize * 0.62, color: flair.fgColor ?? p.surface.inkPrimary)
                    }
                }
                .frame(width: fSize, height: fSize)
                .overlay(Circle().stroke(p.surface.canvas, lineWidth: 1))
                .offset(x: 2, y: 2)
            } else if let statusEmoji, !statusEmoji.isEmpty, size >= 24 {
                Text(statusEmoji)
                    .font(.system(size: max(10, size * 0.32)))
                    .offset(x: 2, y: 2)
            } else if online {
                let dotSize = max(7, size * 0.24)
                Circle()
                    .fill(p.semantic.success)
                    .frame(width: dotSize, height: dotSize)
                    .overlay(Circle().stroke(p.surface.canvas, lineWidth: 1.5))
            }
        }
        .frame(width: size, height: size)

        if let onClick {
            Button(action: onClick) {
                avatarView.contentShape(clipShape)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(name)
        } else {
            avatarView.accessibilityLabel(name)
        }
    }

    private var initialFallback: some View {
        Text(initialLetter)
            .font(.system(size: max(10, size * 0.42), weight: .semibold))
            .foregroundStyle(theme.palette.surface.inkSecondary)
    }
}
