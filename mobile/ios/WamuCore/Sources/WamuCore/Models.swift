import Foundation

/// Who an account or transaction belongs to inside the couple.
public enum Ownership: String, Codable, CaseIterable, Sendable {
    case mine
    case partner
    case joint
}

public enum AccountKind: String, Codable, CaseIterable, Sendable {
    case checking
    case savings
    case credit
    case investment
    case loan
    case other

    /// Accounts whose balance can go negative through spending (overdraft risk).
    public var isSpendingCash: Bool { self == .checking }

    public static func fromPlaid(type: String, subtype: String?) -> AccountKind {
        switch type {
        case "depository":
            return subtype == "savings" || subtype == "money market" || subtype == "cd" ? .savings : .checking
        case "credit": return .credit
        case "investment", "brokerage": return .investment
        case "loan": return .loan
        default: return .other
        }
    }
}

/// A plain, platform-independent snapshot of a bank account used by the analysis engines.
public struct AccountSnapshot: Equatable, Sendable {
    public var id: String
    public var name: String
    public var kind: AccountKind
    public var currentBalance: Double
    public var availableBalance: Double?
    public var ownership: Ownership

    public init(id: String, name: String, kind: AccountKind, currentBalance: Double, availableBalance: Double? = nil, ownership: Ownership) {
        self.id = id
        self.name = name
        self.kind = kind
        self.currentBalance = currentBalance
        self.availableBalance = availableBalance
        self.ownership = ownership
    }

    /// The money that can actually be spent right now.
    public var spendable: Double { availableBalance ?? currentBalance }
}

/// A plain snapshot of a transaction. `amount` follows Plaid's convention:
/// positive values are money leaving the account, negative values are money coming in.
public struct TransactionSnapshot: Equatable, Sendable {
    public var id: String
    public var accountId: String
    public var amount: Double
    public var date: Date
    public var merchant: String
    public var category: String
    public var pending: Bool

    public init(id: String, accountId: String, amount: Double, date: Date, merchant: String, category: String, pending: Bool = false) {
        self.id = id
        self.accountId = accountId
        self.amount = amount
        self.date = date
        self.merchant = merchant
        self.category = category
        self.pending = pending
    }

    public var isOutflow: Bool { amount > 0 }
    public var isInflow: Bool { amount < 0 }
}
