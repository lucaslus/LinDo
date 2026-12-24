// Lindo UI iOS / macOS SwiftUI — L0 Foundations: SVG Path Parser, LindoIcon, LindoBrandMark, LindoDivider
import CoreGraphics
import Foundation
import SwiftUI

/// Thread-safe SVG 1.1 path data parser (`M/L/H/V/C/S/Q/T/A/Z`, upper + lower) with bounded LRU eviction cache.
public final class LindoSVGPathParser: @unchecked Sendable {
    private static let lock = NSLock()
    private static let maxCacheEntries = 512
    private static var cache: [String: CGPath] = [:]
    private static var lruKeys: [String] = []

    public static func clearCache() {
        lock.lock()
        cache.removeAll(keepingCapacity: false)
        lruKeys.removeAll(keepingCapacity: false)
        lock.unlock()
    }

    public static var cachedCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return cache.count
    }

    public static func cgPath(from d: String) -> CGPath {
        lock.lock()
        if let hit = cache[d] {
            if let idx = lruKeys.firstIndex(of: d) {
                lruKeys.remove(at: idx)
                lruKeys.append(d)
            }
            lock.unlock()
            return hit
        }
        lock.unlock()

        let parsed = parse(d)
        lock.lock()
        if cache[d] == nil {
            if lruKeys.count >= maxCacheEntries {
                let oldest = lruKeys.removeFirst()
                cache.removeValue(forKey: oldest)
            }
            lruKeys.append(d)
        }
        cache[d] = parsed
        lock.unlock()
        return parsed
    }

    private static func parse(_ d: String) -> CGPath {
        let path = CGMutablePath()
        let chars = Array(d.utf8)
        let count = chars.count
        var idx = 0

        func skipSep() {
            while idx < count {
                let c = chars[idx]
                if c == 32 || c == 9 || c == 10 || c == 13 || c == 44 { // space, tab, \n, \r, ','
                    idx += 1
                } else {
                    break
                }
            }
        }

        func isLetter(_ c: UInt8) -> Bool {
            (c >= 65 && c <= 90) || (c >= 97 && c <= 122)
        }

        func readFlag() -> Bool? {
            skipSep()
            guard idx < count else { return nil }
            let c = chars[idx]
            if c == 48 { idx += 1; return false } // '0'
            if c == 49 { idx += 1; return true }  // '1'
            return nil
        }

        func readNumber() -> CGFloat? {
            skipSep()
            guard idx < count else { return nil }
            let start = idx
            if chars[idx] == 43 || chars[idx] == 45 { // '+' or '-'
                idx += 1
            }
            var hasDigit = false
            while idx < count && chars[idx] >= 48 && chars[idx] <= 57 {
                hasDigit = true
                idx += 1
            }
            if idx < count && chars[idx] == 46 { // '.'
                idx += 1
                while idx < count && chars[idx] >= 48 && chars[idx] <= 57 {
                    hasDigit = true
                    idx += 1
                }
            }
            guard hasDigit else {
                idx = start
                return nil
            }
            if idx < count && (chars[idx] == 101 || chars[idx] == 69) { // 'e' or 'E'
                let expStart = idx
                idx += 1
                if idx < count && (chars[idx] == 43 || chars[idx] == 45) {
                    idx += 1
                }
                var expDigits = false
                while idx < count && chars[idx] >= 48 && chars[idx] <= 57 {
                    expDigits = true
                    idx += 1
                }
                if !expDigits {
                    idx = expStart
                }
            }
            let slice = String(decoding: chars[start..<idx], as: UTF8.self)
            guard let val = Double(slice) else { return nil }
            return CGFloat(val)
        }

        var current = CGPoint.zero
        var subpathStart = CGPoint.zero
        var lastControl: CGPoint? = nil
        var lastCmd: UInt8 = 0
        var activeCmd: UInt8 = 0

        while idx < count {
            skipSep()
            guard idx < count else { break }

            if isLetter(chars[idx]) {
                activeCmd = chars[idx]
                idx += 1
            } else if activeCmd == 0 {
                break
            } else if activeCmd == 77 { // 'M' implicit -> 'L'
                activeCmd = 76
            } else if activeCmd == 109 { // 'm' implicit -> 'l'
                activeCmd = 108
            }

            switch activeCmd {
            case 77, 109: // M, m
                guard let x = readNumber(), let y = readNumber() else { idx = count; break }
                let pt = activeCmd == 109 ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                path.move(to: pt)
                current = pt
                subpathStart = pt
                lastControl = nil
            case 76, 108: // L, l
                guard let x = readNumber(), let y = readNumber() else { idx = count; break }
                let pt = activeCmd == 108 ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                path.addLine(to: pt)
                current = pt
                lastControl = nil
            case 72, 104: // H, h
                guard let x = readNumber() else { idx = count; break }
                let pt = CGPoint(x: activeCmd == 104 ? current.x + x : x, y: current.y)
                path.addLine(to: pt)
                current = pt
                lastControl = nil
            case 86, 118: // V, v
                guard let y = readNumber() else { idx = count; break }
                let pt = CGPoint(x: current.x, y: activeCmd == 118 ? current.y + y : y)
                path.addLine(to: pt)
                current = pt
                lastControl = nil
            case 67, 99: // C, c
                guard let x1 = readNumber(), let y1 = readNumber(),
                      let x2 = readNumber(), let y2 = readNumber(),
                      let x = readNumber(), let y = readNumber() else { idx = count; break }
                let rel = activeCmd == 99
                let c1 = rel ? CGPoint(x: current.x + x1, y: current.y + y1) : CGPoint(x: x1, y: y1)
                let c2 = rel ? CGPoint(x: current.x + x2, y: current.y + y2) : CGPoint(x: x2, y: y2)
                let end = rel ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                path.addCurve(to: end, control1: c1, control2: c2)
                current = end
                lastControl = c2
            case 83, 115: // S, s
                guard let x2 = readNumber(), let y2 = readNumber(),
                      let x = readNumber(), let y = readNumber() else { idx = count; break }
                let rel = activeCmd == 115
                let c1: CGPoint
                if (lastCmd == 67 || lastCmd == 99 || lastCmd == 83 || lastCmd == 115), let lc = lastControl {
                    c1 = CGPoint(x: 2 * current.x - lc.x, y: 2 * current.y - lc.y)
                } else {
                    c1 = current
                }
                let c2 = rel ? CGPoint(x: current.x + x2, y: current.y + y2) : CGPoint(x: x2, y: y2)
                let end = rel ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                path.addCurve(to: end, control1: c1, control2: c2)
                current = end
                lastControl = c2
            case 81, 113: // Q, q
                guard let x1 = readNumber(), let y1 = readNumber(),
                      let x = readNumber(), let y = readNumber() else { idx = count; break }
                let rel = activeCmd == 113
                let c1 = rel ? CGPoint(x: current.x + x1, y: current.y + y1) : CGPoint(x: x1, y: y1)
                let end = rel ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                path.addQuadCurve(to: end, control: c1)
                current = end
                lastControl = c1
            case 84, 116: // T, t
                guard let x = readNumber(), let y = readNumber() else { idx = count; break }
                let rel = activeCmd == 116
                let c1: CGPoint
                if (lastCmd == 81 || lastCmd == 113 || lastCmd == 84 || lastCmd == 116), let lc = lastControl {
                    c1 = CGPoint(x: 2 * current.x - lc.x, y: 2 * current.y - lc.y)
                } else {
                    c1 = current
                }
                let end = rel ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                path.addQuadCurve(to: end, control: c1)
                current = end
                lastControl = c1
            case 65, 97: // A, a (SVG elliptical arc -> cubic Bezier segments per W3C F.6.5/F.6.6)
                guard let rx = readNumber(), let ry = readNumber(),
                      let rot = readNumber(),
                      let largeArc = readFlag(), let sweep = readFlag(),
                      let x = readNumber(), let y = readNumber() else { idx = count; break }
                let end = activeCmd == 97 ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                addSVGArc(to: path, from: current, to: end, rx: rx, ry: ry, angleDeg: rot, largeArc: largeArc, sweep: sweep)
                current = end
                lastControl = nil
            case 90, 122: // Z, z
                path.closeSubpath()
                current = subpathStart
                lastControl = nil
                activeCmd = 0
            default:
                idx = count
            }
            lastCmd = activeCmd
        }

        return path
    }

    private static func addSVGArc(
        to path: CGMutablePath,
        from p0: CGPoint,
        to p1: CGPoint,
        rx rawRx: CGFloat,
        ry rawRy: CGFloat,
        angleDeg: CGFloat,
        largeArc: Bool,
        sweep: Bool
    ) {
        if p0 == p1 { return }
        var rx = abs(Double(rawRx))
        var ry = abs(Double(rawRy))
        if rx < 1e-6 || ry < 1e-6 {
            path.addLine(to: p1)
            return
        }

        let phi = Double(angleDeg) * .pi / 180.0
        let cosPhi = cos(phi)
        let sinPhi = sin(phi)

        let dx2 = Double(p0.x - p1.x) / 2.0
        let dy2 = Double(p0.y - p1.y) / 2.0
        let x1p = cosPhi * dx2 + sinPhi * dy2
        let y1p = -sinPhi * dx2 + cosPhi * dy2

        let lambda = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry)
        if lambda > 1.0 {
            let scale = sqrt(lambda)
            rx *= scale
            ry *= scale
        }

        let rxSq = rx * rx
        let rySq = ry * ry
        let x1pSq = x1p * x1p
        let y1pSq = y1p * y1p

        let num = max(0.0, rxSq * rySq - rxSq * y1pSq - rySq * x1pSq)
        let den = rxSq * y1pSq + rySq * x1pSq
        let factor = (largeArc == sweep ? -1.0 : 1.0) * sqrt(den > 1e-12 ? num / den : 0.0)
        let cxp = factor * (rx * y1p / ry)
        let cyp = factor * (-ry * x1p / rx)

        let cx = cosPhi * cxp - sinPhi * cyp + Double(p0.x + p1.x) / 2.0
        let cy = sinPhi * cxp + cosPhi * cyp + Double(p0.y + p1.y) / 2.0

        func angle(_ ux: Double, _ uy: Double, _ vx: Double, _ vy: Double) -> Double {
            let dot = ux * vx + uy * vy
            let len = sqrt((ux * ux + uy * uy) * (vx * vx + vy * vy))
            let ratio = max(-1.0, min(1.0, len > 1e-12 ? dot / len : 1.0))
            let sign = (ux * vy - uy * vx) < 0 ? -1.0 : 1.0
            return sign * acos(ratio)
        }

        let ux = (x1p - cxp) / rx
        let uy = (y1p - cyp) / ry
        let vx = (-x1p - cxp) / rx
        let vy = (-y1p - cyp) / ry

        let theta1 = angle(1.0, 0.0, ux, uy)
        var dTheta = angle(ux, uy, vx, vy)
        if !sweep && dTheta > 0 { dTheta -= 2.0 * .pi }
        if sweep && dTheta < 0 { dTheta += 2.0 * .pi }

        let segments = max(1, Int(ceil(abs(dTheta) / (.pi / 2.0))))
        let delta = dTheta / Double(segments)
        let alpha = (4.0 / 3.0) * tan(delta / 4.0)

        for seg in 0..<segments {
            let t1 = theta1 + Double(seg) * delta
            let t2 = t1 + delta
            let cos1 = cos(t1), sin1 = sin(t1)
            let cos2 = cos(t2), sin2 = sin(t2)

            let e1x = cos1 - alpha * sin1
            let e1y = sin1 + alpha * cos1
            let e2x = cos2 + alpha * sin2
            let e2y = sin2 - alpha * cos2

            func map(_ ex: Double, _ ey: Double) -> CGPoint {
                let x = cosPhi * (rx * ex) - sinPhi * (ry * ey) + cx
                let y = sinPhi * (rx * ex) + cosPhi * (ry * ey) + cy
                return CGPoint(x: x, y: y)
            }

            path.addCurve(to: map(cos2, sin2), control1: map(e1x, e1y), control2: map(e2x, e2y))
        }
    }
}

