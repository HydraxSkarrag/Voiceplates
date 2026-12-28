import AppKit

/// A nameplate as on the overlay: a picture and a voice, or filled with an exclamation mark if the user is needed.
enum MenuBarIcon {
    static func image(problem: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 22, height: 18), flipped: false) { _ in
            let details = NSBezierPath(ovalIn: NSRect(x: 4.3, y: 6.3, width: 5.4, height: 5.4))
            if problem {
                details.append(bar(x: 14.6, y: 8.1, height: 4.7))
                details.append(bar(x: 14.6, y: 5.2, height: 1.8))
                let plate = NSBezierPath(roundedRect: NSRect(x: 0.25, y: 2.25, width: 21.5, height: 13.5), xRadius: 6.75, yRadius: 6.75)
                plate.append(details)
                plate.windingRule = .evenOdd // cuts the details out
                plate.fill()
            } else {
                for (x, height) in [(12, 3), (14.6, 6), (17.2, 3.4)] { details.append(bar(x: x, y: 9 - height / 2, height: height)) }
                details.fill()
                let plate = NSBezierPath(roundedRect: NSRect(x: 1, y: 3, width: 20, height: 12), xRadius: 6, yRadius: 6)
                plate.lineWidth = 1.5
                plate.stroke()
            }
            return true
        }
        image.isTemplate = true // black or white, to suit the menu bar
        image.accessibilityDescription = "Voiceplates"
        return image
    }

    private static func bar(x: CGFloat, y: CGFloat, height: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: NSRect(x: x - 0.8, y: y, width: 1.6, height: height), xRadius: 0.8, yRadius: 0.8)
    }
}
