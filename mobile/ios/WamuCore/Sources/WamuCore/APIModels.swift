import Foundation

// Wire formats for the WAMU server. Keys are camelCase JSON.

public struct RegisterRequest: Codable, Sendable {
    public var name: String
    public init(name: String) { self.name = name }
}

public struct RegisterResponse: Codable, Sendable, Equatable {
    public var memberId: String
    public var token: String
}

public struct MemberDTO: Codable, Sendable, Equatable {
    public var id: String
    public var name: String
    /// The person's color as "#RRGGBB", if they picked one.
    public var color: String?
    /// Base64 JPEG profile photo, kept small (256 px).
    public var avatar: String?
    /// True once this person turned on the joint view. Missing from older servers: treat as off.
    public var sharingEnabled: Bool?

    public init(id: String, name: String, color: String? = nil, avatar: String? = nil, sharingEnabled: Bool? = nil) {
        self.id = id
        self.name = name
        self.color = color
        self.avatar = avatar
        self.sharingEnabled = sharingEnabled
    }
}

public struct ProfileRequest: Codable, Sendable {
    public var color: String?
    public var avatar: String?
    /// True to remove the photo.
    public var clearAvatar: Bool

    public init(color: String? = nil, avatar: String? = nil, clearAvatar: Bool = false) {
        self.color = color
        self.avatar = avatar
        self.clearAvatar = clearAvatar
    }
}

public struct SplitRequest: Codable, Sendable {
    public var transactionId: String
    /// Share owed by the person who did not pay, 1–100. Nil stops sharing the transaction.
    public var percent: Int?

    public init(transactionId: String, percent: Int?) {
        self.transactionId = transactionId
        self.percent = percent
    }
}

public struct HouseholdDTO: Codable, Sendable, Equatable {
    public var id: String
    public var inviteCode: String
    public var members: [MemberDTO]

    public init(id: String, inviteCode: String, members: [MemberDTO]) {
        self.id = id
        self.inviteCode = inviteCode
        self.members = members
    }
}

public struct JoinRequest: Codable, Sendable {
    public var code: String
    public init(code: String) { self.code = code }
}

public struct LinkTokenResponse: Codable, Sendable {
    public var linkToken: String
}

public struct ExchangeRequest: Codable, Sendable {
    public var publicToken: String
    public init(publicToken: String) { self.publicToken = publicToken }
}

public struct AccountDTO: Codable, Sendable, Equatable {
    public var id: String
    public var ownerMemberId: String
    public var name: String
    public var mask: String?
    public var institution: String?
    public var type: String
    public var subtype: String?
    public var currentBalance: Double?
    public var availableBalance: Double?
    /// Shared with the partner right now: the owner shared it and both people turned on the joint view.
    public var isJoint: Bool
    /// The owner chose to share this account; it reaches the partner once both turn on the joint view.
    public var shareRequested: Bool?

    public init(id: String, ownerMemberId: String, name: String, mask: String? = nil, institution: String? = nil, type: String, subtype: String? = nil, currentBalance: Double? = nil, availableBalance: Double? = nil, isJoint: Bool, shareRequested: Bool? = nil) {
        self.shareRequested = shareRequested
        self.id = id
        self.ownerMemberId = ownerMemberId
        self.name = name
        self.mask = mask
        self.institution = institution
        self.type = type
        self.subtype = subtype
        self.currentBalance = currentBalance
        self.availableBalance = availableBalance
        self.isJoint = isJoint
    }
}

public struct TransactionDTO: Codable, Sendable, Equatable {
    public var id: String
    public var accountId: String
    public var amount: Double
    /// Calendar day in yyyy-MM-dd form.
    public var date: String
    public var name: String
    public var merchantName: String?
    public var categoryPrimary: String?
    public var categoryDetailed: String?
    public var pending: Bool
    public var reviewed: Bool
    public var removed: Bool
    /// Share owed by the person who did not pay, when the couple splits this transaction.
    public var splitPercent: Int?
    public var settled: Bool?

    public init(id: String, accountId: String, amount: Double, date: String, name: String, merchantName: String? = nil, categoryPrimary: String? = nil, categoryDetailed: String? = nil, pending: Bool, reviewed: Bool, removed: Bool, splitPercent: Int? = nil, settled: Bool? = nil) {
        self.splitPercent = splitPercent
        self.settled = settled
        self.id = id
        self.accountId = accountId
        self.amount = amount
        self.date = date
        self.name = name
        self.merchantName = merchantName
        self.categoryPrimary = categoryPrimary
        self.categoryDetailed = categoryDetailed
        self.pending = pending
        self.reviewed = reviewed
        self.removed = removed
    }
}

