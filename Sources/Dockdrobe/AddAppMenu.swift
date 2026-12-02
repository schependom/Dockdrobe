import AppKit
import DockCore
import SwiftUI

/// A menu of apps to add, with the ones that are open right now first.
struct AddAppMenu: View {
    nonisolated struct Candidate: Identifiable, Sendable {
        let url: URL
        let name: String
        let bundleIdentifier: String?
        var id: String { bundleIdentifier ?? url.path(percentEncoded: false) }
    }

    @Binding var apps: [DockTile]
    let chooseOther: () -> Void
    @State private var open: [Candidate] = []
    @State private var installed: [Candidate] = []

    var body: some View {
        // Apps already in this Dock aren't suggestions.
        let added = Set(apps.flatMap { [$0.bundleIdentifier, $0.url?.path(percentEncoded: false)] }.compactMap { $0 })
        let suggestions = open.filter { !Self.isAdded($0, added) }

        Menu("Add App", systemImage: "plus") {
            if !suggestions.isEmpty {
                Section("Open Now") { ForEach(suggestions) { item($0) } }
            }
            Menu("All Apps") {
                ForEach(installed) { item($0).disabled(Self.isAdded($0, added)) }
            }
            Divider()
            Button("Choose Another App…", action: chooseOther)
        }
        .fixedSize()
        .task { await refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await refresh() }
        }
        .onReceive(Self.launches) { _ in open = Self.openApps() }
        .onReceive(Self.quits) { _ in open = Self.openApps() }
    }

    private static let launches = NSWorkspace.shared.notificationCenter
        .publisher(for: NSWorkspace.didLaunchApplicationNotification).receive(on: DispatchQueue.main)
    private static let quits = NSWorkspace.shared.notificationCenter
        .publisher(for: NSWorkspace.didTerminateApplicationNotification).receive(on: DispatchQueue.main)

    private func refresh() async {
        open = Self.openApps()
        installed = await Self.installedApps()
    }

    private func item(_ app: Candidate) -> some View {
        Button { apps.append(.file(app.url)) } label: {
            Label { Text(app.name) } icon: { Image(nsImage: IconCache.menuIcon(for: app.url)) }
                .labelStyle(.titleAndIcon)
        }
    }

    private static func isAdded(_ app: Candidate, _ added: Set<String>) -> Bool {
        app.bundleIdentifier.map(added.contains) ?? false || added.contains(app.url.path(percentEncoded: false))
    }

    private static func openApps() -> [Candidate] {
        unique(NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular, app.bundleIdentifier != "com.apple.finder",
                  let url = app.bundleURL, url.pathExtension == "app" else { return nil }
            return Candidate(url: url, name: app.localizedName ?? url.deletingPathExtension().lastPathComponent,
                             bundleIdentifier: app.bundleIdentifier)
        })
    }

    @concurrent private static func installedApps() async -> [Candidate] {
        let files = FileManager.default
        let roots = [
            URL(filePath: "/Applications"), URL(filePath: "/System/Applications"),
            URL(filePath: "/System/Cryptexes/App/System/Applications"),
            URL.homeDirectory.appending(path: "Applications"),
        ]
        var found: [Candidate] = []
        for root in roots {
            guard let walker = files.enumerator(at: root, includingPropertiesForKeys: nil,
                                                options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            while let url = walker.nextObject() as? URL {
                if walker.level >= 3 { walker.skipDescendants() }
                guard url.pathExtension == "app" else { continue }
                walker.skipDescendants()
                found.append(Candidate(
                    url: url,
                    name: files.displayName(atPath: url.path(percentEncoded: false))
                        .replacingOccurrences(of: ".app", with: "", options: [.anchored, .backwards]),
                    bundleIdentifier: Bundle(url: url)?.bundleIdentifier))
            }
        }
        return unique(found)
    }

    private nonisolated static func unique(_ candidates: [Candidate]) -> [Candidate] {
        var seen = Set<String>()
        return candidates.filter { seen.insert($0.id).inserted }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
