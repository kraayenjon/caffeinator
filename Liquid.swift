import Cocoa

struct LiquidSnapshot {
    let active: Bool
    let fraction: CGFloat
    let warm: Bool
    let title: String
    let big: String
    let sub: String
    let remaining: String?
}

enum LiquidRenderer {
    static func colors(warm: Bool) -> (top: NSColor, bottom: NSColor) {
        if warm {
            return (NSColor(srgbRed: 0.93, green: 0.62, blue: 0.30, alpha: 1.0),
                    NSColor(srgbRed: 0.62, green: 0.30, blue: 0.10, alpha: 1.0))
        }
        return (NSColor(srgbRed: 0.72, green: 0.45, blue: 0.26, alpha: 1.0),
                NSColor(srgbRed: 0.30, green: 0.16, blue: 0.08, alpha: 1.0))
    }

    static func waveY(x: CGFloat, originX: CGFloat, phase: CGFloat,
                      amplitude1: CGFloat, amplitude2: CGFloat, wavelength: CGFloat) -> CGFloat {
        let offset = x - originX
        let t1 = Double(offset / wavelength * 2 * .pi + phase)
        let t2 = Double(offset / (wavelength * 0.53) * 2 * .pi - phase * 1.35 + 0.9)
        return amplitude1 * CGFloat(sin(t1)) + amplitude2 * CGFloat(sin(t2))
    }

    static func wavePath(in rect: NSRect, baseline: CGFloat, phase: CGFloat,
                         amplitude1: CGFloat, amplitude2: CGFloat, wavelength: CGFloat) -> NSBezierPath {
        let path = NSBezierPath()
        var x = rect.minX
        let y0 = baseline + waveY(x: x, originX: rect.minX, phase: phase,
                                  amplitude1: amplitude1, amplitude2: amplitude2, wavelength: wavelength)
        path.move(to: NSPoint(x: x, y: y0))
        while x < rect.maxX {
            x = min(x + 1, rect.maxX)
            let y = baseline + waveY(x: x, originX: rect.minX, phase: phase,
                                     amplitude1: amplitude1, amplitude2: amplitude2, wavelength: wavelength)
            path.line(to: NSPoint(x: x, y: y))
        }
        return path
    }

    static func drawLiquid(clip: NSBezierPath, rect: NSRect, baseline: CGFloat, phase: CGFloat,
                           amplitude1: CGFloat, amplitude2: CGFloat, wavelength: CGFloat,
                           colors: (top: NSColor, bottom: NSColor), highlightAlpha: CGFloat,
                           lineWidth: CGFloat) {
        NSGraphicsContext.saveGraphicsState()
        clip.addClip()

        let level = min(baseline, rect.maxY - rect.height * 0.035)
        let wave = wavePath(in: rect, baseline: level, phase: phase,
                            amplitude1: amplitude1, amplitude2: amplitude2, wavelength: wavelength)
        let fill = wave.copy() as! NSBezierPath
        fill.line(to: NSPoint(x: rect.maxX, y: rect.minY))
        fill.line(to: NSPoint(x: rect.minX, y: rect.minY))
        fill.close()

        NSGradient(starting: colors.top, ending: colors.bottom)?.draw(in: fill, angle: -90)

        NSColor(srgbRed: 0.98, green: 0.90, blue: 0.78, alpha: highlightAlpha).setStroke()
        wave.lineWidth = lineWidth
        wave.stroke()

        NSGraphicsContext.restoreGraphicsState()
    }

    static func icon(snapshot: LiquidSnapshot, phase: CGFloat) -> NSImage {
        if let mascot = mascotImage(named: snapshot.active ? "caffeinated" : "sleepy") {
            if snapshot.active, let remaining = snapshot.remaining {
                mascot.accessibilityDescription = "Caffeinate: \(remaining) remaining"
            } else if snapshot.active {
                mascot.accessibilityDescription = "Caffeinate running indefinitely"
            } else {
                mascot.accessibilityDescription = "Caffeinate idle"
            }
            return mascot
        }
        return mugIcon(snapshot: snapshot, phase: phase)
    }

    private static var mascotCache: [String: NSImage] = [:]

    private static func mascotImage(named name: String) -> NSImage? {
        if let cached = mascotCache[name] {
            return cached
        }
        guard let url = Bundle.main.url(forResource: name, withExtension: "png"),
              let image = NSImage(contentsOf: url) else {
            return nil
        }
        image.size = NSSize(width: 24, height: 20)
        image.isTemplate = false
        mascotCache[name] = image
        return image
    }

    private static var artCache: [String: NSImage] = [:]

    static func mascotArt(active: Bool) -> NSImage? {
        let name = active ? "caffeinated-large" : "sleepy-large"
        if let cached = artCache[name] {
            return cached
        }
        if let url = Bundle.main.url(forResource: name, withExtension: "png"),
           let image = NSImage(contentsOf: url) {
            artCache[name] = image
            return image
        }
        return mascotImage(named: active ? "caffeinated" : "sleepy")
    }

