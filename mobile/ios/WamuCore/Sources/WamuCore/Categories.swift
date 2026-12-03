import Foundation

/// Maps Plaid personal-finance categories to the short labels shown in the app.
public enum Categories {
    public static let all = [
        "Groceries", "Dining", "Shopping", "Transport", "Bills & Utilities", "Subscriptions",
        "Housing", "Health", "Travel", "Entertainment", "Income", "Transfer", "Loan Payments", "Other"
    ]

    public static func fromPlaid(primary: String?, detailed: String?) -> String {
        let detail = detailed ?? ""
        switch primary ?? "" {
        case "INCOME": return "Income"
        case "TRANSFER_IN", "TRANSFER_OUT": return "Transfer"
        case "LOAN_PAYMENTS": return "Loan Payments"
        case "FOOD_AND_DRINK":
            return detail.contains("GROCERIES") ? "Groceries" : "Dining"
        case "GENERAL_MERCHANDISE": return "Shopping"
        case "TRANSPORTATION": return "Transport"
        case "TRAVEL": return "Travel"
        case "RENT_AND_UTILITIES":
            return detail.contains("RENT") ? "Housing" : "Bills & Utilities"
        case "HOME_IMPROVEMENT": return "Housing"
        case "MEDICAL", "PERSONAL_CARE": return "Health"
        case "ENTERTAINMENT":
            return detail.contains("TV_AND_MOVIES") || detail.contains("MUSIC") ? "Subscriptions" : "Entertainment"
        case "GENERAL_SERVICES":
            return detail.contains("INSURANCE") ? "Bills & Utilities" : "Other"
        case "BANK_FEES", "GOVERNMENT_AND_NON_PROFIT": return "Other"
        default: return "Other"
        }
    }

    /// SF Symbol for a category.
    public static func symbol(for category: String) -> String {
        switch category {
        case "Groceries": return "cart.fill"
        case "Dining": return "fork.knife"
        case "Shopping": return "bag.fill"
        case "Transport": return "car.fill"
        case "Bills & Utilities": return "bolt.fill"
        case "Subscriptions": return "play.rectangle.fill"
        case "Housing": return "house.fill"
        case "Health": return "heart.fill"
        case "Travel": return "airplane"
        case "Entertainment": return "ticket.fill"
        case "Income": return "arrow.down.circle.fill"
        case "Transfer": return "arrow.left.arrow.right"
        case "Loan Payments": return "building.columns.fill"
        default: return "square.grid.2x2.fill"
        }
    }
}
