import Foundation

public enum Money {
    /// Formats a dollar amount, e.g. 1234.5 -> "$1,234.50". Negative values get a leading minus.
    public static func format(_ value: Double, showCents: Bool = true, currencyCode: String = "USD") -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currencyCode
        formatter.locale = Locale(identifier: "en_US")
        formatter.minimumFractionDigits = showCents ? 2 : 0
        formatter.maximumFractionDigits = showCents ? 2 : 0
        return formatter.string(from: NSNumber(value: value)) ?? String(format: "$%.2f", value)
    }

    /// Formats a transaction amount from the household's point of view: income shows as "+$50.00".
    public static func formatSigned(transactionAmount amount: Double) -> String {
        amount < 0 ? "+" + format(-amount) : "-" + format(amount)
    }
}
