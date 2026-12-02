import AppKit
import DockCore
import SwiftUI

/// A true-to-scale miniature of the screen edge with a working Liquid Glass Dock on it.
struct DockStage: View {
    let contents: DockContents
    let wallpaper: Wallpaper
    @State private var cursor: CGPoint?

    private static let height: CGFloat = 300

    var body: some View {
        GeometryReader { proxy in
            let model = DockModel(contents: contents, stage: proxy.size, screen: screenSize, cursor: cursor)
            ZStack {
                WallpaperView(wallpaper: wallpaper).frame(width: proxy.size.width, height: proxy.size.height).clipped()
                DockView(model: model, settings: contents.settings, revealed: cursor != nil)
                if contents.settings.autohide {
                    Text("Hides automatically. Hover to reveal it.")
                        .font(.callout)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .glassEffect(.regular, in: .capsule)
                        .opacity(cursor == nil ? 1 : 0)
                }
            }
            .contentShape(.rect)
            .onContinuousHover { phase in
                switch phase {
                case .active(let point): withAnimation(.smooth(duration: 0.14)) { cursor = point }
                case .ended: withAnimation(.smooth(duration: 0.3)) { cursor = nil }
                }
            }
        }
        .frame(height: Self.height)
        .clipShape(.rect(cornerRadius: 22))
        .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(.separator) }
        .animation(.smooth(duration: 0.35), value: contents)
        .accessibilityElement()
        .accessibilityLabel("Dock preview")
        .overlay(alignment: .topTrailing) {
            Button { Task { await wallpaper.refresh() } } label: {
                Image(systemName: "arrow.clockwise").frame(width: 30, height: 30).contentShape(.circle)
                    .symbolEffect(.rotate, isActive: wallpaper.isLoading)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .padding(12)
            .disabled(wallpaper.isLoading)
            .help("Refresh the background picture")
            .accessibilityLabel("Refresh the background picture")
        }
    }

    private var screenSize: CGSize { NSScreen.main?.frame.size ?? CGSize(width: 1512, height: 982) }
}

/// A saved copy of the desktop picture. The original is often in a protected folder such as Desktop,
/// so it's read once, and after that only when asked to.
@Observable final class Wallpaper {
    private(set) var image: NSImage?
    private(set) var isLoading = false
    private let file: URL
    private static let attemptedKey = "wallpaperAttempted"

    init(folder: URL) {
        file = folder.appending(path: "wallpaper.jpg")
        image = NSImage(contentsOf: file)
    }

    func loadOnce() async {
        guard image == nil, !UserDefaults.standard.bool(forKey: Self.attemptedKey) else { return }
        await refresh()
    }

    func refresh() async {
        guard !isLoading, let screen = NSScreen.main,
              let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return }
        isLoading = true
        defer { isLoading = false }
        UserDefaults.standard.set(true, forKey: Self.attemptedKey)
        guard await Self.copy(url, to: file) else { return }
        image = NSImage(contentsOf: file)
    }

    @concurrent private static func copy(_ source: URL, to destination: URL) async -> Bool {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 2400,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let input = CGImageSourceCreateWithURL(source as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(input, 0, options as CFDictionary),
              let data = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.85])
        else { return false }
        do {
            try FileManager.default.createDirectory(
                at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: destination, options: .atomic)
            return true
        } catch {
            return false
        }
    }
}

private struct WallpaperView: View {
    let wallpaper: Wallpaper

    var body: some View {
        ZStack {
            LinearGradient(colors: [.indigo, .blue, .teal], startPoint: .topLeading, endPoint: .bottomTrailing)
            if let image = wallpaper.image { Image(nsImage: image).resizable().scaledToFill() }
        }
        .task { await wallpaper.loadOnce() }
    }
}

/// Where every tile goes, including magnification around the cursor.
struct DockModel {
    enum Content {
        case tile(DockTile), finder, trash, divider
    }

