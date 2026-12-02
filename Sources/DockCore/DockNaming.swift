extension DockProfile {
    public static let tints = ["blue", "purple", "pink", "orange", "green", "teal", "red", "yellow", "gray"]

    static let funNames = [
        "Paradocks", "Unorthodocks", "What’s Up, Dock?", "Dock Holiday", "Hickory Dickory", "Pier Pressure",
        "Full Dock Ahead", "Dock of the Bay", "Dockumentary", "Dockadence", "Harbor Master", "Dry Dock",
        "Anchors Aweigh", "Ship Happens", "Knot Working", "Sea Change", "Deep End", "Plot Dockstination",
    ]
}

extension DockStore {
    /// The color fewest Docks use, in palette order.
    var nextTint: String {
        DockProfile.tints.min { a, b in
            profiles.count { $0.tint == a } < profiles.count { $0.tint == b }
        } ?? "blue"
    }

    /// A fun name no other Dock has.
    var nextName: String {
        let taken = Set(profiles.map(\.name))
        if let name = DockProfile.funNames.filter({ !taken.contains($0) }).randomElement() { return name }
        var number = 2
        while taken.contains("Paradocks \(number)") { number += 1 }
        return "Paradocks \(number)"
    }
}
