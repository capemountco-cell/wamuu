import Foundation
import Security

enum AppMode: String {
    case onboarding
    case demo
    case live
}

/// Device credentials and preferences. The server token lives in the Keychain; nothing secret is bundled in the app.
@MainActor
@Observable
final class Session {
    private let defaults: UserDefaults

    var mode: AppMode { didSet { defaults.set(mode.rawValue, forKey: Keys.mode) } }
    var myId: String { didSet { defaults.set(myId, forKey: Keys.myId) } }
    var myName: String { didSet { defaults.set(myName, forKey: Keys.myName) } }
    var partnerName: String? { didSet { defaults.set(partnerName, forKey: Keys.partnerName) } }
    var inviteCode: String? { didSet { defaults.set(inviteCode, forKey: Keys.inviteCode) } }
    var hasHousehold: Bool { didSet { defaults.set(hasHousehold, forKey: Keys.hasHousehold) } }
    var serverURL: String { didSet { defaults.set(serverURL, forKey: Keys.serverURL) } }
    var lastSyncAt: Date? { didSet { defaults.set(lastSyncAt, forKey: Keys.lastSync) } }
    var syncCursor: String? { didSet { defaults.set(syncCursor, forKey: Keys.cursor) } }
    var lowBalanceThreshold: Double { didSet { defaults.set(lowBalanceThreshold, forKey: Keys.lowBalance) } }
    var notifyAlerts: Bool { didSet { defaults.set(notifyAlerts, forKey: Keys.notifyAlerts) } }
    var notifyMessages: Bool { didSet { defaults.set(notifyMessages, forKey: Keys.notifyMessages) } }
    /// Each person's color, mirrored from the household so every screen can read it cheaply.
    var myColorHex: String? { didSet { defaults.set(myColorHex, forKey: Keys.myColor) } }
    var partnerColorHex: String? { didSet { defaults.set(partnerColorHex, forKey: Keys.partnerColor) } }
    var notifyDeposits: Bool { didSet { defaults.set(notifyDeposits, forKey: Keys.notifyDeposits) } }
    var depositMinimum: Double { didSet { defaults.set(depositMinimum, forKey: Keys.depositMinimum) } }
    /// Joint view with your partner. Off by default: WAMU is a private banking app until you turn it on.
    var jointEnabled: Bool { didSet { defaults.set(jointEnabled, forKey: Keys.jointEnabled) } }
    /// Splitting charges and tracking who owes whom. Off by default: shared money is simply joint.
    var splittingEnabled: Bool { didSet { defaults.set(splittingEnabled, forKey: Keys.splittingEnabled) } }
    /// A push each time I spend or get paid.
    var notifyMyActivity: Bool { didSet { defaults.set(notifyMyActivity, forKey: Keys.notifyMyActivity) } }
    /// A push each time my partner spends or gets paid on an account I can see.
    var notifyPartnerActivity: Bool { didSet { defaults.set(notifyPartnerActivity, forKey: Keys.notifyPartnerActivity) } }
    /// This phone's APNs device token, once the WAMU server has stored it.
    var apnsToken: String? { didSet { defaults.set(apnsToken, forKey: Keys.apnsToken) } }
    /// The server has Apple push keys, so a stored APNs token really receives notifications.
    var apnsServerReady: Bool { didSet { defaults.set(apnsServerReady, forKey: Keys.apnsServerReady) } }
    /// The private ntfy topic the server sends to, when alerts through the ntfy app are on.
    var ntfyTopic: String? { didSet { defaults.set(ntfyTopic, forKey: Keys.ntfyTopic) } }
    var ntfyServer: String? { didSet { defaults.set(ntfyServer, forKey: Keys.ntfyServer) } }
    /// The server delivers activity and notes itself (even with the app closed), so the phone
    /// must not post its own copies of them.
    var serverDeliversAlerts: Bool { (apnsToken != nil && apnsServerReady) || ntfyTopic != nil }
    /// When each bank account first appeared on this phone. History from before then never notifies.
    var accountsFirstSeen: [String: Date] {
        didSet { defaults.set(accountsFirstSeen.mapValues(\.timeIntervalSince1970), forKey: Keys.accountsFirstSeen) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        mode = AppMode(rawValue: defaults.string(forKey: Keys.mode) ?? "") ?? .onboarding
        myId = defaults.string(forKey: Keys.myId) ?? ""
        myName = defaults.string(forKey: Keys.myName) ?? ""
        partnerName = defaults.string(forKey: Keys.partnerName)
        inviteCode = defaults.string(forKey: Keys.inviteCode)
        hasHousehold = defaults.bool(forKey: Keys.hasHousehold)
        serverURL = defaults.string(forKey: Keys.serverURL) ?? Session.bundledServerURL
        lastSyncAt = defaults.object(forKey: Keys.lastSync) as? Date
        syncCursor = defaults.string(forKey: Keys.cursor)
        lowBalanceThreshold = defaults.object(forKey: Keys.lowBalance) as? Double ?? 100
        notifyAlerts = defaults.object(forKey: Keys.notifyAlerts) as? Bool ?? true
        notifyMessages = defaults.object(forKey: Keys.notifyMessages) as? Bool ?? true
        myColorHex = defaults.string(forKey: Keys.myColor)
        partnerColorHex = defaults.string(forKey: Keys.partnerColor)
        notifyDeposits = defaults.object(forKey: Keys.notifyDeposits) as? Bool ?? true
        depositMinimum = defaults.object(forKey: Keys.depositMinimum) as? Double ?? 0
        jointEnabled = defaults.bool(forKey: Keys.jointEnabled)
        splittingEnabled = defaults.bool(forKey: Keys.splittingEnabled)
        notifyMyActivity = defaults.object(forKey: Keys.notifyMyActivity) as? Bool ?? true
        notifyPartnerActivity = defaults.object(forKey: Keys.notifyPartnerActivity) as? Bool ?? true
        apnsToken = defaults.string(forKey: Keys.apnsToken)
        apnsServerReady = defaults.bool(forKey: Keys.apnsServerReady)
        ntfyTopic = defaults.string(forKey: Keys.ntfyTopic)
        ntfyServer = defaults.string(forKey: Keys.ntfyServer)
        let seen = defaults.dictionary(forKey: Keys.accountsFirstSeen) as? [String: Double] ?? [:]
        accountsFirstSeen = seen.mapValues { Date(timeIntervalSince1970: $0) }
    }

    static var bundledServerURL: String {
        Bundle.main.object(forInfoDictionaryKey: "WamuServerURL") as? String ?? ""
    }

    var token: String? {
        get { Keychain.read(account: "wamu.token") }
        set {
            if let newValue {
                Keychain.write(newValue, account: "wamu.token")
            } else {
                Keychain.delete(account: "wamu.token")
            }
        }
    }

    var greetingName: String { myName.split(separator: " ").first.map(String.init) ?? myName }

    func reset() {
        token = nil
        for key in [Keys.mode, Keys.myId, Keys.myName, Keys.partnerName, Keys.inviteCode, Keys.hasHousehold, Keys.lastSync, Keys.cursor, Keys.myColor, Keys.partnerColor, Keys.accountsFirstSeen, Keys.jointEnabled,
                    Keys.apnsToken, Keys.apnsServerReady, Keys.ntfyTopic, Keys.ntfyServer] {
            defaults.removeObject(forKey: key)
        }
        mode = .onboarding
        myId = ""
        myName = ""
        partnerName = nil
        inviteCode = nil
        hasHousehold = false
        lastSyncAt = nil
        syncCursor = nil
        myColorHex = nil
        partnerColorHex = nil
        accountsFirstSeen = [:]
        jointEnabled = false
        apnsToken = nil
        apnsServerReady = false
        ntfyTopic = nil
        ntfyServer = nil
    }

    private enum Keys {
        static let mode = "wamu.mode"
        static let myId = "wamu.myId"
        static let myName = "wamu.myName"
        static let partnerName = "wamu.partnerName"
        static let inviteCode = "wamu.inviteCode"
        static let hasHousehold = "wamu.hasHousehold"
        static let serverURL = "wamu.serverURL"
        static let lastSync = "wamu.lastSync"
        static let cursor = "wamu.cursor"
        static let lowBalance = "wamu.lowBalance"
        static let notifyAlerts = "wamu.notifyAlerts"
        static let notifyMessages = "wamu.notifyMessages"
        static let notifyDeposits = "wamu.notifyDeposits"
        static let myColor = "wamu.myColor"
        static let partnerColor = "wamu.partnerColor"
        static let depositMinimum = "wamu.depositMinimum"
        static let accountsFirstSeen = "wamu.accountsFirstSeen"
        static let jointEnabled = "wamu.jointEnabled"
        static let splittingEnabled = "wamu.splittingEnabled"
        static let notifyMyActivity = "wamu.notifyMyActivity"
        static let notifyPartnerActivity = "wamu.notifyPartnerActivity"
        static let apnsToken = "wamu.apnsToken"
        static let apnsServerReady = "wamu.apnsServerReady"
        static let ntfyTopic = "wamu.ntfyTopic"
        static let ntfyServer = "wamu.ntfyServer"
    }
}

enum Keychain {
    private static let service = "com.wamu.app"

    static func write(_ value: String, account: String) {
        delete(account: account)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
            kSecValueData as String: Data(value.utf8),
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    static func read(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
