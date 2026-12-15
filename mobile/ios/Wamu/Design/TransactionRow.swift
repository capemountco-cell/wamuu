import SwiftUI
import WamuCore

/// Resolves ownership and names for list rows without hitting the store per row.
struct Household {
    var accountsById: [String: BankAccount]
    var myId: String
    var myName: String
    var partnerName: String
    var colors: PersonColors

    /// You are butter yellow, your partner sky blue: `mine`/`partner` are the text shades,
    /// the soft ones the avatar fills. Profile colour picks from older versions are ignored.
    @MainActor
    static func palette(session: Session) -> PersonColors {
        PersonColors(mine: Color(hex: 0x7A5200), mineSoft: Color(hex: 0xFFD976),
                     partner: Color(hex: 0x1E5A9C), partnerSoft: Color(hex: 0xBFE0FF))
    }

    @MainActor
    init(accounts: [BankAccount], session: Session) {
        colors = Household.palette(session: session)
        accountsById = Dictionary(accounts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        myId = session.myId
        myName = session.greetingName.isEmpty ? "You" : session.greetingName
        partnerName = session.partnerName ?? "Partner"
    }

    func ownership(_ txn: Txn) -> Ownership {
        accountsById[txn.accountId]?.ownership(myId: myId) ?? .joint
    }

    func color(_ ownership: Ownership) -> Color { colors.color(ownership) }
    func softColor(_ ownership: Ownership) -> Color { colors.soft(ownership) }

    func label(_ ownership: Ownership) -> String {
        switch ownership {
        case .mine: return myName
        case .partner: return partnerName
        case .joint: return "Joint"
        }
    }

    func accountLine(_ txn: Txn) -> String {
        guard let account = accountsById[txn.accountId] else { return "" }
        if let mask = account.mask { return "\(account.name) ••\(mask)" }
        return account.name
    }
}

/// The two people's colors (see `PersonPalette`), plus the shared color for joint accounts.
struct PersonColors {
    var mine: Color
    var mineSoft: Color
    var partner: Color
    var partnerSoft: Color

    func color(_ ownership: Ownership) -> Color {
        switch ownership {
        case .mine: return mine
        case .partner: return partner
        case .joint: return Color(hex: 0x3E9E66)
        }
    }

    func soft(_ ownership: Ownership) -> Color {
        switch ownership {
        case .mine: return mineSoft
        case .partner: return partnerSoft
        case .joint: return Color(hex: 0xA6E3BF)
        }
    }
}

enum DayFormat {
    static func header(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    static func short(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).day())
    }

    /// "Fri, Dec 11"
    static func weekdayShort(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }
}

struct TransactionRow: View {
    var txn: Txn
    var household: Household
    /// A short note from an open alert on this charge, e.g. "Charged twice?". Shown in its signal colour.
    var flag: TransactionFlag?
    var showOwner = true
    /// The account balance this transaction left behind, when the list is one account's.
    var balanceAfter: Double?

    init(txn: Txn, household: Household, isFlagged: Bool = false, flag: TransactionFlag? = nil, showOwner: Bool = true, balanceAfter: Double? = nil) {
        self.txn = txn
        self.household = household
        self.flag = flag ?? (isFlagged ? TransactionFlag(text: "Worth a look", isUrgent: false) : nil)
        self.showOwner = showOwner
        self.balanceAfter = balanceAfter
    }

    var body: some View {
        let owner = household.ownership(txn)
        let isIncome = txn.amount < 0
        HStack(spacing: 12) {
            FlatIconTile(kind: FlatIcon.kind(for: txn.category), size: 46)
            VStack(alignment: .leading, spacing: 3) {
                Text(txn.merchant)
                    .font(.system(size: 17, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color.wamuInk)
                    .lineLimit(1)
                if let flag {
                    Text(flagLine(flag, owner: owner))
                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                        .foregroundStyle(flag.isUrgent ? Color.wamuRed : Color.wamuGold)
                        .lineLimit(1)
                } else {
                    Text(subline(owner: owner))
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.wamuMuted)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text(Money.formatSigned(transactionAmount: txn.amount))
                    .font(.system(size: 17, weight: .black, design: .rounded).monospacedDigit())
                    .foregroundStyle(isIncome ? Color.wamuGreen : Color.wamuInk)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if let balanceAfter, !txn.pending {
                        Text(Money.format(balanceAfter))
                            .font(.system(size: 12, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(Color.wamuDim)
                            .accessibilityLabel("Balance after, \(Money.format(balanceAfter))")
                    }
                    if txn.messageCount > 0 {
                        Label("\(txn.messageCount)", systemImage: txn.unreadCount > 0 ? "bubble.left.fill" : "bubble.left")
                            .font(.system(size: 11, weight: .heavy, design: .rounded))
                            .foregroundStyle(txn.unreadCount > 0 ? Color.wamuBlue : Color.wamuDim)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.wamuTileSky, in: Capsule())
                            .labelStyle(.titleAndIcon)
                    }
                    if txn.reviewed {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.wamuGreenDot)
                            .accessibilityLabel("Reviewed")
                    }
                }
            }
        }
        .padding(.vertical, 8)
        .frame(minHeight: 60)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func flagLine(_ flag: TransactionFlag, owner: Ownership) -> String {
        showOwner ? "\(flag.text) · \(household.label(owner))" : flag.text
    }

    private func subline(owner: Ownership) -> String {
        var parts = [txn.category]
        if showOwner { parts.append(household.label(owner)) }
        if txn.pending { parts.append("Pending") }
        return parts.joined(separator: " · ")
    }
}

/// What an open alert says about one charge, for its row in Activity.
struct TransactionFlag: Equatable {
    var text: String
    var isUrgent: Bool

    /// The most pressing open alert for each transaction, worded for a list row.
    @MainActor
    static func index(_ alerts: [StoredAlert]) -> [String: TransactionFlag] {
        var result: [String: TransactionFlag] = [:]
        for alert in alerts {
            guard let id = alert.transactionId else { continue }
            let flag = TransactionFlag(text: rowText(alert.kind), isUrgent: alert.urgent)
            if let existing = result[id], existing.isUrgent || !flag.isUrgent { continue }
            result[id] = flag
        }
        return result
    }

    static func rowText(_ kind: SmartAlertKind) -> String {
        switch kind {
        case .duplicateCharge: return "Charged twice?"
        case .priceIncrease: return "Price went up"
        case .newSubscription: return "New subscription"
        case .unusualCharge: return "Larger than usual"
        case .deposit: return "Deposit"
        default: return "Worth a look"
        }
    }
}
