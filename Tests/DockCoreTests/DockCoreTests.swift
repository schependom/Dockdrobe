import Foundation
import Testing
@testable import DockCore

/// Runs against a throwaway preferences domain; never touches com.apple.dock.
@MainActor @Suite(.serialized)
struct DockCoreTests {
    let preferences = DockPreferences(domain: "be.visco.dockswitch.tests")
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    static let notes = DockTile.file(URL(filePath: "/System/Applications/Notes.app"))
    static let calculator = DockTile.file(URL(filePath: "/System/Applications/Calculator.app"))

    func cleanUp() {
        let id = preferences.domain as CFString
        for key in DockContents.managedKeys { CFPreferencesSetAppValue(key as CFString, nil, id) }
        CFPreferencesAppSynchronize(id)
        try? FileManager.default.removeItem(at: folder)
    }

    func sample() throws -> DockContents {
        let app: [String: Any] = [
            "GUID": 123, "tile-type": "file-tile",
            "tile-data": ["book": Data([1, 2, 3]), "file-label": "Preview", "unknown-key": "kept",
                          "file-data": ["_CFURLString": "file:///System/Applications/Preview.app/", "_CFURLStringType": 15]],
        ]
        var contents = DockContents()
        contents.apps = [DockTile(plist: app)!, .spacer(.spacer), .spacer(.smallSpacer), .spacer(.flexSpacer), Self.notes]
        contents.others = [.file(URL(filePath: "/Applications", directoryHint: .isDirectory))]
        contents.settings.tileSize = 29
        contents.settings.magnification = true
        contents.settings.largeSize = 105
        contents.settings.autohideDelay = 0
        return contents
    }

    @Test func tilesKeepTheirRawData() throws {
        defer { cleanUp() }
        let contents = try sample()
        let decoded = try JSONDecoder().decode(DockContents.self, from: JSONEncoder().encode(contents))
        #expect(decoded == contents)
        try preferences.write(decoded)
        let live = try preferences.read()
        #expect(live.matches(contents))
        #expect(live.apps.map(\.kind) == [.app, .spacer, .smallSpacer, .flexSpacer, .app])
        #expect(live.others.map(\.kind) == [.folder])
        let data = try #require(live.apps[0].plist["tile-data"] as? [String: Any])
        #expect(data["book"] as? Data == Data([1, 2, 3]))
        #expect(data["unknown-key"] as? String == "kept")
    }

    @Test func unsetOptionsAreRemoved() throws {
        defer { cleanUp() }
        var contents = try sample()
        try preferences.write(contents)
        #expect(try preferences.read().settings.autohideDelay == 0)
        contents.settings.autohideDelay = nil
        try preferences.write(contents)
        #expect(try preferences.read().settings.autohideDelay == nil)
    }

    @Test func missingTilesAreAnErrorNotAnEmptyDock() {
        #expect(throws: DockContents.ParseError.self) { try DockContents(plist: ["tilesize": 40]) }
    }

    @Test func switchingThereAndBackRestoresEverything() async throws {
        defer { cleanUp() }
        let original = try sample()
        try preferences.write(original)
        let store = DockStore(folder: folder, preferences: preferences)
        let first = try #require(store.activeID)
        let second = try #require(store.duplicate(first))
        store.profiles[1].contents.settings.autohide = true
        store.profiles[1].contents.apps.removeLast()

        await store.activate(second)
        #expect(try preferences.read().settings.autohide)
        #expect(try preferences.read().apps.count == 4)
        await store.activate(first)
        #expect(try preferences.read().matches(original))
        #expect(store.errorMessage == nil)

        let reloaded = DockStore(folder: folder, preferences: preferences)
        #expect(reloaded.profiles == store.profiles)
        #expect(reloaded.activeID == first)
    }

    @Test func changesMadeInTheDockFollowTheActiveProfile() async throws {
        defer { cleanUp() }
        try preferences.write(try sample())
        let store = DockStore(folder: folder, preferences: preferences)
        let first = try #require(store.activeID)
        let second = try #require(store.duplicate(first))

        var live = try preferences.read()
        live.apps.append(Self.calculator)
        try preferences.write(live)
        await store.activate(second)
        #expect(store.profiles.first { $0.id == first }?.contents.apps.count == 6)
        #expect(store.profiles.first { $0.id == second }?.contents.apps.count == 5)
    }

    @Test func unappliedEditsWinOverDockChanges() throws {
        defer { cleanUp() }
        try preferences.write(try sample())
        let store = DockStore(folder: folder, preferences: preferences)
        store.profiles[0].contents.settings.tileSize = 80
        #expect(store.hasUnappliedEdits)

        var live = try preferences.read()
        live.settings.autohide = true
        try preferences.write(live)
        store.syncFromDock()
        #expect(store.profiles[0].contents.settings.tileSize == 80)
        #expect(!store.profiles[0].contents.settings.autohide)

        store.discardEdits()
        #expect(store.profiles[0].contents.matches(live))
    }

    @Test func editsInTheAppAndInTheDockAreCombined() throws {
        defer { cleanUp() }
        try preferences.write(try sample())
        let store = DockStore(folder: folder, preferences: preferences)
        store.profiles[0].contents.settings.tileSize = 80

        var live = try preferences.read()
        live.apps.append(Self.calculator)
        try preferences.write(live)
        store.syncFromDock()
        #expect(store.profiles[0].contents.apps.count == 6)
        #expect(store.profiles[0].contents.settings.tileSize == 80)
        #expect(store.hasUnappliedEdits)
    }

