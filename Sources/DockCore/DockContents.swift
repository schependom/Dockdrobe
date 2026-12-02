import Foundation

public struct DockSettings: Codable, Equatable, Sendable {
    public enum Orientation: String, Codable, CaseIterable, Sendable { case left, bottom, right }
    public enum MinimizeEffect: String, Codable, CaseIterable, Sendable { case genie, scale, suck }

    /// Empty space after the last pinned app, setting apart open apps that aren't pinned.
    public enum TrailingSpace: String, Codable, CaseIterable, Sendable {
        case none, small, regular

        public var spacer: DockTile.Kind? {
            switch self {
            case .none: nil
            case .small: .smallSpacer
            case .regular: .spacer
            }
        }
    }

    public var trailingSpace: TrailingSpace = .none
    public var orientation: Orientation = .bottom
    public var tileSize: Double = 48
    public var magnification = false
    public var largeSize: Double = 128
    public var autohide = false
    /// Seconds; `nil` leaves the choice to macOS.
    public var autohideDelay: Double?
    public var autohideDuration: Double?
    public var minimizeEffect: MinimizeEffect = .genie
    public var minimizeToApplication = false
    public var animateLaunch = true
    public var showIndicators = true
    public var showRecents = true

    public init() {}
}

// Saved Docks outlive app versions: a missing or unknown value falls back to its default, so
// adding a setting never makes an older file unreadable.
extension DockSettings {
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? values.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }
        self.init()
        trailingSpace = value(.trailingSpace, trailingSpace)
        orientation = value(.orientation, orientation)
        tileSize = value(.tileSize, tileSize)
        magnification = value(.magnification, magnification)
        largeSize = value(.largeSize, largeSize)
        autohide = value(.autohide, autohide)
        autohideDelay = value(.autohideDelay, autohideDelay)
        autohideDuration = value(.autohideDuration, autohideDuration)
        minimizeEffect = value(.minimizeEffect, minimizeEffect)
        minimizeToApplication = value(.minimizeToApplication, minimizeToApplication)
        animateLaunch = value(.animateLaunch, animateLaunch)
        showIndicators = value(.showIndicators, showIndicators)
        showRecents = value(.showRecents, showRecents)
    }
}

/// Everything a saved Dock controls: its settings and its tiles on both sides of the divider.
public struct DockContents: Codable, Equatable, Sendable {
    public var settings = DockSettings()
    public var apps: [DockTile] = []
    public var others: [DockTile] = []

    public init() {}

    public enum ParseError: LocalizedError {
        case notADock
        public var errorDescription: String? { "The Dock’s preferences couldn’t be read." }
    }

    static let appsKey = "persistent-apps"
    static let othersKey = "persistent-others"
    static let managedKeys = [
        appsKey, othersKey, "orientation", "tilesize", "magnification", "largesize", "autohide",
        "autohide-delay", "autohide-time-modifier", "mineffect", "minimize-to-application",
        "launchanim", "show-process-indicators", "show-recents",
    ]

    public init(plist: [String: Any]) throws {
        // A missing list means the Dock is mid-reset. Reading it as "empty" could wipe a saved Dock.
        guard let apps = plist[Self.appsKey] as? [[String: Any]] else { throw ParseError.notADock }
        self.apps = apps.compactMap { DockTile(plist: $0) }
        others = (plist[Self.othersKey] as? [[String: Any]] ?? []).compactMap { DockTile(plist: $0) }

        func bool(_ key: String, _ fallback: Bool) -> Bool { (plist[key] as? NSNumber)?.boolValue ?? fallback }
        func double(_ key: String) -> Double? { (plist[key] as? NSNumber)?.doubleValue }
        settings.orientation = (plist["orientation"] as? String).flatMap(DockSettings.Orientation.init) ?? .bottom
        settings.tileSize = double("tilesize") ?? 48
        settings.magnification = bool("magnification", false)
        settings.largeSize = double("largesize") ?? 128
        settings.autohide = bool("autohide", false)
        settings.autohideDelay = double("autohide-delay")
        settings.autohideDuration = double("autohide-time-modifier")
        settings.minimizeEffect = (plist["mineffect"] as? String).flatMap(DockSettings.MinimizeEffect.init) ?? .genie
        settings.minimizeToApplication = bool("minimize-to-application", false)
        settings.animateLaunch = bool("launchanim", true)
        settings.showIndicators = bool("show-process-indicators", true)
        settings.showRecents = bool("show-recents", true)
        self = normalized
    }

