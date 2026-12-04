import LinkKit
import UIKit

/// Presents Plaid Link and returns the public token. The public token is single-use and is
/// immediately handed to the WAMU server, which exchanges it for an access token it keeps.
@MainActor
final class PlaidLinkPresenter {
    private var session: Any?

    private final class Once {
        var done = false
    }

    func open(linkToken: String) async throws -> String? {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String?, Error>) in
            let once = Once()
            let configuration = LinkTokenConfiguration(
                token: linkToken,
                onSuccess: { success in
                    guard !once.done else { return }
                    once.done = true
                    continuation.resume(returning: success.publicToken)
                },
                onExit: { _ in
                    guard !once.done else { return }
                    once.done = true
                    continuation.resume(returning: nil)
                },
                onEvent: nil,
                onLoad: nil
            )
            do {
                let linkSession = try Plaid.createPlaidLinkSession(configuration: configuration)
                session = linkSession
                guard let presenter = Self.topViewController() else {
                    once.done = true
                    continuation.resume(throwing: APIError(message: "Could not open Plaid right now.", status: 0))
                    return
                }
                linkSession.open(using: .viewController(presenter))
            } catch {
                once.done = true
                continuation.resume(throwing: error)
            }
        }
    }

    static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.first?.windows.first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}
