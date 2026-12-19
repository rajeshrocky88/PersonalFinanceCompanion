import Foundation
#if canImport(GoogleSignIn)
@preconcurrency import GoogleSignIn
#endif
import UIKit

// MARK: - Authenticated User Model

struct AuthenticatedGoogleUser: Equatable, Sendable {
    let userID: String?
    let email: String
    let givenName: String?
    let fullName: String?

    var greetingName: String {
        if let givenName {
            let trimmed = givenName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        if let fullName {
            let trimmed = fullName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        if let localPart = email.split(separator: "@").first, !localPart.isEmpty {
            return String(localPart)
        }
        return "there"
    }
}

// MARK: - Auth Errors

enum GoogleAuthError: LocalizedError, Equatable, Sendable {
    case missingClientID
    case missingPresentingViewController
    case cancelled
    case missingDriveScope
    case notSignedIn
    case sdkNotLinked
    case authenticationFailed(String)

    var errorDescription: String? {
        switch self {
        case .missingClientID:
            return "Google Client ID (GIDClientID) is missing or unconfigured in Info.plist. See README.md for setup instructions."
        case .missingPresentingViewController:
            return "Unable to locate an active window to present Google Sign-In."
        case .cancelled:
            return "Google Sign-In was cancelled."
        case .missingDriveScope:
            return "Google Drive permission is required to read your catalog and save transactions."
        case .notSignedIn:
            return "Your Google session has expired. Please sign in again."
        case .sdkNotLinked:
            return "GoogleSignIn-iOS package is not linked yet. Add https://github.com/google/GoogleSignIn-iOS in Xcode (File > Add Package Dependencies), or use 'Try Demo Mode' to test immediately."
        case .authenticationFailed(let message):
            return message
        }
    }
}

// MARK: - Auth Protocol

@MainActor
protocol GoogleAuthProviding: AnyObject {
    func restorePreviousSession() async throws -> AuthenticatedGoogleUser?
    func signIn() async throws -> AuthenticatedGoogleUser
    func validAccessToken() async throws -> String
    func signOut()
    func handleOpenURL(_ url: URL) -> Bool
}

// MARK: - Live GoogleSignIn-iOS Service

@MainActor
final class GoogleAuthService: GoogleAuthProviding {
    /// Full Drive scope ensures the app can locate and read the `PersonalFinanceApp` folder
    /// and `mobile_catalog.json` created by the companion web app.
    nonisolated static let driveFullScope = "https://www.googleapis.com/auth/drive"

    /// Accepted if both the web app and iOS client share the same Google Cloud project and
    /// `drive.file` access already covers the target folder.
    nonisolated static let driveFileScope = "https://www.googleapis.com/auth/drive.file"

    private let requiredScope: String

    convenience init() {
        self.init(requiredScope: Self.driveFullScope)
    }

    init(requiredScope: String) {
        self.requiredScope = requiredScope
    }

    func restorePreviousSession() async throws -> AuthenticatedGoogleUser? {
        #if canImport(GoogleSignIn)
        try configureClientIfNeeded()

        guard GIDSignIn.sharedInstance.hasPreviousSignIn() else {
            return nil
        }

        let restoredUser: GIDGoogleUser
        do {
            restoredUser = try await GIDSignIn.sharedInstance.restorePreviousSignIn()
        } catch {
            return nil
        }

        guard hasRequiredDriveScope(restoredUser) else {
            throw GoogleAuthError.missingDriveScope
        }

        let refreshedUser = try await restoredUser.refreshTokensIfNeeded()
        return mapUser(refreshedUser)
        #else
        return nil
        #endif
    }

    func signIn() async throws -> AuthenticatedGoogleUser {
        #if canImport(GoogleSignIn)
        try configureClientIfNeeded()

        guard let presentingViewController = topPresentingViewController() else {
            throw GoogleAuthError.missingPresentingViewController
        }

        do {
            let result = try await GIDSignIn.sharedInstance.signIn(
                withPresenting: presentingViewController,
                hint: nil,
                additionalScopes: [requiredScope]
            )

            var signedInUser = result.user
            if !hasRequiredDriveScope(signedInUser) {
                let scopeResult = try await signedInUser.addScopes(
                    [requiredScope],
                    presenting: presentingViewController
                )
                signedInUser = scopeResult.user

                guard hasRequiredDriveScope(signedInUser) else {
                    GIDSignIn.sharedInstance.signOut()
                    throw GoogleAuthError.missingDriveScope
                }
            }

            let refreshedUser = try await signedInUser.refreshTokensIfNeeded()
            return mapUser(refreshedUser)
        } catch let error as GoogleAuthError {
            throw error
        } catch let nsError as NSError {
            if nsError.domain == kGIDSignInErrorDomain,
               nsError.code == GIDSignInError.Code.canceled.rawValue {
                throw GoogleAuthError.cancelled
            }
            throw GoogleAuthError.authenticationFailed(nsError.localizedDescription)
        }
        #else
        throw GoogleAuthError.sdkNotLinked
        #endif
    }

    func validAccessToken() async throws -> String {
        #if canImport(GoogleSignIn)
        guard let currentUser = GIDSignIn.sharedInstance.currentUser else {
            throw GoogleAuthError.notSignedIn
        }

        do {
            let refreshedUser = try await currentUser.refreshTokensIfNeeded()
            return refreshedUser.accessToken.tokenString
        } catch {
            throw GoogleAuthError.notSignedIn
        }
        #else
        throw GoogleAuthError.sdkNotLinked
        #endif
    }

    func signOut() {
        #if canImport(GoogleSignIn)
        GIDSignIn.sharedInstance.signOut()
        #endif
    }

    func handleOpenURL(_ url: URL) -> Bool {
        #if canImport(GoogleSignIn)
        GIDSignIn.sharedInstance.handle(url)
        #else
        false
        #endif
    }

    // MARK: - Private Helpers

    #if canImport(GoogleSignIn)
    private func configureClientIfNeeded() throws {
        if GIDSignIn.sharedInstance.configuration != nil {
            return
        }

        guard let clientID = Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String else {
            throw GoogleAuthError.missingClientID
        }

        let trimmed = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("YOUR_") else {
            throw GoogleAuthError.missingClientID
        }

        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: trimmed)
    }

    private func hasRequiredDriveScope(_ user: GIDGoogleUser) -> Bool {
        let granted = Set(user.grantedScopes ?? [])
        return granted.contains(Self.driveFullScope) || granted.contains(Self.driveFileScope)
    }

    private func mapUser(_ user: GIDGoogleUser) -> AuthenticatedGoogleUser {
        AuthenticatedGoogleUser(
            userID: user.userID,
            email: user.profile?.email ?? "",
            givenName: user.profile?.givenName,
            fullName: user.profile?.name
        )
    }

    private func topPresentingViewController() -> UIViewController? {
        let foregroundScenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }

        let allScenes = foregroundScenes.isEmpty
            ? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            : foregroundScenes

        let keyWindow = allScenes
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
            ?? allScenes.flatMap(\.windows).first

        var topController = keyWindow?.rootViewController
        while let presented = topController?.presentedViewController {
            topController = presented
        }
        return topController
    }
    #endif
}

// MARK: - SwiftUI Preview Mock

@MainActor
final class MockGoogleAuthService: GoogleAuthProviding {
    var user: AuthenticatedGoogleUser?

    init(user: AuthenticatedGoogleUser? = AuthenticatedGoogleUser(
        userID: "preview-user",
        email: "alex@example.com",
        givenName: "Alex",
        fullName: "Alex Morgan"
    )) {
        self.user = user
    }

    func restorePreviousSession() async throws -> AuthenticatedGoogleUser? {
        user
    }

    func signIn() async throws -> AuthenticatedGoogleUser {
        let signedIn = user ?? AuthenticatedGoogleUser(
            userID: "preview-user",
            email: "alex@example.com",
            givenName: "Alex",
            fullName: "Alex Morgan"
        )
        self.user = signedIn
        return signedIn
    }

    func validAccessToken() async throws -> String {
        "preview-access-token"
    }

    func signOut() {
        user = nil
    }

    func handleOpenURL(_ url: URL) -> Bool {
        false
    }
}