    /// In the Dock, the trailing space is simply a spacer that comes last.
    var normalized: DockContents {
        guard settings.trailingSpace == .none, let last = apps.last,
              let space = DockSettings.TrailingSpace.allCases.first(where: { $0.spacer == last.kind }) else { return self }
        var result = self
        result.apps.removeLast()
        result.settings.trailingSpace = space
        return result
    }

    /// The tiles before the divider as the Dock shows them, with the trailing space.
    public var appsWithTrailingSpace: [DockTile] {
        settings.trailingSpace.spacer.map { apps + [.spacer($0)] } ?? apps
    }

    /// Pinning an app puts it after the trailing spacer. This takes that stranded spacer back out
    /// and keeps the setting on, given what the Dock held before.
    func restoringTrailingSpace(from previous: DockContents) -> DockContents {
        let previous = previous.normalized
        guard let kind = previous.settings.trailingSpace.spacer, settings.trailingSpace == .none,
              apps.count(where: { $0.kind == kind }) > previous.apps.count(where: { $0.kind == kind }),
              let index = apps.lastIndex(where: { $0.kind == kind }) else { return self }
        var result = self
        result.apps.remove(at: index)
        result.settings.trailingSpace = previous.settings.trailingSpace
        return result
    }

    public var plist: [String: Any] {
        var result: [String: Any] = [
            Self.appsKey: appsWithTrailingSpace.map(\.plist),
            Self.othersKey: others.map(\.plist),
            "orientation": settings.orientation.rawValue,
            "tilesize": settings.tileSize,
            "magnification": settings.magnification,
            "largesize": settings.largeSize,
            "autohide": settings.autohide,
            "mineffect": settings.minimizeEffect.rawValue,
            "minimize-to-application": settings.minimizeToApplication,
            "launchanim": settings.animateLaunch,
            "show-process-indicators": settings.showIndicators,
            "show-recents": settings.showRecents,
        ]
        result["autohide-delay"] = settings.autohideDelay
        result["autohide-time-modifier"] = settings.autohideDuration
        return result
    }

    /// Equality that ignores details the Dock rewrites by itself.
    public func matches(_ other: DockContents) -> Bool {
        settingsMatch(other) && appsMatch(other) && othersMatch(other)
    }

    func settingsMatch(_ other: DockContents) -> Bool {
        var a = normalized.settings, b = other.normalized.settings
        guard abs(a.tileSize - b.tileSize) < 0.5, abs(a.largeSize - b.largeSize) < 0.5 else { return false }
        a.tileSize = 0; b.tileSize = 0
        a.largeSize = 0; b.largeSize = 0
        return a == b
    }

    func appsMatch(_ other: DockContents) -> Bool {
        normalized.apps.map(\.signature) == other.normalized.apps.map(\.signature)
    }
    func othersMatch(_ other: DockContents) -> Bool { others.map(\.signature) == other.others.map(\.signature) }
}

public struct DockProfile: Identifiable, Codable, Equatable, Sendable {
    public var id = UUID()
    public var name: String
    public var symbol: String
    public var tint: String
    public var contents: DockContents

    public init(name: String, symbol: String = "dock.rectangle", tint: String = "blue", contents: DockContents) {
        self.name = name
        self.symbol = symbol
        self.tint = tint
        self.contents = contents
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        contents = try values.decode(DockContents.self, forKey: .contents)
        symbol = try values.decodeIfPresent(String.self, forKey: .symbol) ?? "dock.rectangle"
        tint = try values.decodeIfPresent(String.self, forKey: .tint) ?? "blue"
    }
}
