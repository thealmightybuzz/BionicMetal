import AppKit

/// Renders the cowcat.ai app icon: an amber cat on a dark rounded tile.
enum IconExport {
    static func export(to path: String, size: CGFloat = 1024) -> Bool {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let s = rect.width
            let k = s / 1024.0
            func P(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
                NSPoint(x: x * k, y: y * k)
            }
            let amber = NSColor(calibratedRed: 1.0, green: 0.690, blue: 0.0, alpha: 1)
            let ink = NSColor(calibratedRed: 0.039, green: 0.039, blue: 0.035, alpha: 1)

            NSGraphicsContext.saveGraphicsState()
            let tile = NSBezierPath(roundedRect: rect, xRadius: 230 * k, yRadius: 230 * k)
            tile.addClip()
            NSGradient(starting: NSColor(calibratedRed: 0.102, green: 0.094,
                                         blue: 0.078, alpha: 1),
                       ending: ink)?
                .draw(in: rect, angle: -90)

            if let ctx = NSGraphicsContext.current?.cgContext {
                let colors = [amber.withAlphaComponent(0.28).cgColor,
                              amber.withAlphaComponent(0.08).cgColor,
                              amber.withAlphaComponent(0).cgColor] as CFArray
                if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                             colors: colors, locations: [0, 0.45, 1]) {
                    ctx.drawRadialGradient(gradient, startCenter: P(512, 520), startRadius: 0,
                                           endCenter: P(512, 520), endRadius: 410 * k,
                                           options: [])
                }
            }

            // Cat ears sit behind the head, giving a clear silhouette at small sizes.
            amber.setFill()
            let leftEar = NSBezierPath()
            leftEar.move(to: P(250, 650))
            leftEar.line(to: P(305, 845))
            leftEar.line(to: P(470, 690))
            leftEar.close()
            leftEar.fill()
            let rightEar = NSBezierPath()
            rightEar.move(to: P(554, 690))
            rightEar.line(to: P(719, 845))
            rightEar.line(to: P(774, 650))
            rightEar.close()
            rightEar.fill()

            let head = NSBezierPath(roundedRect: NSRect(x: 220 * k, y: 245 * k,
                                                        width: 584 * k, height: 500 * k),
                                    xRadius: 150 * k, yRadius: 150 * k)
            head.fill()

            // Eyes, nose, and whiskers use the tile ink for strong contrast.
            ink.setFill()
            for x in [385, 639] as [CGFloat] {
                NSBezierPath(ovalIn: NSRect(x: (x - 35) * k, y: 500 * k,
                                            width: 70 * k, height: 92 * k)).fill()
            }
            let nose = NSBezierPath()
            nose.move(to: P(462, 440))
            nose.line(to: P(562, 440))
            nose.line(to: P(512, 380))
            nose.close()
            nose.fill()

            ink.withAlphaComponent(0.72).setStroke()
            for (y, delta) in [(360.0, 45.0), (405.0, 0.0), (450.0, -45.0)] as [(CGFloat, CGFloat)] {
                let left = NSBezierPath()
                left.lineWidth = 18 * k
                left.lineCapStyle = .round
                left.move(to: P(420, y))
                left.line(to: P(165, y + delta))
                left.stroke()
                let right = NSBezierPath()
                right.lineWidth = 18 * k
                right.lineCapStyle = .round
                right.move(to: P(604, y))
                right.line(to: P(859, y + delta))
                right.stroke()
            }

            NSGraphicsContext.restoreGraphicsState()
            NSColor.white.withAlphaComponent(0.05).setStroke()
            let edge = NSBezierPath(roundedRect: NSRect(x: 2 * k, y: 2 * k,
                                                        width: s - 4 * k, height: s - 4 * k),
                                    xRadius: 228 * k, yRadius: 228 * k)
            edge.lineWidth = 2 * k
            edge.stroke()
            return true
        }
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            return false
        }
        do {
            try png.write(to: URL(fileURLWithPath: path))
            return true
        } catch {
            return false
        }
    }
}
