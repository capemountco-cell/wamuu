import Foundation
import SwiftData
import SwiftUI
import WamuCore

@Model
final class Person {
    @Attribute(.unique) var id: String
    var name: String
    var isMe: Bool
    /// "#RRGGBB" picked on the profile screen; see `PersonPalette`.
    var colorHex: String?
    /// Small JPEG profile photo shown on comments and in Together.
    @Attribute(.externalStorage) var avatarData: Data?

    init(id: String, name: String, isMe: Bool, colorHex: String? = nil, avatarData: Data? = nil) {
        self.id = id
        self.name = name
        self.isMe = isMe
        self.colorHex = colorHex
        self.avatarData = avatarData
    }

    var initials: String {
        let parts = name.split(separator: " ").prefix(2)
        let letters = parts.compactMap(\.first).map(String.init).joined()
        return letters.isEmpty ? "?" : letters.uppercased()
    }
}

@Model
final class BankAccount {
    @Attribute(.unique) var id: String
    var ownerId: String
    var name: String
    var mask: String?
    var institution: String?
    var kindRaw: String
    var subtype: String?
    var currentBalance: Double
    var availableBalance: Double?
    /// Shared with your partner right now. Private accounts never reach the partner's phone.
    var isJoint: Bool
    /// The owner chose to share it; it is shared once both people turn on the joint view.
    var shareRequested: Bool = false
    var updatedAt: Date

    init(id: String, ownerId: String, name: String, mask: String?, institution: String?, kind: AccountKind, subtype: String?, currentBalance: Double, availableBalance: Double?, isJoint: Bool, updatedAt: Date = .now) {
        self.id = id
        self.ownerId = ownerId
        self.name = name
        self.mask = mask
        self.institution = institution
        self.kindRaw = kind.rawValue
        self.subtype = subtype
        self.currentBalance = currentBalance
        self.availableBalance = availableBalance
        self.isJoint = isJoint
        self.shareRequested = isJoint
        self.updatedAt = updatedAt
    }

    var kind: AccountKind { AccountKind(rawValue: kindRaw) ?? .other }

    /// The money you actually have: for cash accounts the bank's available
    /// balance (after pending charges), and credit and loan balances count as debts.
    var signedBalance: Double {
        switch kind {
        case .credit, .loan: return -currentBalance
        case .checking, .savings: return availableBalance ?? currentBalance
        default: return currentBalance
        }
    }

    /// Charges the bank has not posted yet: the gap between current and available.
    var pendingAmount: Double {
        switch kind {
        case .checking, .savings:
            guard let availableBalance else { return 0 }
            return max(currentBalance - availableBalance, 0)
        default: return 0
        }
    }

    func ownership(myId: String) -> Ownership {
        if isJoint { return .joint }
        return ownerId == myId ? .mine : .partner
    }

    func snapshot(myId: String) -> AccountSnapshot {
        AccountSnapshot(id: id, name: name, kind: kind, currentBalance: currentBalance, availableBalance: availableBalance, ownership: ownership(myId: myId))
    }
}

@Model
final class Txn {
    @Attribute(.unique) var id: String
    var accountId: String
    var amount: Double
    var date: Date
    var rawName: String
    var merchant: String
    var category: String
    var pending: Bool
    var reviewed: Bool
    var isRemoved: Bool
    var messageCount: Int
    var unreadCount: Int
    var lastMessageAt: Date?
    /// Share owed by the person who did not pay, when the two of you split this. Nil: not split.
    var splitPercent: Int?
    var settled: Bool = false

    init(id: String, accountId: String, amount: Double, date: Date, rawName: String, merchant: String, category: String, pending: Bool, reviewed: Bool = false) {
        self.id = id
        self.accountId = accountId
        self.amount = amount
        self.date = date
        self.rawName = rawName
        self.merchant = merchant
        self.category = category
        self.pending = pending
        self.reviewed = reviewed
        self.isRemoved = false
        self.messageCount = 0
        self.unreadCount = 0
        self.lastMessageAt = nil
    }

    var snapshot: TransactionSnapshot {
        TransactionSnapshot(id: id, accountId: accountId, amount: amount, date: date, merchant: merchant, category: category, pending: pending)
    }
}

@Model
final class ThreadMessage {
    @Attribute(.unique) var id: String
    var transactionId: String
    var authorId: String
    var body: String
    var createdAt: Date
    /// True while a message written offline waits to be sent to the server.
    var isPendingUpload: Bool

    init(id: String, transactionId: String, authorId: String, body: String, createdAt: Date, isPendingUpload: Bool = false) {
        self.id = id
        self.transactionId = transactionId
        self.authorId = authorId
        self.body = body
        self.createdAt = createdAt
        self.isPendingUpload = isPendingUpload
    }
}

@Model
final class StoredAlert {
    @Attribute(.unique) var id: String
    var kindRaw: String
    var title: String
    var body: String
    var transactionId: String?
    var accountId: String?
    var urgent: Bool
    var groupKey: String?
    /// Set once the server's AI model has rewritten this alert in plain words.
    var isAIWritten: Bool = false
    var createdAt: Date
    var isRead: Bool
    var isDismissed: Bool

    init(alert: SmartAlert, createdAt: Date = .now) {
        self.id = alert.id
        self.kindRaw = alert.kind.rawValue
        self.title = alert.title
        self.body = alert.body
        self.transactionId = alert.transactionId
        self.accountId = alert.accountId
        self.urgent = alert.urgent
        self.groupKey = alert.groupKey
        self.createdAt = createdAt
        self.isRead = false
        self.isDismissed = false
    }

    var kind: SmartAlertKind { SmartAlertKind(rawValue: kindRaw) ?? .unusualCharge }

    var symbol: String {
        switch kind {
        case .overdraftRisk: return "exclamationmark.triangle.fill"
        case .lowBalance: return "gauge.with.dots.needle.33percent"
        case .duplicateCharge: return "doc.on.doc.fill"
        case .unusualCharge: return "questionmark.circle.fill"
        case .newSubscription: return "sparkles"
        case .priceIncrease: return "arrow.up.right.circle.fill"
        case .upcomingBill: return "calendar.badge.clock"
        case .deposit: return "arrow.down.circle.fill"
        }
    }

    /// Good news is green; everything else uses the warning colour.
    var tint: Color { kind == .deposit ? .wamuGreen : .wamuRed }
    var tintSoft: Color { kind == .deposit ? .wamuGreenSoft : .wamuRedSoft }
}

enum WamuSchema {
    static let models: [any PersistentModel.Type] = [Person.self, BankAccount.self, Txn.self, ThreadMessage.self, StoredAlert.self]
}