    struct Item: Identifiable {
        let id: String
        let content: Content
        let label: String
        /// Distance along the Dock of this item's center, and its length there.
        var center: CGFloat = 0
        var length: CGFloat = 0
        /// Icon size after magnification.
        var size: CGFloat = 0
        var isHovered = false
    }

    let stage: CGSize
    let orientation: DockSettings.Orientation
    let tile: CGFloat
    let margin: CGFloat
    let padding: CGFloat
    private(set) var items: [Item]
    private(set) var start: CGFloat = 0
    private(set) var length: CGFloat = 0

    var isVertical: Bool { orientation != .bottom }
    var thickness: CGFloat { tile + padding * 2 }

    init(contents: DockContents, stage: CGSize, screen: CGSize, cursor: CGPoint?) {
        self.stage = stage
        orientation = contents.settings.orientation
        let vertical = contents.settings.orientation != .bottom
        let scale = vertical ? stage.height / screen.height : stage.width / screen.width
        let available = (vertical ? stage.height : stage.width) * 0.97

        var items = [Item(id: "finder", content: .finder, label: "Finder")]
        items += contents.apps.map { Item(id: $0.id.uuidString, content: .tile($0), label: $0.label) }
        if let spacer = contents.settings.trailingSpace.spacer {
            items.append(Item(id: "trailing", content: .tile(.spacer(spacer)), label: ""))
        }
        items.append(Item(id: "divider", content: .divider, label: ""))
        items += contents.others.map { Item(id: $0.id.uuidString, content: .tile($0), label: $0.label) }
        items.append(Item(id: "trash", content: .trash, label: "Trash"))

        // Like the real Dock, shrink when everything doesn't fit.
        let units = items.reduce(0) { $0 + Self.units($1.content) } + 0.3
        let tile = min(contents.settings.tileSize * scale, available / units)
        self.tile = tile
        margin = max(3, 5 * scale)
        padding = tile * 0.13

        let base = items.map { Self.units($0.content) * tile }
        let baseLength = base.reduce(0, +)
        let edge = ((vertical ? stage.height : stage.width) - baseLength) / 2
        let large = contents.settings.magnification ? max(contents.settings.largeSize * scale, tile) : tile
        let padding = padding, margin = margin

        // The cursor's place along the Dock, if it's close enough to magnify.
        var focus: CGFloat?
        if let cursor {
            let along = vertical ? cursor.y : cursor.x
            let across: CGFloat = switch contents.settings.orientation {
            case .bottom: stage.height - cursor.y
            case .left: cursor.x
            case .right: stage.width - cursor.x
            }
            if across < margin + padding * 2 + max(tile, large * 0.8), along > edge - padding, along < edge + baseLength + padding {
                focus = min(max(along, edge), edge + baseLength)
            }
        }

        var position = edge
        var focusOffset: CGFloat = 0
        var total: CGFloat = 0
        let radius = max(tile * 3.2, large * 1.6)
        for index in items.indices {
            let unit = base[index]
            var factor: CGFloat = 1
            var isDivider = false
            if case .divider = items[index].content { isDivider = true }
            if let focus, !isDivider {
                let distance = min(abs(focus - (position + unit / 2)) / radius, 1)
                factor = 1 + (large / tile - 1) * pow(cos(distance * .pi / 2), 2)
            }
            if let focus, focus >= position, focus < position + unit {
                focusOffset = total + (focus - position) * factor
                items[index].isHovered = true
            } else if let focus, focus >= position + unit, index == items.count - 1 {
                focusOffset = total + unit * factor
            }
            items[index].length = unit * factor
            items[index].size = tile * factor
            items[index].center = total + unit * factor / 2
            total += unit * factor
            position += unit
        }
        // Keep the point under the cursor still while its neighbors grow.
        start = focus.map { $0 - focusOffset } ?? edge
        length = total
        self.items = items
    }

