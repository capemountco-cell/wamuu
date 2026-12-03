import SwiftUI
import WamuCore

/// Resolves ownership and names for list rows without hitting the store per row.
struct Household {
    var accountsById: [String: BankAccount]
    var myId: String
    var myName: String
    var partnerName: String

    @MainActor
    init(accounts: [BankAccount], session: Session) {
        accountsById = Dictionary(accounts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        myId = session.myId
        myName = session.greetingName.isEmpty ? "You" : session.greetingName
        partnerName = session.partnerName ?? "Partner"
    }

    func ownership(_ txn: Txn) -> Ownership {
        accountsById[txn.accountId]?.ownership(myId: myId) ?? .joint
    }

    func color(_ ownership: Ownership) -> Color {
        switch ownership {
        case .mine: return .wamuRed
        case .partner: return .wamuPartner
        case .joint: return .wamuGold
        }
    }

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
}

struct TransactionRow: View {
    var txn: Txn
    var household: Household
    var isFlagged = false

    var body: some View {
        let owner = household.ownership(txn)
        HStack(spacing: 12) {
            CategoryIcon(category: txn.category, ownerColor: household.color(owner))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(txn.merchant)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.wamuInk)
                        .lineLimit(1)
                    if isFlagged {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(Color.wamuRed)
                            .accessibilityLabel("Flagged")
                    }
                }
                HStack(spacing: 4) {
                    Text(txn.category)
                    Text("·")
                    Text(household.label(owner))
                    if txn.pending {
                        Text("· Pending")
                    }
                }
                .font(.footnote)
                .foregroundStyle(Color.wamuMuted)
                .lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 4) {
                AmountText(amount: txn.amount, size: 16)
                HStack(spacing: 6) {
                    if txn.messageCount > 0 {
                        Label("\(txn.messageCount)", systemImage: txn.unreadCount > 0 ? "bubble.left.fill" : "bubble.left")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(txn.unreadCount > 0 ? Color.wamuRed : Color.wamuMuted)
                            .labelStyle(.titleAndIcon)
                    }
                    if txn.reviewed {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(Color.wamuGreen)
                            .accessibilityLabel("Reviewed")
                    }
                }
            }
        }
        .padding(.vertical, 6)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
