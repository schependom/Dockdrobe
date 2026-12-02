import DockCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Bindable var store: DockStore
    let wallpaper: Wallpaper
    @State private var selection: UUID?
    @State private var deleting: DockProfile?
    @State private var importing = false

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section("Docks") {
                    ForEach(store.profiles) { profile in
                        row(profile).tag(profile.id)
                    }
                    .onMove { store.profiles.move(fromOffsets: $0, toOffset: $1) }
                }
            }
            .navigationSplitViewColumnWidth(min: 210, ideal: 230, max: 300)
            .toolbar { ToolbarItem { addMenu } }
        } detail: {
            if let index = store.profiles.firstIndex(where: { $0.id == selection }) {
                DetailView(store: store, wallpaper: wallpaper, profile: $store.profiles[index])
                    .id(store.profiles[index].id)
            } else {
                ContentUnavailableView("No Dock Selected", systemImage: "dock.rectangle")
            }
        }
        .onAppear { if selection == nil { selection = store.activeID ?? store.profiles.first?.id } }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.propertyList, .xmlPropertyList]) { result in
            if case .success(let url) = result, let id = store.importDock(from: url) { selection = id }
        }
        .alert("Something Went Wrong", isPresented: .init(
            get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) {
            Button("OK") {}
        } message: {
            Text(store.errorMessage ?? "")
        }
        .confirmationDialog("Delete “\(deleting?.name ?? "")”?", isPresented: .init(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { profile in
            Button("Delete", role: .destructive) {
                store.delete(profile.id)
                if selection == profile.id { selection = store.activeID ?? store.profiles.first?.id }
            }
        } message: { _ in
            Text("You can’t undo this.")
        }
    }

    private func row(_ profile: DockProfile) -> some View {
        HStack(spacing: 10) {
            ProfileBadge(profile: profile)
            VStack(alignment: .leading, spacing: 1) {
                Text(profile.name).fontWeight(.medium).lineLimit(1)
                Text(profile.summary).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if profile.id == store.activeID {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(profile.color)
                    .help("In use").accessibilityLabel("In use")
            }
        }
        .padding(.vertical, 4)
        .contextMenu {
            Button("Switch to This Dock") { Task { await store.activate(profile.id) } }
                .disabled(profile.id == store.activeID || store.isApplying)
            Button("Duplicate") { selection = store.duplicate(profile.id) ?? selection }
            Divider()
            Button("Delete…", role: .destructive) { deleting = profile }
                .disabled(profile.id == store.activeID)
        }
    }

    private var addMenu: some View {
        Menu("New Dock", systemImage: "plus") {
            Button("From Current Dock") { selection = store.captureCurrent() ?? selection }
            Button("Empty") { selection = store.addEmpty() }
            if let selected = selection, let profile = store.profiles.first(where: { $0.id == selected }) {
                Button("Duplicate “\(profile.name)”") { selection = store.duplicate(selected) ?? selection }
            }
            Divider()
            Button("From Backup…") { importing = true }
            Button("Show Backups in Finder") {
                try? FileManager.default.createDirectory(at: store.backupFolder, withIntermediateDirectories: true)
                NSWorkspace.shared.open(store.backupFolder)
            }
        }
        .menuIndicator(.hidden)
    }
}

struct DetailView: View {
    let store: DockStore
    let wallpaper: Wallpaper
    @Binding var profile: DockProfile
    @State private var editingAppearance = false
    @FocusState private var nameFocused: Bool

    private var isActive: Bool { profile.id == store.activeID }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header
                DockStage(contents: profile.contents, wallpaper: wallpaper)
                ItemsEditor(contents: $profile.contents)
                SettingsEditor(settings: $profile.contents.settings)
            }
            .padding(24)
            .frame(maxWidth: 1200)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(profile.name)
        .toolbar {
            ToolbarSpacer(.flexible)
            if isActive && store.hasUnappliedEdits {
                ToolbarItem { Button("Discard Edits") { store.discardEdits() }.disabled(store.isApplying) }
            }
            ToolbarItem(placement: .primaryAction) { switchButton }
        }
        .toolbar(removing: .title)
        // Otherwise the window opens with the name selected, and a stray key renames the Dock.
        .defaultFocus($nameFocused, false)
        .onAppear { DispatchQueue.main.async { nameFocused = false } }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Button { editingAppearance = true } label: { ProfileBadge(profile: profile, size: 46) }
                .buttonStyle(.plain)
                .help("Change the icon and color")
                .accessibilityLabel("Change the icon and color")
                .popover(isPresented: $editingAppearance, arrowEdge: .bottom) {
                    AppearancePicker(symbol: $profile.symbol, tint: $profile.tint)
                }
            VStack(alignment: .leading, spacing: 2) {
                TextField("Name", text: $profile.name)
                    .textFieldStyle(.plain)
                    .font(.title.bold())
                    .focused($nameFocused)
                Text(status).foregroundStyle(.secondary)
            }
        }
    }

    private var status: String {
        if !isActive { return "Saved. Switch to it to put it in your Dock." }
        return store.hasUnappliedEdits ? "In use, with edits you haven’t applied" : "In use"
    }

    @ViewBuilder private var switchButton: some View {
        if store.isApplying {
            ProgressView().controlSize(.small).padding(.horizontal, 10)
        } else if !isActive {
            Button("Switch to This Dock", systemImage: "arrow.left.arrow.right", action: activate)
                .labelStyle(.titleAndIcon).buttonStyle(.glassProminent).tint(profile.color)
        } else if store.hasUnappliedEdits {
            Button("Apply Edits", systemImage: "checkmark", action: activate)
                .labelStyle(.titleAndIcon).buttonStyle(.glassProminent).tint(profile.color)
        }
    }

    private func activate() { Task { await store.activate(profile.id) } }
}

struct AppearancePicker: View {
    @Binding var symbol: String
    @Binding var tint: String

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                ForEach(Palette.tints, id: \.self) { name in
                    Button { tint = name } label: {
                        Circle().fill(Palette.color(name).gradient).frame(width: 22, height: 22)
                            .overlay { Circle().strokeBorder(.primary, lineWidth: tint == name ? 2 : 0).padding(-3) }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(name)
                    .accessibilityAddTraits(tint == name ? .isSelected : [])
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(32)), count: 8), spacing: 4) {
                ForEach(Palette.symbols, id: \.self) { name in
                    Button { symbol = name } label: {
                        Image(systemName: name).frame(width: 32, height: 32)
                            .background(symbol == name ? Palette.color(tint).opacity(0.25) : .clear, in: .rect(cornerRadius: 8))
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(symbol == name ? .isSelected : [])
                }
            }
        }
        .padding(18)
    }
}
