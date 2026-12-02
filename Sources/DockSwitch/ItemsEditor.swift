import AppKit
import DockCore
import SwiftUI
import UniformTypeIdentifiers

/// The Dock's tiles in order, with its divider between apps and folders.
struct ItemsEditor: View {
    @Binding var contents: DockContents
    @State private var dragged: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Items").font(.title3.bold())
                Spacer()
                Menu("Add Spacer", systemImage: "arrow.left.and.right") {
                    Button("Spacer") { contents.apps.append(.spacer(.spacer)) }
                    Button("Small Spacer") { contents.apps.append(.spacer(.smallSpacer)) }
                    Button("Flexible Spacer") { contents.apps.append(.spacer(.flexSpacer)) }
                }
                .fixedSize()
                Button("Add Folder or File…", systemImage: "folder.badge.plus", action: chooseFiles)
                AddAppMenu(apps: $contents.apps, chooseOther: chooseApps)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 64, maximum: 80), spacing: 6)], spacing: 6) {
                ForEach(contents.apps) { cell($0, in: $contents.apps) }
                DividerCell()
                ForEach(contents.others) { cell($0, in: $contents.others) }
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 88, alignment: .top)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 18))
            .overlay {
                if contents.apps.isEmpty && contents.others.isEmpty {
                    Text("Drag apps, folders or files here").foregroundStyle(.secondary)
                }
            }
            .dropDestination(for: URL.self) { urls, _ in add(urls) }
        }
        .animation(.snappy, value: contents.apps)
        .animation(.snappy, value: contents.others)
    }

    private func cell(_ tile: DockTile, in tiles: Binding<[DockTile]>) -> some View {
        TileCell(tile: tile, remove: { remove(tile, from: tiles) })
            .contextMenu { menu(for: tile, in: tiles) }
            .onDrag {
                dragged = tile.id
                return NSItemProvider(object: tile.id.uuidString as NSString)
            }
            .onDrop(of: [.text], delegate: ReorderDrop(target: tile.id, tiles: tiles, dragged: $dragged))
    }

    /// Like the Dock, apps go before the divider and everything else after it.
    @discardableResult
    private func add(_ urls: [URL]) -> Bool {
        let files = urls.filter(\.isFileURL)
        contents.apps += files.filter { $0.pathExtension == "app" }.map { .file($0) }
        contents.others += files.filter { $0.pathExtension != "app" }.map { .file($0) }
        return !files.isEmpty
    }

    private func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.prompt = "Add"
        if panel.runModal() == .OK { add(panel.urls) }
    }

    private func chooseApps() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(filePath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.prompt = "Add"
        if panel.runModal() == .OK { add(panel.urls) }
    }

    private func remove(_ tile: DockTile, from tiles: Binding<[DockTile]>) {
        tiles.wrappedValue.removeAll { $0.id == tile.id }
    }

    @ViewBuilder private func menu(for tile: DockTile, in tiles: Binding<[DockTile]>) -> some View {
        Menu("Insert Spacer After") {
            Button("Spacer") { insert(.spacer(.spacer), after: tile, in: tiles) }
            Button("Small Spacer") { insert(.spacer(.smallSpacer), after: tile, in: tiles) }
            Button("Flexible Spacer") { insert(.spacer(.flexSpacer), after: tile, in: tiles) }
        }
        if tile.kind == .folder {
            optionPicker("Sort By", tile, tiles, "arrangement", ["Name", "Date Added", "Date Modified", "Date Created", "Kind"], first: 1)
            optionPicker("Display As", tile, tiles, "displayas", ["Stack", "Folder"], first: 0)
            optionPicker("View Content As", tile, tiles, "showas", ["Automatic", "Fan", "Grid", "List"], first: 0)
        }
        if let url = tile.url, url.isFileURL {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }
        Divider()
        Button("Remove", role: .destructive) { remove(tile, from: tiles) }
    }

    private func optionPicker(_ title: String, _ tile: DockTile, _ tiles: Binding<[DockTile]>, _ key: String,
                              _ names: [String], first: Int) -> some View {
        Picker(title, selection: Binding(
            get: { tile.option(key) },
            set: { value in
                if let index = tiles.wrappedValue.firstIndex(where: { $0.id == tile.id }) {
                    tiles.wrappedValue[index] = tile.setting(key, to: value)
                }
            })) {
            ForEach(Array(names.enumerated()), id: \.offset) { Text($0.element).tag($0.offset + first) }
        }
        .pickerStyle(.menu)
    }

    private func insert(_ spacer: DockTile, after tile: DockTile, in tiles: Binding<[DockTile]>) {
        guard let index = tiles.wrappedValue.firstIndex(where: { $0.id == tile.id }) else { return }
        tiles.wrappedValue.insert(spacer, at: index + 1)
    }
}

private struct DividerCell: View {
    var body: some View {
        VStack(spacing: 4) {
            Capsule().fill(.tertiary).frame(width: 2, height: 36).frame(height: 44)
            Text("Divider").font(.caption2).foregroundStyle(.secondary)
        }
        .padding(6)
        .frame(maxWidth: .infinity)
        .help("The Dock’s divider: apps before it, folders and files after it")
    }
}

private struct TileCell: View {
    let tile: DockTile
    let remove: () -> Void
    @State private var hovering = false

    private var name: String {
        switch tile.kind {
        case .spacer: "Spacer"
        case .smallSpacer: "Small"
        case .flexSpacer: "Flexible"
        default: tile.label
        }
    }

    var body: some View {
        VStack(spacing: 4) {
            Group {
                if tile.kind.isSpacer {
                    RoundedRectangle(cornerRadius: 9)
                        .strokeBorder(.tertiary, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                        .frame(width: tile.kind == .smallSpacer ? 18 : 34, height: 34)
                } else {
                    Image(nsImage: IconCache.icon(for: tile)).resizable().scaledToFit()
                }
            }
            .frame(width: 44, height: 44)
            Text(name).font(.caption2).lineLimit(1).truncationMode(.tail)
                .foregroundStyle(tile.kind.isSpacer ? .secondary : .primary)
        }
        .padding(6)
        .frame(maxWidth: .infinity)
        .background(hovering ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 12))
        .contentShape(.rect)
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button(action: remove) {
                    Image(systemName: "xmark.circle.fill").symbolRenderingMode(.hierarchical).font(.title3)
                }
                .buttonStyle(.plain)
                .help("Remove")
            }
        }
        .onHover { hovering = $0 }
        .help(tile.url?.path(percentEncoded: false) ?? name)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityAction(named: "Remove", remove)
    }
}

private struct ReorderDrop: DropDelegate {
    let target: UUID
    @Binding var tiles: [DockTile]
    @Binding var dragged: UUID?

    func dropEntered(info: DropInfo) {
        guard let dragged, dragged != target,
              let from = tiles.firstIndex(where: { $0.id == dragged }),
              let to = tiles.firstIndex(where: { $0.id == target }) else { return }
        tiles.move(fromOffsets: [from], toOffset: to > from ? to + 1 : to)
    }

    func validateDrop(info: DropInfo) -> Bool { dragged != nil }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        dragged = nil
        return true
    }
}
