import Foundation
import Observation

/// The saved Docks, and the logic for switching between them.
@MainActor @Observable
public final class DockStore {
    struct Library: Codable {
        var profiles: [DockProfile]
        var activeID: UUID?
        var baseline: DockContents?
    }

    public var profiles: [DockProfile] = [] { didSet { scheduleSave() } }
    public private(set) var activeID: UUID? { didSet { scheduleSave() } }
    /// What the Dock and the active profile last agreed on. Tells edits made here apart from
    /// changes made directly in the Dock.
    private var baseline: DockContents? { didSet { scheduleSave() } }
    public private(set) var isApplying = false
    public var errorMessage: String?

    public let folder: URL
    private let preferences: DockPreferences
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var canSave = false

    private var fileURL: URL { folder.appending(path: "docks.json") }
    public var backupFolder: URL { folder.appending(path: "Backups", directoryHint: .isDirectory) }

    public init(folder: URL, preferences: DockPreferences = DockPreferences()) {
        self.folder = folder
        self.preferences = preferences
        // If the saved Docks can't be read or kept safe, never save over them.
        canSave = load()
        if profiles.isEmpty { captureCurrent(name: "My Dock", makeActive: true) } else { syncFromDock() }
    }

    // MARK: Lookup

    public var active: DockProfile? { profiles.first { $0.id == activeID } }

    /// The active profile was edited here and the edits aren't in the Dock yet.
    public var hasUnappliedEdits: Bool {
        guard let active else { return false }
        guard let baseline else { return true }
        return !active.contents.matches(baseline)
    }

    // MARK: Creating and removing