    @Test func dockChangesAreFollowedWhileRunning() async throws {
        defer { cleanUp() }
        try preferences.write(try sample())
        let store = DockStore(folder: folder, preferences: preferences)
        let watcher = Task { await store.followDock() }
        defer { watcher.cancel() }

        var live = try preferences.read()
        live.apps.removeLast()
        try preferences.write(live)
        for _ in 0..<60 where store.profiles[0].contents.apps.count != 4 { try await Task.sleep(for: .milliseconds(100)) }
        #expect(store.profiles[0].contents.apps.count == 4)
        #expect(!store.hasUnappliedEdits)
    }

    @Test func trailingSpaceRoundTrips() throws {
        defer { cleanUp() }
        var contents = try sample()
        for space in DockSettings.TrailingSpace.allCases {
            contents.settings.trailingSpace = space
            try preferences.write(contents)
            let live = try preferences.read()
            #expect(live.settings.trailingSpace == space)
            #expect(live.matches(contents))
        }
        // A spacer placed last by hand is the same thing.
        contents.settings.trailingSpace = .none
        contents.apps.append(.spacer(.smallSpacer))
        try preferences.write(contents)
        let live = try preferences.read()
        #expect(live.settings.trailingSpace == .small)
        #expect(live.matches(contents))
    }

    @Test func trailingSpaceStaysLastWhenAnAppIsPinned() throws {
        defer { cleanUp() }
        var contents = try sample()
        contents.settings.trailingSpace = .regular
        try preferences.write(contents)
        let store = DockStore(folder: folder, preferences: preferences)

        // The Dock pins after the spacer.
        var live = DockContents()
        live.settings = contents.settings
        live.settings.trailingSpace = .none
        live.others = contents.others
        live.apps = contents.apps + [.spacer(.spacer), Self.calculator]
        try preferences.write(live)
        store.syncFromDock()
        let result = store.profiles[0].contents
        #expect(result.settings.trailingSpace == .regular)
        #expect(result.apps.count == contents.apps.count + 1)
        #expect(result.apps.last?.label == "Calculator")
        #expect(store.hasUnappliedEdits)
    }

    @Test func removingTheTrailingSpaceInTheDockTurnsItOff() throws {
        defer { cleanUp() }
        var contents = try sample()
        contents.settings.trailingSpace = .regular
        try preferences.write(contents)
        let store = DockStore(folder: folder, preferences: preferences)
        contents.settings.trailingSpace = .none
        try preferences.write(contents)
        store.syncFromDock()
        #expect(store.profiles[0].contents.settings.trailingSpace == .none)
        #expect(try FileManager.default.contentsOfDirectory(atPath: store.backupFolder.path()).count == 1)
        #expect(!store.hasUnappliedEdits)
    }

    /// The state left behind when a switch is interrupted: active profile set, no baseline.
    @Test func interruptedSwitchDoesNotOverwriteProfiles() throws {
        defer { cleanUp() }
        var live = try sample()
        try preferences.write(live)
        let saved = DockProfile(name: "Saved", contents: try preferences.read())
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let library = DockStore.Library(profiles: [saved], activeID: saved.id, baseline: nil)
        try JSONEncoder().encode(library).write(to: folder.appending(path: "docks.json"))

        live.apps.removeAll()
        try preferences.write(live)
        let store = DockStore(folder: folder, preferences: preferences)
        #expect(store.profiles[0].contents == saved.contents)
        #expect(store.hasUnappliedEdits)
    }

    /// A library written by an app version with fewer, or different, settings.
    @Test func librariesFromOtherVersionsStillLoad() throws {
        defer { cleanUp() }
        try preferences.write(try sample())
        let id = UUID()
        let tile = try #require(String(data: JSONEncoder().encode(Self.notes), encoding: .utf8))
        let json = """
            {"profiles":[{"id":"\(id)","name":"Old","futureKey":1,"contents":{"apps":[\(tile)],"others":[],
            "settings":{"tileSize":40,"minimizeEffect":"unheard-of","futureSetting":true}}}]}
            """
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(json.utf8).write(to: folder.appending(path: "docks.json"))
        let store = DockStore(folder: folder, preferences: preferences)
        #expect(store.errorMessage == nil)
        #expect(store.profiles.map(\.id) == [id])
        #expect(store.profiles[0].contents.settings.tileSize == 40)
        #expect(store.profiles[0].contents.settings.minimizeEffect == .genie)
        #expect(store.profiles[0].contents.apps.count == 1)
    }

    /// An unopenable file (here, a folder in its place) must not be replaced.
    @Test func unopenableLibraryIsNotOverwritten() throws {
        defer { cleanUp() }
        try preferences.write(try sample())
        let path = folder.appending(path: "docks.json")
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        let store = DockStore(folder: folder, preferences: preferences)
        store.flush()
        #expect(store.errorMessage != nil)
        var isDirectory: ObjCBool = false
        #expect(FileManager.default.fileExists(atPath: path.path(), isDirectory: &isDirectory) && isDirectory.boolValue)
    }

    @Test func newDocksGetTheirOwnColorAndName() throws {
        defer { cleanUp() }
        try preferences.write(try sample())
        let store = DockStore(folder: folder, preferences: preferences)
        #expect(store.profiles[0].name == "My Dock")
        for _ in 1..<DockProfile.tints.count { _ = store.addEmpty() }
        #expect(Set(store.profiles.map(\.tint)) == Set(DockProfile.tints))
        for _ in 0..<20 { store.captureCurrent() }
        #expect(Set(store.profiles.map(\.name)).count == store.profiles.count)
    }

    @Test func unreadableLibraryIsKept() throws {
        defer { cleanUp() }
        try preferences.write(try sample())
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("nope".utf8).write(to: folder.appending(path: "docks.json"))
        let store = DockStore(folder: folder, preferences: preferences)
        #expect(store.errorMessage != nil)
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path())
        #expect(names.contains { $0.hasPrefix("docks-unreadable") })
    }
}
