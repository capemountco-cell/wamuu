import Foundation

/// The colors a person can pick. Each person in a couple gets a different one.
public enum PersonPalette {
    public struct Swatch: Equatable, Sendable {
        public var hex: String
        public var softHex: String
        public var name: String
    }

    public static let all: [Swatch] = [
        Swatch(hex: "#C2186B", softHex: "#FCE7F1", name: "Pink"),
        Swatch(hex: "#3730A3", softHex: "#E8E7FB", name: "Indigo"),
        Swatch(hex: "#C2410C", softHex: "#FDEDE3", name: "Orange"),
        Swatch(hex: "#0F766E", softHex: "#E1F3F1", name: "Teal"),
        Swatch(hex: "#7E22CE", softHex: "#F2E8FB", name: "Purple"),
        Swatch(hex: "#A16207", softHex: "#FBF1DD", name: "Gold"),
    ]

    public static func swatch(_ hex: String?) -> Swatch? {
        guard let hex else { return nil }
        return all.first { $0.hex.caseInsensitiveCompare(hex) == .orderedSame }
    }

    /// Resolves both colors so they never match: your pick wins, your partner falls back to the next free swatch.
    public static func resolve(mine: String?, partner: String?) -> (mine: Swatch, partner: Swatch) {
        let me = swatch(mine) ?? all[0]
        if let theirs = swatch(partner), theirs != me {
            return (me, theirs)
        }
        let fallback = all.first { $0 != me && $0.hex == "#3730A3" } ?? all.first { $0 != me } ?? all[1]
        return (me, fallback)
    }
}
