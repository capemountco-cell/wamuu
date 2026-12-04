import Foundation
import SwiftData
import WamuCore

/// A realistic sample household so the app can be explored before linking a bank.
/// Dates are relative to today, so forecasts, bills and alerts always look current.
enum SampleData {
    static let myId = "demo-me"
    static let partnerId = "demo-partner"

    private struct Generator {
        var state: UInt64

        mutating func next() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(state >> 11) / Double(1 << 53)
        }

        mutating func amount(_ low: Double, _ high: Double) -> Double {
            ((low + (high - low) * next()) * 100).rounded() / 100
        }

        mutating func pick<T>(_ items: [T]) -> T {
            items[min(Int(next() * Double(items.count)), items.count - 1)]
        }
    }

    static func seed(into context: ModelContext, myName: String, partnerName: String, now: Date = .now) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now).addingTimeInterval(12 * 3600)
        func daysAgo(_ days: Int) -> Date { calendar.date(byAdding: .day, value: -days, to: today) ?? today }
        func monthsBefore(_ date: Date, _ months: Int) -> Date { calendar.date(byAdding: .month, value: -months, to: date) ?? date }

        let myFirst = myName.split(separator: " ").first.map(String.init) ?? myName
        context.insert(Person(id: myId, name: myName, isMe: true))
        context.insert(Person(id: partnerId, name: partnerName, isMe: false))

        let accounts: [BankAccount] = [
            BankAccount(id: "acc-my-chk", ownerId: myId, name: "\(myFirst)'s Checking", mask: "4421", institution: "Chase", kind: .checking, subtype: "checking", currentBalance: 2184.32, availableBalance: 2184.32, isJoint: false),
            BankAccount(id: "acc-pt-chk", ownerId: partnerId, name: "\(partnerName)'s Checking", mask: "0917", institution: "Wells Fargo", kind: .checking, subtype: "checking", currentBalance: 1642.10, availableBalance: 1642.10, isJoint: false),
            BankAccount(id: "acc-joint-chk", ownerId: myId, name: "Joint Checking", mask: "3380", institution: "Ally Bank", kind: .checking, subtype: "checking", currentBalance: 1105.40, availableBalance: 1105.40, isJoint: true),
            BankAccount(id: "acc-joint-cc", ownerId: partnerId, name: "Joint Credit Card", mask: "1009", institution: "American Express", kind: .credit, subtype: "credit card", currentBalance: 928.44, availableBalance: 9071.56, isJoint: true),
            BankAccount(id: "acc-joint-sav", ownerId: myId, name: "Home Savings", mask: "7712", institution: "Ally Bank", kind: .savings, subtype: "savings", currentBalance: 18420.00, availableBalance: 18420.00, isJoint: true),
            BankAccount(id: "acc-pt-401k", ownerId: partnerId, name: "\(partnerName)'s 401(k)", mask: "5521", institution: "Fidelity", kind: .investment, subtype: "401k", currentBalance: 42045.18, availableBalance: nil, isJoint: false),
        ]
        for account in accounts {
            context.insert(account)
        }

        var txns: [Txn] = []
        var counter = 0
        func add(_ raw: String, _ amount: Double, _ date: Date, _ account: String, _ category: String, merchant: String? = nil) {
            counter += 1
            let txn = Txn(id: "demo-txn-\(counter)", accountId: account, amount: amount, date: date, rawName: raw,
                          merchant: merchant ?? MerchantNormalizer.displayName(raw), category: category, pending: false)
            txns.append(txn)
        }

        // Recurring bills: (descriptor, merchant, amount, days since last charge, account, category, months of history)
        let monthly: [(String, String, Double, Int, String, String, Int)] = [
            ("OAKWOOD PROPERTY MGMT RENT", "Oakwood Rent", 1850, 28, "acc-joint-chk", "Housing", 4),
            ("NETFLIX.COM", "Netflix", 15.49, 10, "acc-joint-cc", "Subscriptions", 4),
            ("PELOTON* MEMBERSHIP", "Peloton", 44.00, 25, "acc-pt-chk", "Subscriptions", 4),
            ("APPLE.COM/BILL ICLOUD", "iCloud+", 2.99, 15, "acc-my-chk", "Subscriptions", 4),
            ("VERIZON WIRELESS PMT", "Verizon", 85.00, 12, "acc-pt-chk", "Bills & Utilities", 4),
            ("COMCAST XFINITY", "Xfinity Internet", 79.99, 8, "acc-joint-chk", "Bills & Utilities", 4),
        ]
        for bill in monthly {
            let last = daysAgo(bill.3)
            for month in 0..<bill.6 {
                add(bill.0, bill.2, monthsBefore(last, month), bill.4, bill.5, merchant: bill.1)
            }
        }
        // Spotify raised its price on the latest charge.
        let spotifyLast = daysAgo(5)
        add("SPOTIFY USA", 11.99, spotifyLast, "acc-my-chk", "Subscriptions", merchant: "Spotify")
        for month in 1...3 { add("SPOTIFY USA", 10.99, monthsBefore(spotifyLast, month), "acc-my-chk", "Subscriptions", merchant: "Spotify") }
        // A brand-new subscription (second charge only).
        add("DISNEY PLUS", 13.99, monthsBefore(daysAgo(3), 1), "acc-joint-cc", "Subscriptions", merchant: "Disney+")
        add("DISNEY PLUS", 13.99, daysAgo(3), "acc-joint-cc", "Subscriptions", merchant: "Disney+")
        // Electricity varies month to month.
        let power: [Double] = [118.40, 104.75, 96.20, 109.90]
        for (index, amount) in power.enumerated() {
            add("PGANDE WEB ONLINE", amount, monthsBefore(daysAgo(20), index), "acc-joint-chk", "Bills & Utilities", merchant: "PG&E")
        }

        // Income and transfers.
        for period in 0..<9 { add("ACME CORP PAYROLL", -2450, daysAgo(4 + period * 14), "acc-my-chk", "Income", merchant: "Acme Corp Payroll") }
        for month in 0..<4 { add("NORTHWIND HEALTH PAYROLL", -3100, monthsBefore(daysAgo(18), month), "acc-pt-chk", "Income", merchant: "Northwind Health Payroll") }
        for month in 0..<4 {
            add("TRANSFER FROM \(myFirst.uppercased())", -1000, monthsBefore(daysAgo(26), month), "acc-joint-chk", "Transfer", merchant: "Transfer from \(myFirst)")
            add("TRANSFER TO JOINT", 1000, monthsBefore(daysAgo(26), month), "acc-my-chk", "Transfer", merchant: "Transfer to Joint")
            add("TRANSFER FROM \(partnerName.uppercased())", -1100, monthsBefore(daysAgo(26), month), "acc-joint-chk", "Transfer", merchant: "Transfer from \(partnerName)")
            add("TRANSFER TO JOINT", 1100, monthsBefore(daysAgo(26), month), "acc-pt-chk", "Transfer", merchant: "Transfer to Joint")
        }

        // Everyday spending.
        var rng = Generator(state: 0x5741_4D55)
        for day in 1...110 {
            let date = daysAgo(day)
            if day % 7 == 2 {
                add(rng.pick(["WHOLEFDS MKT 10234", "TRADER JOE S #552"]), rng.amount(64, 158), date, rng.pick(["acc-joint-cc", "acc-joint-cc", "acc-my-chk"]), "Groceries")
            }
            if day % 7 == 4 {
                add("SHELL OIL 57442", rng.amount(41, 52), date, "acc-pt-chk", "Transport", merchant: "Shell")
            }
            if rng.next() < 0.55 {
                let place = rng.pick([("CHIPOTLE 1123", 11.0, 32.0), ("SWEETGREEN SOMA", 14.0, 29.0), ("BLUE BOTTLE COFFEE", 5.5, 12.0), ("TACOS EL GORDO", 18.0, 46.0), ("NOPA RESTAURANT", 68.0, 140.0)])
                add(place.0, rng.amount(place.1, place.2), date, rng.pick(["acc-my-chk", "acc-pt-chk", "acc-joint-cc"]), "Dining")
            }
            if rng.next() < 0.22 {
                add(rng.pick(["UBER *TRIP", "LYFT *RIDE"]), rng.amount(9, 31), date, rng.pick(["acc-my-chk", "acc-pt-chk"]), "Transport")
            }
            if rng.next() < 0.18 {
                add(rng.pick(["TARGET 00023", "AMZN Mktp US*2K3", "UNIQLO SF"]), rng.amount(16, 118), date, rng.pick(["acc-joint-cc", "acc-my-chk", "acc-pt-chk"]), "Shopping")
            }
            if day % 19 == 0 {
                add("AMC THEATRES", rng.amount(28, 44), date, "acc-joint-cc", "Entertainment")
            }
        }

        // Things the smart alerts should catch.
        // Two identical coffee charges minutes apart, earlier in the day than any everyday purchase.
        add("SQ *BLUE BOTTLE COFFEE", 6.75, daysAgo(1).addingTimeInterval(-3 * 3600), "acc-my-chk", "Dining", merchant: "Blue Bottle Coffee")
        add("SQ *BLUE BOTTLE COFFEE", 6.75, daysAgo(1).addingTimeInterval(-3 * 3600 + 300), "acc-my-chk", "Dining", merchant: "Blue Bottle Coffee")
        add("SHELL OIL 57442", 182.40, daysAgo(2), "acc-pt-chk", "Transport", merchant: "Shell")
        add("BESTBUY 00012345", 649.99, daysAgo(6), "acc-joint-cc", "Shopping", merchant: "Best Buy")
        add("AMAZON REFUND RETURNED TV", -562.85, daysAgo(2), "acc-joint-cc", "Shopping", merchant: "Amazon Refund")

        // Shared costs paid from personal accounts, split with the other person (the Together ledger).
        // Anything older than about a month was settled up already.
        let personal: Set<String> = ["acc-my-chk", "acc-pt-chk"]
        for txn in txns where personal.contains(txn.accountId) && txn.amount > 0 && txn.date >= daysAgo(60) {
            let sharedMeal = txn.category == "Dining" && txn.amount >= 40
            let sharedBill = txn.merchant == "Verizon" || txn.category == "Groceries" || txn.category == "Entertainment"
            if sharedMeal || sharedBill {
                txn.splitPercent = txn.category == "Groceries" ? 60 : 50
                txn.settled = txn.date < daysAgo(30)
            }
        }
        if let coffee = txns.last(where: { $0.merchant == "Blue Bottle Coffee" && abs($0.amount - 6.75) < 0.01 }) {
            coffee.splitPercent = 50
        }

        for txn in txns {
            txn.reviewed = txn.date < daysAgo(14)
            context.insert(txn)
        }

        // A few conversations.
        func thread(_ merchant: String, amount: Double, _ lines: [(String, String, Int)], unread: Int = 0) {
            guard let txn = txns.last(where: { $0.merchant == merchant && abs($0.amount - amount) < 0.01 }) else { return }
            for (index, line) in lines.enumerated() {
                let created = Date(timeIntervalSinceNow: -Double(line.2) * 60)
                context.insert(ThreadMessage(id: "demo-msg-\(txn.id)-\(index)", transactionId: txn.id, authorId: line.0, body: line.1, createdAt: created))
                txn.lastMessageAt = created
            }
            txn.messageCount = lines.count
            txn.unreadCount = unread
        }
        thread("Best Buy", amount: 649.99, [
            (partnerId, "Was this the new monitor?", 60 * 50),
            (myId, "Yes, for the home office. The TV went back, so the refund should land soon.", 60 * 49),
            (partnerId, "Perfect, thanks for returning it 🙌", 60 * 48),
        ])
        thread("Blue Bottle Coffee", amount: 6.75, [
            (partnerId, "Looks like Blue Bottle charged you twice this morning?", 35),
        ], unread: 1)
        thread("Disney+", amount: 13.99, [
            (myId, "Do we still need this? We barely watch it.", 60 * 20),
            (partnerId, "Let's cancel after the finale 😅", 60 * 19),
        ])
    }
}