    private static func mugIcon(snapshot: LiquidSnapshot, phase: CGFloat) -> NSImage {
        let size = NSSize(width: 27, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            let cupRect = NSRect(x: 1.5, y: 1, width: 15, height: 16)
            let cup = NSBezierPath(roundedRect: cupRect, xRadius: 4.5, yRadius: 4.5)

            let handleRect = NSRect(x: 14.5, y: 4.5, width: 9, height: 9)
            let handle = NSBezierPath(ovalIn: handleRect)
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: NSRect(x: cupRect.maxX - 1.2, y: 0,
                                      width: size.width, height: size.height)).addClip()
            NSColor.labelColor.withAlphaComponent(0.35).setStroke()
            handle.lineWidth = 1.8
            handle.stroke()
            NSGraphicsContext.restoreGraphicsState()

            NSColor.labelColor.withAlphaComponent(0.10).setFill()
            cup.fill()

            if snapshot.active && snapshot.fraction > 0.001 {
                let baseline = cupRect.minY + cupRect.height * min(1, snapshot.fraction)
                drawLiquid(clip: cup, rect: cupRect, baseline: baseline, phase: phase,
                           amplitude1: 1.4, amplitude2: 0.7, wavelength: 24,
                           colors: colors(warm: snapshot.warm),
                           highlightAlpha: 0.55, lineWidth: 1)
            }

            NSColor.labelColor.withAlphaComponent(0.30).setStroke()
            cup.lineWidth = 1
            cup.stroke()
            return true
        }
        image.isTemplate = false
        if snapshot.active, let remaining = snapshot.remaining {
            image.accessibilityDescription = "Caffeinate: \(remaining) remaining"
        } else if snapshot.active {
            image.accessibilityDescription = "Caffeinate running indefinitely"
        } else {
            image.accessibilityDescription = "Caffeinate idle"
        }
        return image
    }

    static func format(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval.rounded(.up)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }
}

final class CaffeinateHeaderView: NSView {
    var snapshot = LiquidSnapshot(active: false, fraction: 0, warm: false,
                                  title: "Caffeinate", big: "Off",
                                  sub: "Choose a duration below", remaining: nil) {
        didSet { needsDisplay = true }
    }

    var phase: CGFloat = 0 {
        didSet { needsDisplay = true }
    }

    override var isFlipped: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        let card = bounds.insetBy(dx: 0.5, dy: 0.5)
        let shape = NSBezierPath(roundedRect: card, xRadius: 13, yRadius: 13)

        NSColor(srgbRed: 0.045, green: 0.06, blue: 0.105, alpha: 1.0).setFill()
        shape.fill()

        NSColor.white.withAlphaComponent(0.08).setStroke()
        shape.lineWidth = 1
        shape.stroke()

        drawMascot(in: card)
        drawText(in: card)
    }

    private func drawMascot(in card: NSRect) {
        guard let art = LiquidRenderer.mascotArt(active: snapshot.active) else { return }

        let slot = NSRect(x: card.minX + 12, y: card.minY + 8, width: 70, height: 74)
        let aspect = art.size.height > 0 ? art.size.width / art.size.height : 1

        var height: CGFloat = 56
        var width = height * aspect
        if width > slot.width {
            width = slot.width
            height = width / aspect
        }

        let hop: CGFloat = snapshot.active ? CGFloat(abs(sin(Double(phase) * 2.2))) * 6 : 0
        let rect = NSRect(x: slot.midX - width / 2,
                          y: slot.midY - height / 2 + hop,
                          width: width,
                          height: height)

        art.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1,
                 respectFlipped: false,
                 hints: [.interpolation: NSImageInterpolation.high.rawValue])
    }

    private func drawText(in card: NSRect) {
        let x = card.minX + 90

        let titleAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor.white.withAlphaComponent(0.58)
        ]
        NSAttributedString(string: snapshot.title, attributes: titleAttributes)
            .draw(at: NSPoint(x: x, y: card.minY + 62))

        let bigColor = snapshot.warm
            ? NSColor(srgbRed: 1.0, green: 0.76, blue: 0.42, alpha: 1.0)
            : NSColor.white.withAlphaComponent(0.97)
        let bigAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 26, weight: .semibold),
            .foregroundColor: bigColor
        ]
        NSAttributedString(string: snapshot.big, attributes: bigAttributes)
            .draw(at: NSPoint(x: x, y: card.minY + 27))

        let subAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.white.withAlphaComponent(0.55)
        ]
        NSAttributedString(string: snapshot.sub, attributes: subAttributes)
            .draw(at: NSPoint(x: x, y: card.minY + 10))
    }
}