/// LD-ICON: Crisp Retina Canvas renderer for all 157 canonical Lindo icons + custom registered vectors.
public struct LindoIcon: View {
    @Environment(\.lindoTheme) private var theme

    public let name: String
    public let size: CGFloat
    public let color: Color?
    public let accessibilityLabelText: String?

    public init(
        _ name: String,
        size: CGFloat = 18,
        color: Color? = nil,
        accessibilityLabel: String? = nil
    ) {
        self.name = name
        self.size = size
        self.color = color
        self.accessibilityLabelText = accessibilityLabel
    }

    public var body: some View {
        let tint = color ?? theme.palette.surface.inkPrimary
        Canvas { ctx, canvasSize in
            guard let spec = LindoIconRegistry.resolve(name: name),
                  spec.viewBoxW > 0, spec.viewBoxH > 0 else { return }
            let sx = canvasSize.width / spec.viewBoxW
            let sy = canvasSize.height / spec.viewBoxH

            for p in spec.paths {
                let raw = LindoSVGPathParser.cgPath(from: p.d)
                var transform = CGAffineTransform(scaleX: sx, y: sy)
                if p.tx != 0 || p.ty != 0 {
                    transform = transform.translatedBy(x: p.tx, y: p.ty)
                }
                guard let transformed = raw.copy(using: &transform) else { continue }
                let swiftPath = Path(transformed)

                if p.hasFill {
                    ctx.fill(
                        swiftPath,
                        with: .color(tint.opacity(p.fillOpacity)),
                        style: FillStyle(eoFill: p.evenOdd)
                    )
                }
                if p.hasStroke {
                    let lw = max(0.75, p.strokeWidth * min(sx, sy))
                    ctx.stroke(
                        swiftPath,
                        with: .color(tint),
                        style: StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round)
                    )
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(accessibilityLabelText == nil)
        .accessibilityLabel(accessibilityLabelText ?? "")
    }
}

public enum LindoBrandVariant: String, Sendable, CaseIterable {
    case auto
    case amberDawn = "amber_dawn"
    case ivoryGlass = "ivory_glass"
    case obsidianGold = "obsidian_gold"
    case midnightCobalt = "midnight_cobalt"
}

/// LD-BRAND: Brand v4 "Lin · 双叶 Pro" vector emblem + optional "Lindo" wordmark.
public struct LindoBrandMark: View {
    @Environment(\.lindoTheme) private var theme

    public let variant: LindoBrandVariant
    public let size: CGFloat
    public let showWordmark: Bool
    /// Optional UI automation identifier exposed via `.accessibilityIdentifier(...)`.
    public let accessibilityId: String?

    public init(
        variant: LindoBrandVariant = .auto,
        size: CGFloat = 28,
        showWordmark: Bool = false,
        accessibilityId: String? = nil
    ) {
        self.variant = variant
        self.size = size
        self.showWordmark = showWordmark
        self.accessibilityId = accessibilityId
    }

    private func resolvedColors() -> (bgTop: Color, bgBottom: Color, border: Color, glyph: Color, glow: Color, dot: Color) {
        let resolved: LindoBrandVariant = variant == .auto
            ? (theme.palette.isDark ? .amberDawn : .ivoryGlass)
            : variant
        let lightSurface = LindoTokens.resolvePalette(isDark: false, preset: .lindoDefault).surface
        let darkSurface = LindoTokens.resolvePalette(isDark: true, preset: .lindoDefault).surface
        let charcoalSurface = LindoTokens.resolvePalette(isDark: true, preset: .softCharcoal).surface
        let gold = LindoBrandTheme.officialGold
        let cobalt = LindoBrandTheme.geekBlue
        switch resolved {
        case .ivoryGlass:
            return (
                lightSurface.elevatedSurface,
                lightSurface.canvas,
                lightSurface.hairline,
                lightSurface.inkPrimary,
                gold.swatch.opacity(0.25),
                gold.accent(isDark: false)
            )
        case .obsidianGold:
            let goldAccent = gold.accent(isDark: true)
            return (
                charcoalSurface.elevatedSurface,
                charcoalSurface.navBarSurface,
                goldAccent.opacity(0.20),
                charcoalSurface.inkPrimary,
                goldAccent.opacity(0.30),
                goldAccent
            )
        case .midnightCobalt:
            let cobaltAccent = cobalt.accent(isDark: true)
            return (
                cobalt.chipBg(isDark: true),
                darkSurface.navBarSurface,
                cobaltAccent.opacity(0.20),
                darkSurface.inkPrimary,
                cobaltAccent.opacity(0.30),
                cobaltAccent
            )
        case .amberDawn, .auto:
            return (
                gold.chipBg(isDark: true),
                darkSurface.navBarSurface,
                gold.swatch.opacity(0.22),
                darkSurface.inkPrimary,
                gold.swatch.opacity(0.36),
                gold.swatch
            )
        }
    }

    public var body: some View {
        let c = resolvedColors()
        HStack(spacing: 8) {
            Canvas { ctx, sz in
                let s = sz.width / 100.0
                let rect = CGRect(origin: .zero, size: sz)
                let rounded = Path(roundedRect: rect, cornerRadius: 24 * s, style: .continuous)

                ctx.fill(
                    rounded,
                    with: .linearGradient(
                        Gradient(colors: [c.bgTop, c.bgBottom]),
                        startPoint: .zero,
                        endPoint: CGPoint(x: sz.width, y: sz.height)
                    )
                )
                ctx.fill(
                    rounded,
                    with: .radialGradient(
                        Gradient(colors: [c.glow, .clear]),
                        center: CGPoint(x: 47 * s, y: 28 * s),
                        startRadius: 2 * s,
                        endRadius: 36 * s
                    )
                )
                ctx.stroke(rounded, with: .color(c.border), lineWidth: max(0.75, 2 * s))

                let stroke = StrokeStyle(lineWidth: 7.2 * s, lineCap: .round, lineJoin: .round)

                var letterL = Path()
                letterL.move(to: CGPoint(x: 22 * s, y: 28 * s))
                letterL.addLine(to: CGPoint(x: 22 * s, y: 72 * s))
                letterL.addLine(to: CGPoint(x: 39 * s, y: 72 * s))
                ctx.stroke(letterL, with: .color(c.glyph), style: stroke)

                var stemI = Path()
                stemI.move(to: CGPoint(x: 47 * s, y: 44 * s))
                stemI.addLine(to: CGPoint(x: 47 * s, y: 72 * s))
                ctx.stroke(stemI, with: .color(c.glyph), style: stroke)

                var archN = Path()
                archN.move(to: CGPoint(x: 58 * s, y: 72 * s))
                archN.addLine(to: CGPoint(x: 58 * s, y: 50 * s))
                archN.addQuadCurve(to: CGPoint(x: 68 * s, y: 42 * s), control: CGPoint(x: 58 * s, y: 42 * s))
                archN.addQuadCurve(to: CGPoint(x: 78 * s, y: 52 * s), control: CGPoint(x: 78 * s, y: 42 * s))
                archN.addLine(to: CGPoint(x: 78 * s, y: 72 * s))
                ctx.stroke(archN, with: .color(c.glyph), style: stroke)

                let dotRect = CGRect(x: (47 - 5.2) * s, y: (29 - 5.2) * s, width: 10.4 * s, height: 10.4 * s)
                ctx.fill(Path(ellipseIn: dotRect), with: .color(c.dot))
            }
            .frame(width: size, height: size)

            if showWordmark {
                HStack(spacing: 0) {
                    Text("Lin")
                        .font(theme.chromeFont(max(15, size * 0.62), weight: .bold))
                        .foregroundStyle(theme.palette.surface.inkPrimary)
                    Text("do")
                        .font(theme.chromeFont(max(15, size * 0.62), weight: .bold))
                        .foregroundStyle(theme.palette.logoDo)
                }
                .lineLimit(1)
            }
        }
        .lindoAccessibilityId(accessibilityId)
    }
}

extension View {
    /// Conditionally attaches `.accessibilityIdentifier` ONLY when a non-empty identifier is provided,
    /// avoiding polluting the iOS/macOS accessibility tree with empty `""` identifiers.
    @ViewBuilder
    func lindoAccessibilityId(_ id: String?) -> some View {
        if let id, !id.isEmpty {
            accessibilityIdentifier(id)
        } else {
            self
        }
    }
}

/// LD-DIVIDER: 0.5pt hairline separator replacing heavy borders and nested cards.
public struct LindoDivider: View {
    @Environment(\.lindoTheme) private var theme

    public let vertical: Bool
    public let soft: Bool
    public let insetStart: CGFloat
    public let insetEnd: CGFloat

    public init(
        vertical: Bool = false,
        soft: Bool = false,
        insetStart: CGFloat = 0,
        insetEnd: CGFloat = 0
    ) {
        self.vertical = vertical
        self.soft = soft
        self.insetStart = insetStart
        self.insetEnd = insetEnd
    }

    public var body: some View {
        let color = soft ? theme.palette.surface.hairlineSoft : theme.palette.surface.hairline
        if vertical {
            Rectangle()
                .fill(color)
                .frame(width: LindoTokens.hairlineWidth)
                .padding(.top, insetStart)
                .padding(.bottom, insetEnd)
        } else {
            Rectangle()
                .fill(color)
                .frame(height: LindoTokens.hairlineWidth)
                .frame(maxWidth: .infinity)
                .padding(.leading, insetStart)
                .padding(.trailing, insetEnd)
        }
    }
}
