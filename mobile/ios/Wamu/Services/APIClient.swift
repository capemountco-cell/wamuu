import Foundation
import WamuCore

struct APIError: LocalizedError {
    var message: String
    var status: Int

    var errorDescription: String? { message }
}

/// Talks to the WAMU server. Every call carries only the device token; Plaid secrets never reach the phone.
struct APIClient {
    var baseURL: String
    var token: String?
    var session: URLSession = .shared

    private var decoder: JSONDecoder { JSONDecoder() }
    private var encoder: JSONEncoder { JSONEncoder() }

    func register(name: String) async throws -> RegisterResponse {
        try await send("POST", "/register", body: RegisterRequest(name: name))
    }

    func createHousehold() async throws -> HouseholdDTO {
        try await send("POST", "/household", body: EmptyBody())
    }

    func joinHousehold(code: String) async throws -> HouseholdDTO {
        try await send("POST", "/household/join", body: JoinRequest(code: code))
    }

    func linkToken() async throws -> String {
        let response: LinkTokenResponse = try await send("POST", "/plaid/link-token", body: EmptyBody())
        return response.linkToken
    }

    func exchange(publicToken: String) async throws -> FeedDTO {
        try await send("POST", "/plaid/exchange", body: ExchangeRequest(publicToken: publicToken))
    }

    /// live: ask the banks for balances right now instead of the ones Plaid last stored.
    func sync(since: String?, live: Bool = false) async throws -> FeedDTO {
        try await send("POST", "/sync", body: SyncRequest(since: since, live: live))
    }

    func feed(since: String?) async throws -> FeedDTO {
        var path = "/feed"
        if let since, let encoded = since.addingPercentEncoding(withAllowedCharacters: .alphanumerics) {
            path += "?since=\(encoded)"
        }
        return try await send("GET", path, body: Optional<EmptyBody>.none)
    }

    func post(message: String, transactionId: String) async throws -> MessageDTO {
        try await send("POST", "/messages", body: PostMessageRequest(transactionId: transactionId, body: message))
    }

    func setReviewed(_ reviewed: Bool, transactionId: String) async throws {
        let _: OKResponse = try await send("POST", "/review", body: ReviewRequest(transactionId: transactionId, reviewed: reviewed))
    }

    func setJoint(_ isJoint: Bool, accountId: String) async throws {
        let _: OKResponse = try await send("POST", "/accounts/ownership", body: OwnershipRequest(accountId: accountId, isJoint: isJoint))
    }

    /// Turns the joint view on or off for this person and returns the household.
    func setSharing(_ enabled: Bool) async throws -> HouseholdDTO {
        try await send("POST", "/sharing", body: SharingRequest(enabled: enabled))
    }

    /// Asks the server to put a balance forecast into plain words. The server holds the OpenAI key.
    func forecastInsight(_ brief: ForecastBriefRequest) async throws -> ForecastInsightDTO {
        try await send("POST", "/insights/forecast", body: brief, timeout: 15)
    }

    func setSplit(_ percent: Int?, transactionId: String) async throws {
        let _: OKResponse = try await send("POST", "/split", body: SplitRequest(transactionId: transactionId, percent: percent))
    }

    func settleUp() async throws {
        let _: OKResponse = try await send("POST", "/settle", body: EmptyBody())
    }

    /// Returns the updated household, or nil before the person has joined one.
    func updateProfile(_ request: ProfileRequest) async throws -> HouseholdDTO? {
        let reply: ProfileReply = try await send("POST", "/profile", body: request)
        return reply.household
    }

    // MARK: Notifications sent by the server

    func pushStatus() async throws -> PushStatusDTO {
        try await send("GET", "/push", body: Optional<EmptyBody>.none, timeout: 20)
    }

    func registerAPNs(token: String, prefs: PushPrefsDTO) async throws {
        let _: OKResponse = try await send("POST", "/push/apns", body: APNsRequest(token: token, prefs: prefs), timeout: 20)
    }

    /// Turns ntfy delivery on (returns this person's private topic) or off (returns nil).
    func setNtfy(_ enabled: Bool, prefs: PushPrefsDTO) async throws -> NtfyDTO? {
        let reply: NtfyReply = try await send("POST", "/push/ntfy", body: NtfyRequest(enabled: enabled, prefs: prefs), timeout: 20)
        return reply.ntfy
    }

    func setPushPrefs(_ prefs: PushPrefsDTO) async throws {
        let _: OKResponse = try await send("POST", "/push/prefs", body: PushPrefsRequest(prefs: prefs), timeout: 20)
    }

    func testPush() async throws -> [PushTestResult] {
        let reply: PushTestReply = try await send("POST", "/push/test", body: EmptyBody(), timeout: 30)
        return reply.results
    }

    func leave() async throws {
        let _: OKResponse = try await send("POST", "/leave", body: EmptyBody())
    }

    private func send<Body: Encodable, Response: Decodable>(_ method: String, _ path: String, body: Body?, timeout: TimeInterval = 45) async throws -> Response {
        guard let url = URL(string: baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")) + path) else {
            throw APIError(message: "The server address is not valid.", status: 0)
        }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token {
            request.setValue(token, forHTTPHeaderField: "x-wamu-token")
        }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try encoder.encode(body)
        }
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let message = (try? decoder.decode(APIErrorBody.self, from: data))?.error ?? "Server error (\(status))."
            throw APIError(message: message, status: status)
        }
        return try decoder.decode(Response.self, from: data)
    }
}

private struct EmptyBody: Codable {}
private struct OKResponse: Codable { var ok: Bool }

/// /profile answers with the household, or `{ "ok": true }` before one exists.
private struct ProfileReply: Decodable {
    var household: HouseholdDTO?

    init(from decoder: Decoder) throws {
        household = try? HouseholdDTO(from: decoder)
    }
}
private struct SyncRequest: Codable { var since: String?; var live: Bool }

/// Which notifications the server should send this phone, mirrored from Settings.
struct PushPrefsDTO: Codable, Equatable {
    var myActivity: Bool
    var partnerActivity: Bool
    var messages: Bool
    var alerts: Bool
    var lowBalance: Double
}

struct NtfyDTO: Codable, Equatable {
    var server: String
    var topic: String
}

struct PushStatusDTO: Decodable {
    var apnsConfigured: Bool
    var apnsRegistered: Bool
    var ntfy: NtfyDTO?
}

struct PushTestResult: Decodable {
    var kind: String
    var ok: Bool
    var error: String?
}

private struct APNsRequest: Encodable { var token: String; var prefs: PushPrefsDTO }
private struct NtfyRequest: Encodable { var enabled: Bool; var prefs: PushPrefsDTO }
private struct NtfyReply: Decodable { var ntfy: NtfyDTO? }
private struct PushPrefsRequest: Encodable { var prefs: PushPrefsDTO }
private struct PushTestReply: Decodable { var results: [PushTestResult] }
