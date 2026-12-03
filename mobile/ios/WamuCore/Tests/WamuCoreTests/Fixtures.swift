import Foundation
@testable import WamuCore

enum Fixture {
    static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal
    }()

    static let now: Date = date(2026, 3, 20)

    static func date(_ y: Int, _ m: Int, _ d: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: hour))!
    }

    static func daysAgo(_ days: Int) -> Date {
        now.addingTimeInterval(-Double(days) * 86_400)
    }

    static var counter = 0
    static func txn(_ merchant: String, _ amount: Double, _ date: Date, account: String = "chk", category: String = "Other") -> TransactionSnapshot {
        counter += 1
        return TransactionSnapshot(id: "t\(counter)", accountId: account, amount: amount, date: date, merchant: merchant, category: category)
    }
}