public struct MessageDTO: Codable, Sendable, Equatable {
    public var id: String
    public var transactionId: String
    public var memberId: String
    public var body: String
    /// ISO-8601 timestamp.
    public var createdAt: String

    public init(id: String, transactionId: String, memberId: String, body: String, createdAt: String) {
        self.id = id
        self.transactionId = transactionId
        self.memberId = memberId
        self.body = body
        self.createdAt = createdAt
    }
}

public struct FeedDTO: Codable, Sendable {
    public var household: HouseholdDTO?
    public var accounts: [AccountDTO]
    public var transactions: [TransactionDTO]
    public var messages: [MessageDTO]
    public var serverTime: String
    /// Banks that could not be refreshed on this sync, e.g. "Bank of America: login required".
    public var errors: [String]?

    public init(household: HouseholdDTO? = nil, accounts: [AccountDTO], transactions: [TransactionDTO], messages: [MessageDTO], serverTime: String) {
        self.household = household
        self.accounts = accounts
        self.transactions = transactions
        self.messages = messages
        self.serverTime = serverTime
    }
}

public struct PostMessageRequest: Codable, Sendable {
    public var transactionId: String
    public var body: String
    public init(transactionId: String, body: String) {
        self.transactionId = transactionId
        self.body = body
    }
}

public struct ReviewRequest: Codable, Sendable {
    public var transactionId: String
    public var reviewed: Bool
    public init(transactionId: String, reviewed: Bool) {
        self.transactionId = transactionId
        self.reviewed = reviewed
    }
}

public struct SharingRequest: Codable, Sendable {
    public var enabled: Bool
    public init(enabled: Bool) { self.enabled = enabled }
}

/// Which pushes the server sends this person. Smart alerts stay on the phone.
public struct PushPrefsDTO: Codable, Sendable, Equatable {
    public var myActivity: Bool
    public var partnerActivity: Bool
    public var messages: Bool
    /// Cash App, Zelle and moves between accounts, alongside other activity.
    public var transfers: Bool

    public init(myActivity: Bool, partnerActivity: Bool, messages: Bool, transfers: Bool = true) {
        self.myActivity = myActivity
        self.partnerActivity = partnerActivity
        self.messages = messages
        self.transfers = transfers
    }
}

public struct PushRegisterRequest: Codable, Sendable {
    /// The phone's Apple push token as hex.
    public var token: String
    public var prefs: PushPrefsDTO

    public init(token: String, prefs: PushPrefsDTO) {
        self.token = token
        self.prefs = prefs
    }
}

public struct PushRegisterResponse: Codable, Sendable {
    /// True when the server will send this phone's activity and note pushes itself.
    public var pushEnabled: Bool
}

public struct OwnershipRequest: Codable, Sendable {
    public var accountId: String
    public var isJoint: Bool
    public init(accountId: String, isJoint: Bool) {
        self.accountId = accountId
        self.isJoint = isJoint
    }
}

public struct APIErrorBody: Codable, Sendable {
    public var error: String
}

public enum WireDates {
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone.current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// Parses a "yyyy-MM-dd" day as noon local time so it never shifts across midnight.
    public static func day(_ string: String) -> Date? {
        guard let date = dayFormatter.date(from: string) else { return nil }
        return date.addingTimeInterval(12 * 3600)
    }

    public static func dayString(_ date: Date) -> String { dayFormatter.string(from: date) }

    public static func timestamp(_ raw: String) -> Date? {
        let string = normalizeFraction(raw)
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFraction.date(from: string) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: string)
    }

    /// Postgres returns microseconds ("10:15:30.356981+00:00"); trim fractions to milliseconds for ISO8601DateFormatter.
    static func normalizeFraction(_ string: String) -> String {
        guard let dot = string.firstIndex(of: "."), let tzStart = string[dot...].firstIndex(where: { $0 == "Z" || $0 == "+" || $0 == "-" }) else {
            return string
        }
        let digits = string[string.index(after: dot)..<tzStart]
        let trimmed = String(digits.prefix(3)).padding(toLength: 3, withPad: "0", startingAt: 0)
        return String(string[..<dot]) + "." + trimmed + String(string[tzStart...])
    }
}
