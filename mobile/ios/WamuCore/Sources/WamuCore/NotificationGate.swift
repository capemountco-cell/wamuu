import Foundation

/// Decides which new alerts are worth a push notification.
///
/// When a bank is first linked, months of history arrive at once and every past charge would
/// look new. Only things that happen after an account was linked may notify: a charge or deposit
/// dated after the day the account first appeared, and recent. Forecasts wait until the account
/// has been watched long enough for the forecast to be trustworthy. Everything still shows in the app.
public struct NotificationGate: Sendable {
    /// When each account first appeared on this phone.
    public var accountsFirstSeen: [String: Date]
    /// Charges older than this are history, not news.
    public var freshness: TimeInterval
    /// How long an account is watched before its forecasts may notify.
    public var forecastWarmup: TimeInterval
    /// Most notifications sent for one sync; the rest are summed up in one.
    public var maxPerSync: Int
    public var calendar: Calendar

    public init(accountsFirstSeen: [String: Date], freshness: TimeInterval = 3 * 86_400, forecastWarmup: TimeInterval = 12 * 3600,
                maxPerSync: Int = 3, calendar: Calendar = Calendar(identifier: .gregorian)) {
        self.accountsFirstSeen = accountsFirstSeen
        self.freshness = freshness
        self.forecastWarmup = forecastWarmup
        self.maxPerSync = maxPerSync
        self.calendar = calendar
    }

    public func allows(_ alert: SmartAlert, now: Date = Date()) -> Bool {
        guard let accountId = alert.accountId, let firstSeen = accountsFirstSeen[accountId] else { return false }
        if alert.isForecast {
            return now.timeIntervalSince(firstSeen) >= forecastWarmup
        }
        guard let eventDate = alert.eventDate else { return false }
        let linkDay = calendar.startOfDay(for: firstSeen)
        guard let firstNewDay = calendar.date(byAdding: .day, value: 1, to: linkDay) else { return false }
        return eventDate >= firstNewDay && now.timeIntervalSince(eventDate) <= freshness
    }

    /// Splits allowed alerts into ones to send now and how many were held back.
    public func select(_ alerts: [SmartAlert], now: Date = Date()) -> (send: [SmartAlert], heldBack: Int) {
        let allowed = alerts.filter { allows($0, now: now) }.sorted { lhs, rhs in
            if lhs.urgent != rhs.urgent { return lhs.urgent }
            return lhs.kind.priority < rhs.kind.priority
        }
        let send = Array(allowed.prefix(maxPerSync))
        return (send, allowed.count - send.count)
    }
}
