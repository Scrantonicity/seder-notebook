#if canImport(UIKit)
import AuthenticationServices
import UIKit

/// The system's sign-in sheet, showing the platform's own page. The student's password is typed
/// there and never passes through this app. It shares the browser's sign-in, so whoever is
/// signed in to the platform there has only to agree.
final class SignInSheet: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?
    private var waiting: CheckedContinuation<URL, any Error>?

    /// A `SederConnection.Browser`.
    func open(_ url: URL) async throws -> URL {
        finish(.failure(CancellationError())) // one at a time
        return try await withCheckedThrowingContinuation { continuation in
            waiting = continuation
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: "seder-notebook") { @Sendable [weak self] back, error in
                let closed = (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin
                let result: Result<URL, any Error> = back.map(Result.success) ?? .failure(closed ? CancellationError() : PenError.unreadable)
                Task { @MainActor in self?.finish(result) }
            }
            session.presentationContextProvider = self
            self.session = session
            if !session.start() { finish(.failure(PenError.unreadable)) }
        }
    }

    /// Whichever end comes first is the end: the continuation is resumed once.
    private func finish(_ result: Result<URL, any Error>) {
        waiting?.resume(with: result)
        (waiting, session) = (nil, nil)
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return (scenes.first { $0.activationState == .foregroundActive } ?? scenes.first)?.keyWindow ?? ASPresentationAnchor()
    }
}
#endif
