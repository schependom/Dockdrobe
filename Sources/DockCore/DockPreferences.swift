import Foundation

/// Reads and writes the Dock's preferences domain.
public struct DockPreferences: Sendable {
    public static let systemDomain = "com.apple.dock"
    public let domain: String

    public init(domain: String = systemDomain) { self.domain = domain }

    public func read() throws -> DockContents {
        let id = domain as CFString
        CFPreferencesAppSynchronize(id)
        var plist: [String: Any] = [:]
        for key in DockContents.managedKeys { plist[key] = CFPreferencesCopyAppValue(key as CFString, id) }
        return try DockContents(plist: plist)
    }

    public struct WriteError: LocalizedError {
        public var errorDescription: String? { "macOS refused to save the Dock’s preferences." }
    }

    public func write(_ contents: DockContents) throws {
        let plist = contents.plist
        let id = domain as CFString
        let removed = DockContents.managedKeys.filter { plist[$0] == nil }
        CFPreferencesSetMultiple(plist as CFDictionary, removed as CFArray, id,
                                 kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        guard CFPreferencesSynchronize(id, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) else { throw WriteError() }
    }

    /// Writes `contents`, restarts the Dock, and checks that they stuck.
    public func apply(_ contents: DockContents) async throws {
        for _ in 0..<2 {
            try write(contents)
            guard domain == Self.systemDomain else { return }
            try await restartDock()
            // A Dock that was about to save its own state can overwrite ours while quitting.
            try await Task.sleep(for: .seconds(1.2))
            if let live = try? read(), live.matches(contents) { return }
        }
        throw NotAppliedError()
    }

    public struct NotAppliedError: LocalizedError {
        public var errorDescription: String? { "The Dock restarted, but didn’t keep all of the changes." }
    }

    private func restartDock() async throws {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/killall")
        process.arguments = ["Dock"]
        try process.run()
        while process.isRunning { try await Task.sleep(for: .milliseconds(20)) }
    }
}
