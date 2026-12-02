import AppKit

/// The app icon's three stacked Docks, as a menu bar template image.
enum StatusIcon {
    static let image: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 16), flipped: true) { _ in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: NSRect(x: 5.5, y: 0.5, width: 7, height: 2.5), xRadius: 1.1, yRadius: 1.1).fill()
            NSBezierPath(roundedRect: NSRect(x: 3, y: 4.5, width: 12, height: 2.5), xRadius: 1.1, yRadius: 1.1).fill()
            let front = NSBezierPath(roundedRect: NSRect(x: 0.5, y: 8.5, width: 17, height: 7), xRadius: 2.4, yRadius: 2.4)
            for index in 0..<3 {
                front.appendRoundedRect(
                    NSRect(x: 2.5 + CGFloat(index) * 4.75, y: 10.25, width: 3.5, height: 3.5), xRadius: 1, yRadius: 1)
            }
            front.windingRule = .evenOdd
            front.fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "DockSwitch"
        return image
    }()
}