    @discardableResult
    public func captureCurrent(name: String? = nil, makeActive: Bool = false) -> UUID? {
        do {
            let contents = try preferences.read()
            let profile = DockProfile(name: name ?? nextName, tint: nextTint, contents: contents)
            profiles.append(profile)
            if makeActive {
                activeID = profile.id
                baseline = contents
            }
            return profile.id
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    public func addEmpty() -> UUID {
        add(DockProfile(name: nextName, tint: nextTint, contents: DockContents()))
    }

    public func add(_ profile: DockProfile) -> UUID {
        profiles.append(profile)
        return profile.id
    }

    public func duplicate(_ id: UUID) -> UUID? {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { return nil }
        var copy = profiles[index]
        copy.id = UUID()
        copy.name += " Copy"
        copy.tint = nextTint
        copy.contents.apps = copy.contents.apps.map { $0.duplicate() }
        copy.contents.others = copy.contents.others.map { $0.duplicate() }
        profiles.insert(copy, at: index + 1)
        return copy.id
    }

    /// Imports a backup, or a file made with `defaults export com.apple.dock`.
    public func importDock(from url: URL) -> UUID? {
        do {
            let object = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
            let contents = try DockContents(plist: object as? [String: Any] ?? [:])
            return add(DockProfile(name: url.deletingPathExtension().lastPathComponent, tint: nextTint, contents: contents))
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    public func delete(_ id: UUID) {
        guard profiles.count > 1, id != activeID else { return }
        profiles.removeAll { $0.id == id }
    }

    // MARK: Switching

    /// Brings changes made directly in the Dock (an icon dragged in, a resize) into the active
    /// profile. Where the settings, the apps, or the folders were also edited in the app and not
    /// applied yet, the app's edits win for that part.
    public func syncFromDock() {
        guard !isApplying, let baseline, let index = profiles.firstIndex(where: { $0.id == activeID }),
              let live = try? preferences.read(), !live.matches(baseline)
        else { return }
        let current = profiles[index].contents
        let update = live.restoringTrailingSpace(from: baseline)
        var merged = current
        if current.settingsMatch(baseline) { merged.settings = update.settings }
        if current.appsMatch(baseline) { merged.apps = update.apps }
        if current.othersMatch(baseline) { merged.others = update.others }
        // Resizes alone don't need a backup, and would push out the useful ones.
        if !merged.appsMatch(current) || !merged.othersMatch(current)
            || merged.normalized.settings.trailingSpace != current.normalized.settings.trailingSpace {
            backUp(current, label: profiles[index].name)
        }
        profiles[index].contents = merged
        self.baseline = live
    }

    /// Follows changes in the Dock while the app runs.
    public func followDock() async {
        var pending: DockContents?
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1.5), tolerance: .seconds(0.5))
            guard !isApplying, let baseline, let live = try? preferences.read(), !live.matches(baseline) else {
                pending = nil
                continue
            }
            // Wait until it holds still, so dragging the Dock's divider counts as one change.
            if let last = pending, last.matches(live) {
                syncFromDock()
                pending = nil
            } else {
                pending = live
            }
        }
    }

    public func activate(_ id: UUID) async {
        guard !isApplying else { return }
        syncFromDock()
        guard let target = profiles.first(where: { $0.id == id }) else { return }
        isApplying = true
        defer { isApplying = false }
        do {
            backUp(try preferences.read(), label: "Before \(target.name)")
            // With no baseline nothing is synced, so an interrupted switch can't copy one Dock
            // into another profile.
            baseline = nil
            activeID = id
            flush()
            try await preferences.apply(target.contents)
            baseline = target.contents
            flush()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func discardEdits() {
        guard !isApplying, let index = profiles.firstIndex(where: { $0.id == activeID }) else { return }
        do {
            let live = try preferences.read()
            profiles[index].contents = live
            baseline = live
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: Files

    private func backUp(_ contents: DockContents, label: String) {
        do {
            let files = FileManager.default
            try files.createDirectory(at: backupFolder, withIntermediateDirectories: true)
            let stamp = Date.now.formatted(.verbatim(
                "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits)",
                locale: Locale(identifier: "en_US_POSIX"), timeZone: .current, calendar: .init(identifier: .gregorian)))
            let safe = label.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            let data = try PropertyListSerialization.data(fromPropertyList: contents.plist, format: .xml, options: 0)
            try data.write(to: backupFolder.appending(path: "\(stamp) \(safe).plist"))
            let all = try files.contentsOfDirectory(at: backupFolder, includingPropertiesForKeys: nil)
                .filter { $0.pathExtension == "plist" }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
            for old in all.dropLast(30) { try files.removeItem(at: old) }
        } catch {
            errorMessage = "The backup couldn’t be saved: \(error.localizedDescription)"
        }
    }

    private func load() -> Bool {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch CocoaError.fileReadNoSuchFile {
            return true
        } catch {
            errorMessage = "Your saved Docks couldn’t be opened, so changes won’t be saved: \(error.localizedDescription)"
            return false
        }
        do {
            let library = try JSONDecoder().decode(Library.self, from: data)
            profiles = library.profiles.map {
                var profile = $0
                profile.contents = profile.contents.normalized
                return profile
            }
            activeID = library.activeID
            baseline = library.baseline
            return true
        } catch {
            // Keep the unreadable file instead of overwriting it.
            let aside = folder.appending(path: "docks-unreadable-\(Int(Date.now.timeIntervalSince1970)).json")
            do {
                try FileManager.default.moveItem(at: fileURL, to: aside)
            } catch {
                errorMessage = "Your saved Docks couldn’t be read, so changes won’t be saved."
                return false
            }
            errorMessage = "Your saved Docks couldn’t be read. The file was kept as \(aside.lastPathComponent)."
            return true
        }
    }

    private func scheduleSave() {
        guard canSave else { return }
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    public func flush() {
        saveTask?.cancel()
        guard canSave else { return }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(Library(profiles: profiles, activeID: activeID, baseline: baseline))
            try data.write(to: fileURL, options: .atomic)
        } catch {
            errorMessage = "Your Docks couldn’t be saved: \(error.localizedDescription)"
        }
    }
}
