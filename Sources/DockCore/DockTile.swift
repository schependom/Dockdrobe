import Foundation

/// One entry in the Dock.
///
/// The tile's original property list is kept verbatim, because it holds data (bookmarks, GUIDs,
/// stack options) that can't be rebuilt from the path alone.
public struct DockTile: Identifiable, Hashable, Sendable {
    public enum Kind: String, Sendable {
        case app, folder, file, link, spacer, smallSpacer, flexSpacer, unknown

        public var isSpacer: Bool { self == .spacer || self == .smallSpacer || self == .flexSpacer }
    }

    public let id: UUID
    public private(set) var raw: Data
    public let kind: Kind
    public let label: String
    public let url: URL?

    public init?(plist: [String: Any], id: UUID = UUID()) {
        guard let raw = try? PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
        else { return nil }
        let data = plist["tile-data"] as? [String: Any] ?? [:]
        let fileData = data["file-data"] as? [String: Any]
        var url: URL?
        if let string = fileData?["_CFURLString"] as? String {
            // Type 0 is a plain POSIX path; 15 is a file URL.
            url = string.hasPrefix("/") ? URL(filePath: string) : URL(string: string)
        } else if let link = data["url"] as? [String: Any], let string = link["_CFURLString"] as? String {
            url = URL(string: string)
        }

        self.id = id
        self.raw = raw
        self.url = url
        switch plist["tile-type"] as? String {
        case "spacer-tile": kind = .spacer
        case "small-spacer-tile": kind = .smallSpacer
        case "flex-spacer-tile": kind = .flexSpacer
        case "directory-tile": kind = .folder
        case "url-tile": kind = .link
        case "file-tile": kind = url?.pathExtension == "app" ? .app : .file
        default: kind = .unknown
        }
        let stored = data["file-label"] as? String ?? data["label"] as? String ?? ""
        label = stored.isEmpty ? (url?.deletingPathExtension().lastPathComponent ?? "") : stored
    }

    public var plist: [String: Any] {
        (try? PropertyListSerialization.propertyList(from: raw, format: nil)) as? [String: Any] ?? [:]
    }

    public var bundleIdentifier: String? {
        (plist["tile-data"] as? [String: Any])?["bundle-identifier"] as? String
    }

    public static func spacer(_ kind: Kind) -> DockTile {
        let type = switch kind {
        case .smallSpacer: "small-spacer-tile"
        case .flexSpacer: "flex-spacer-tile"
        default: "spacer-tile"
        }
        return DockTile(plist: ["tile-type": type, "tile-data": ["file-label": ""]])!
    }

    public static func file(_ url: URL) -> DockTile {
        let isApp = url.pathExtension == "app"
        let isFolder = !isApp && url.hasDirectoryPath
        var data: [String: Any] = [
            "file-data": ["_CFURLString": url.absoluteString, "_CFURLStringType": 15],
            "file-label": FileManager.default.displayName(atPath: url.path(percentEncoded: false))
                .replacingOccurrences(of: ".app", with: "", options: [.anchored, .backwards]),
            "file-type": isApp ? 41 : (isFolder ? 2 : 32),
        ]
        if isApp, let identifier = Bundle(url: url)?.bundleIdentifier { data["bundle-identifier"] = identifier }
        if isFolder { data.merge(["arrangement": 1, "displayas": 0, "showas": 0]) { $1 } }
        return DockTile(plist: ["tile-type": isFolder ? "directory-tile" : "file-tile", "tile-data": data])!
    }

    /// A copy with one stack option (`showas`, `displayas`, `arrangement`) changed.
    public func setting(_ key: String, to value: Int) -> DockTile {
        var plist = plist
        var data = plist["tile-data"] as? [String: Any] ?? [:]
        data[key] = value
        plist["tile-data"] = data
        return DockTile(plist: plist, id: id) ?? self
    }

    public func option(_ key: String) -> Int {
        ((plist["tile-data"] as? [String: Any])?[key] as? NSNumber)?.intValue ?? 0
    }

    public func duplicate() -> DockTile { DockTile(plist: plist) ?? self }

    /// Identity that survives the Dock rewriting bookmarks and modification dates.
    var signature: String {
        var parts = [kind.rawValue, url?.path(percentEncoded: false) ?? ""]
        if kind == .folder { parts += ["showas", "displayas", "arrangement"].map { String(option($0)) } }
        if kind == .unknown { parts.append(raw.base64EncodedString()) }
        return parts.joined(separator: "|")
    }
}

extension DockTile: Codable {
    enum CodingKeys: CodingKey { case id, raw }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try container.decode(Data.self, forKey: .raw)
        guard let plist = try PropertyListSerialization.propertyList(from: raw, format: nil) as? [String: Any],
              let tile = DockTile(plist: plist, id: try container.decode(UUID.self, forKey: .id))
        else { throw DecodingError.dataCorruptedError(forKey: .raw, in: container, debugDescription: "Not a Dock tile") }
        self = tile
        self.raw = raw
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(raw, forKey: .raw)
    }
}