    private static func units(_ content: Content) -> CGFloat {
        switch content {
        case .divider: 0.3
        case .tile(let tile) where tile.kind == .smallSpacer: 0.55
        default: 1.1
        }
    }

    /// A point `along` the Dock and `across` from the screen edge, in stage coordinates.
    func point(along: CGFloat, across: CGFloat) -> CGPoint {
        switch orientation {
        case .bottom: CGPoint(x: start + along, y: stage.height - margin - across)
        case .left: CGPoint(x: margin + across, y: start + along)
        case .right: CGPoint(x: stage.width - margin - across, y: start + along)
        }
    }
}

struct DockView: View {
    let model: DockModel
    let settings: DockSettings
    let revealed: Bool

    var body: some View {
        ZStack {
            background
            ForEach(model.items) { item in
                content(item)
            }
            if let hovered = model.items.first(where: { $0.isHovered }), !hovered.label.isEmpty {
                label(hovered)
            }
        }
        .offset(hiddenOffset)
    }

    private var hiddenOffset: CGSize {
        guard settings.autohide, !revealed else { return .zero }
        let distance = model.thickness + model.margin * 2 + 4
        return switch model.orientation {
        case .bottom: CGSize(width: 0, height: distance)
        case .left: CGSize(width: -distance, height: 0)
        case .right: CGSize(width: distance, height: 0)
        }
    }

    private var background: some View {
        let long = model.length + model.padding * 2
        return Color.clear
            .frame(width: model.isVertical ? model.thickness : long, height: model.isVertical ? long : model.thickness)
            .glassEffect(.regular, in: .rect(cornerRadius: model.thickness * 0.34))
            .position(model.point(along: model.length / 2, across: model.thickness / 2))
    }

    @ViewBuilder private func content(_ item: DockModel.Item) -> some View {
        switch item.content {
        case .finder: icon(IconCache.finder, item, running: true)
        case .trash: icon(IconCache.trash, item, running: false)
        case .divider:
            Capsule().fill(.primary.opacity(0.35))
                .frame(width: model.isVertical ? model.tile * 0.8 : 1, height: model.isVertical ? 1 : model.tile * 0.8)
                .position(model.point(along: item.center, across: model.thickness / 2))
        case .tile(let tile):
            if !tile.kind.isSpacer {
                icon(IconCache.icon(for: tile), item, running: tile.kind == .app && Self.isRunning(tile))
            }
        }
    }

    private func icon(_ image: NSImage, _ item: DockModel.Item, running: Bool) -> some View {
        ZStack {
            Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
                .frame(width: item.size, height: item.size)
                .position(model.point(along: item.center, across: model.padding + item.size / 2))
            if running && settings.showIndicators {
                Circle().fill(.primary.opacity(0.75))
                    .frame(width: max(2, model.tile * 0.08))
                    .position(model.point(along: item.center, across: model.padding * 0.5))
            }
        }
    }

    private func label(_ item: DockModel.Item) -> some View {
        Text(item.label)
            .font(.callout)
            .fixedSize()
            .padding(.horizontal, 10).padding(.vertical, 4)
            .glassEffect(.regular, in: .capsule)
            .position(model.point(
                along: item.center, across: model.padding + item.size + (model.isVertical ? 60 : 20)))
            .allowsHitTesting(false)
    }

    private static func isRunning(_ tile: DockTile) -> Bool {
        guard let path = tile.url?.standardizedFileURL.path(percentEncoded: false) else { return false }
        return RunningApps.paths.contains(path)
    }
}

/// Bundle paths of running apps, refreshed at most every few seconds.
enum RunningApps {
    private static var cached: Set<String> = []
    private static var updated = Date.distantPast

    static var paths: Set<String> {
        if updated.timeIntervalSinceNow < -3 {
            cached = Set(NSWorkspace.shared.runningApplications.compactMap {
                $0.bundleURL?.standardizedFileURL.path(percentEncoded: false)
            })
            updated = .now
        }
        return cached
    }
}
