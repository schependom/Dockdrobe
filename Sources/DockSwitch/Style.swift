import AppKit
import DockCore
import SwiftUI

enum Palette {
    static let tints = DockProfile.tints
    static let symbols = [
        "dock.rectangle", "briefcase.fill", "paintbrush.fill", "film.fill", "terminal.fill", "house.fill",
        "gamecontroller.fill", "graduationcap.fill", "music.note", "camera.fill", "book.fill", "moon.fill",
        "sparkles", "bolt.fill", "person.2.fill", "display",
    ]

    static func color(_ name: String) -> Color {
        switch name {
        case "purple": .purple
        case "pink": .pink
        case "red": .red
        case "orange": .orange
        case "yellow": .yellow
        case "green": .green
        case "teal": .teal
        case "gray": .gray
        default: .blue
        }
    }
}

extension DockProfile {
    var color: Color { Palette.color(tint) }

    var summary: String {
        let items = (contents.apps + contents.others).count { !$0.kind.isSpacer }
        return "\(items) items · \(Int(contents.settings.tileSize)) pt"
    }
}

struct ProfileBadge: View {
    let profile: DockProfile
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: profile.symbol)
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(profile.color.gradient, in: .rect(cornerRadius: size * 0.3))
            .accessibilityHidden(true)
    }
}

/// Icons rendered once at a fixed size, so magnifying a full Dock stays smooth.
enum IconCache {
    private static var icons: [String: NSImage] = [:]
    private static var menuIcons: [String: NSImage] = [:]

    static func icon(for tile: DockTile) -> NSImage {
        if tile.kind == .link { return symbol("globe") }
        guard let url = tile.url, url.isFileURL else { return symbol("questionmark.app.dashed") }
        return icon(path: url.path(percentEncoded: false))
    }

    /// Menus use the image's own size.
    static func menuIcon(for url: URL) -> NSImage {
        let path = url.path(percentEncoded: false)
        if let cached = menuIcons[path] { return cached }
        let icon = NSWorkspace.shared.icon(forFile: path).copy() as? NSImage ?? symbol("app")
        icon.size = NSSize(width: 18, height: 18)
        menuIcons[path] = icon
        return icon
    }

    static let finder = icon(path: "/System/Library/CoreServices/Finder.app")
    static let trash = NSImage(named: NSImage.trashEmptyName) ?? symbol("trash")

    private static func icon(path: String) -> NSImage {
        if let cached = icons[path] { return cached }
        guard FileManager.default.fileExists(atPath: path) else { return symbol("questionmark.app.dashed") }
        let source = NSWorkspace.shared.icon(forFile: path)
        let size = NSSize(width: 128, height: 128)
        let rendered = NSImage(size: size)
        if let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 256, pixelsHigh: 256, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) {
            bitmap.size = size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            source.draw(in: NSRect(origin: .zero, size: size))
            NSGraphicsContext.restoreGraphicsState()
            rendered.addRepresentation(bitmap)
        }
        icons[path] = rendered
        return rendered
    }

    private static func symbol(_ name: String) -> NSImage {
        NSImage(systemSymbolName: name, accessibilityDescription: nil) ?? NSImage()
    }
}
