import Foundation
import Combine
import AuthenticationServices

struct ThriftUser: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let email: String
    let username: String
    let createdAt: Date
    let avatarURL: URL?
    let isAdmin: Bool
}

@MainActor
final class UserSession: ObservableObject {

    @Published private(set) var currentUser: ThriftUser?

    private let authService = SupabaseAuthService.shared

    init() {
        guard let session = authService.restoreSession() else { return }

        currentUser = makeCachedUser(from: session)

        Task {
            await restoreFreshUser(from: session)
        }
    }

    var isLoggedIn: Bool {
        currentUser != nil
    }

    // MARK: - Sign in

    func signIn(email: String, password: String) async throws {
        let session = try await authService.signIn(email: email, password: password)
        await setCurrentUser(from: session)
        authService.saveSession(session)
    }

    func signUp(email: String, password: String) async throws {
        let session = try await authService.signUp(email: email, password: password)
        await setCurrentUser(from: session)
        authService.saveSession(session)
    }

    func signInWithApple(credential: ASAuthorizationAppleIDCredential,
                         rawNonce: String) async throws {
        guard let tokenData = credential.identityToken,
              let token = String(data: tokenData, encoding: .utf8) else {
            throw SupabaseAuthService.AuthError.invalidAppleToken
        }

        let session = try await authService.signInWithApple(idToken: token,
                                                            rawNonce: rawNonce)
        await setCurrentUser(from: session)
        authService.saveSession(session)
    }

    func signInWithGoogle(callbackURL: URL) async throws {
        let session = try await authService.handleGoogleCallback(callbackURL)
        await setCurrentUser(from: session)
        authService.saveSession(session)
    }

    func logout() async {
        let accessToken = authService.restoreSession()?.tokens.accessToken

        authService.clearSession()
        currentUser = nil

        if let accessToken {
            try? await authService.logout(accessToken: accessToken)
        }
    }

    /// Permanently deletes the signed-in user's account and all rows that
    /// reference it. The `delete-account` Edge Function performs the actual
    /// auth-user deletion with the service role; every community table uses
    /// ON DELETE CASCADE / SET NULL.
    func deleteAccount() async throws {
        guard await authService.validSession() != nil else {
            throw SupabaseAuthService.AuthError.invalidResponse
        }

        try await SupabaseService.shared.deleteAccount()

        authService.clearSession()
        currentUser = nil
    }

    func handleEmailConfirmation(url: URL) async -> Bool {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let tokenHash = components.queryItems?
                .first(where: { $0.name == "token_hash" })?
                .value else {
            return false
        }

        let type = components.queryItems?
            .first(where: { $0.name == "type" })?
            .value ?? "signup"

        do {
            let session = try await authService.verifyEmailToken(tokenHash: tokenHash,
                                                                type: type)
            await setCurrentUser(from: session)
            return true
        } catch {
            return false
        }
    }

    func handlePasswordReset(url: URL) async -> Bool {
        let success = await authService.handleResetPasswordCallback(url)

        guard success, let session = authService.restoreSession() else {
            return success
        }

        await setCurrentUser(from: session)
        return true
    }

    // MARK: - Account updates

    func updateUsername(_ newUsername: String) async throws {
        let trimmed = newUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let message = ContentFilter.message(for: [trimmed]) {
            throw ContentFilterError(message: message)
        }

        guard let session = await authService.validSession() else {
            throw SupabaseAuthService.AuthError.invalidResponse
        }

        try await authService.updateUsername(trimmed,
                                             accessToken: session.tokens.accessToken)
        try? await SupabaseService.shared.updateProfileDisplayName(userID: session.user.id,
                                                                   displayName: trimmed)

        currentUser = ThriftUser(id: session.user.id,
                                 email: session.user.email,
                                 username: trimmed,
                                 createdAt: session.user.createdAt,
                                 avatarURL: currentUser?.avatarURL,
                                 isAdmin: currentUser?.isAdmin ?? false)
    }

    /// Re-authenticates with the current password before setting a new one so
    /// someone with a briefly unattended unlocked device cannot change it.
    func changePassword(currentPassword: String, newPassword: String) async throws {
        guard let email = currentUser?.email else {
            throw SupabaseAuthService.AuthError.invalidResponse
        }

        let refreshed = try await authService.signIn(email: email,
                                                     password: currentPassword)

        try await authService.updatePassword(newPassword,
                                             accessToken: refreshed.tokens.accessToken)
    }

    func refreshProfile() async {
        guard let session = await authService.validSession() else { return }
        await setCurrentUser(from: session)
    }

    // MARK: - Helpers

    private func makeCachedUser(from session: SupabaseAuthService.AuthSession) -> ThriftUser {
        ThriftUser(id: session.user.id,
                   email: session.user.email,
                   username: session.user.username,
                   createdAt: session.user.createdAt,
                   avatarURL: nil,
                   isAdmin: false)
    }

    private func restoreFreshUser(from session: SupabaseAuthService.AuthSession) async {
        guard let freshSession = await authService.validSession() else {
            return
        }

        await setCurrentUser(from: freshSession)
    }

    private func setCurrentUser(from session: SupabaseAuthService.AuthSession) async {
        let fallback = session.user.username.isEmpty
            ? "Thrift Explorer"
            : session.user.username

        let profile = await authService.fetchProfile(userID: session.user.id,
                                                     fallbackUsername: fallback)

        currentUser = ThriftUser(id: session.user.id,
                                 email: session.user.email,
                                 username: profile.username,
                                 createdAt: session.user.createdAt,
                                 avatarURL: profile.avatarURL,
                                 isAdmin: profile.isAdmin)
    }
}
