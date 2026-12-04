import Foundation

/// One shared transaction as the Together ledger sees it.
public struct LedgerEntry: Equatable, Sendable {
    public var id: String
    public var amount: Double
    public var date: Date
    /// Who paid: whose account the money left. `.joint` means it came out of a joint account.
    public var payer: Ownership
    /// Share owed by the person who did not pay, 0–100. Nil means the transaction is not split.
    public var splitPercent: Int?
    public var settled: Bool

    public init(id: String, amount: Double, date: Date, payer: Ownership, splitPercent: Int?, settled: Bool = false) {
        self.id = id
        self.amount = amount
        self.date = date
        self.payer = payer
        self.splitPercent = splitPercent
        self.settled = settled
    }

    /// What this entry moves between the two of you. Positive: your partner owes you.
    public var owedToMe: Double {
        guard let percent = splitPercent, !settled, payer != .joint else { return 0 }
        let share = amount * Double(min(max(percent, 0), 100)) / 100
        return payer == .mine ? share : -share
    }

    /// The other person's share, for "50% of $96.30" labels.
    public var share: Double {
        guard let percent = splitPercent else { return 0 }
        return amount * Double(min(max(percent, 0), 100)) / 100
    }
}

/// Who owes whom, and who has been paying for shared things.
public struct SplitLedger: Equatable, Sendable {
    public var entries: [LedgerEntry]

    public init(entries: [LedgerEntry]) {
        self.entries = entries
    }

    /// Positive: your partner owes you. Negative: you owe your partner. Rounded to cents.
    public var balance: Double {
        (entries.reduce(0) { $0 + $1.owedToMe } * 100).rounded() / 100
    }

    public var unsettled: [LedgerEntry] {
        entries.filter { $0.splitPercent != nil && !$0.settled && $0.payer != .joint }
    }

    /// How much each of you paid for split things in the month containing `now`.
    public func paidThisMonth(now: Date = Date(), calendar: Calendar = Calendar(identifier: .gregorian)) -> (mine: Double, partner: Double) {
        var mine = 0.0
        var partner = 0.0
        for entry in entries where entry.splitPercent != nil && entry.amount > 0
            && calendar.isDate(entry.date, equalTo: now, toGranularity: .month) {
            switch entry.payer {
            case .mine: mine += entry.amount
            case .partner: partner += entry.amount
            case .joint: break
            }
        }
        return (mine, partner)
    }

    /// Your share of what the two of you paid this month, 0–1. 0.5 when nothing was paid.
    public func myShareOfPaying(now: Date = Date(), calendar: Calendar = Calendar(identifier: .gregorian)) -> Double {
        let paid = paidThisMonth(now: now, calendar: calendar)
        let total = paid.mine + paid.partner
        return total > 0 ? paid.mine / total : 0.5
    }
}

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
