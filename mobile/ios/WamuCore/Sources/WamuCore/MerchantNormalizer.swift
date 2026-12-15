import Foundation

/// Turns raw bank descriptors such as "UBER 072515 SF**POOL**" into a stable, readable merchant name.
public enum MerchantNormalizer {
    private static let noiseWords: Set<String> = [
        "pos", "debit", "purchase", "card", "visa", "ach", "payment", "pmt", "recurring",
        "online", "web", "www", "inc", "llc", "co", "corp", "sq", "tst", "pp", "paypal", "checkcard"
    ]

    private static let knownBrands: [String: String] = [
        "amzn": "Amazon", "amazon": "Amazon", "netflix": "Netflix", "spotify": "Spotify",
        "uber": "Uber", "lyft": "Lyft", "starbucks": "Starbucks", "apple": "Apple",
        "hulu": "Hulu", "disney": "Disney+", "peloton": "Peloton", "doordash": "DoorDash",
        "wholefds": "Whole Foods", "whole": "Whole Foods", "target": "Target", "walmart": "Walmart",
        "costco": "Costco", "chipotle": "Chipotle", "shell": "Shell", "chevron": "Chevron",
        "comcast": "Comcast", "verizon": "Verizon", "att": "AT&T", "tmobile": "T-Mobile",
        "google": "Google", "youtube": "YouTube", "adobe": "Adobe", "dropbox": "Dropbox",
        "venmo": "Venmo", "audible": "Audible", "hbo": "Max", "planet": "Planet Fitness"
    ]

    /// A display name for the merchant.
    public static func displayName(_ raw: String) -> String {
        if let person = cashAppPerson(raw) {
            return person.isEmpty ? "Cash App" : "Cash App · \(person)"
        }
        let tokens = tokenize(raw)
        guard let first = tokens.first else {
            return raw.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let brand = knownBrands[first] {
            return brand
        }
        return tokens.prefix(3).map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    /// The person in a Cash App descriptor such as "PMNT RCVD 12/15 CASH APP*NICHOLAS SHER":
    /// "Nicholas Sher". Empty when Cash App names no one; nil when this is not Cash App.
    static func cashAppPerson(_ raw: String) -> String? {
        // Banks sometimes repeat the descriptor; the last copy is the complete one.
        guard let marker = raw.range(of: "cash app*", options: [.caseInsensitive, .backwards]) else { return nil }
        let words = raw[marker.upperBound...]
            .split(whereSeparator: { !$0.isLetter })
            .prefix(2)
            .map { $0.prefix(1).uppercased() + $0.dropFirst().lowercased() }
        return words.joined(separator: " ")
    }

    /// A lowercase key used to group transactions from the same merchant.
    public static func key(_ raw: String) -> String {
        displayName(raw).lowercased()
    }

    static func tokenize(_ raw: String) -> [String] {
        let lowered = raw.lowercased()
        var cleaned = ""
        for scalar in lowered.unicodeScalars {
            if CharacterSet.letters.contains(scalar) {
                cleaned.unicodeScalars.append(scalar)
            } else if scalar == "&" {
                continue
            } else {
                cleaned.append(" ")
            }
        }
        return cleaned
            .split(separator: " ")
            .map(String.init)
            .filter { $0.count > 1 && !noiseWords.contains($0) }
    }
}
