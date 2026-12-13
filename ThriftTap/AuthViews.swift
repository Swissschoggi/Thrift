import SwiftUI
import AuthenticationServices

/// Presents the OAuth web sheet for Google sign-in.
final class OAuthPresentationAnchorProvider: NSObject,
    ASWebAuthenticationPresentationContextProviding {

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        ASPresentationAnchor()
    }
}

enum InputValidator {
    static let maxDisplayNameLength = 40

    static func validateEmail(_ email: String) -> Bool {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.range(
            of: #"^[A-Z0-9a-z._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$"#,
            options: .regularExpression
        ) != nil
    }

    static func validatePassword(_ password: String) -> String? {
        if password.count < 8 {
            return "Password must be at least 8 characters."
        }
        if password.range(of: "[A-Za-z]", options: .regularExpression) == nil
            || password.range(of: "[0-9]", options: .regularExpression) == nil {
            return "Use at least one letter and one number."
        }
        return nil
    }
}

enum FriendlyError {
    static func message(for error: Error) -> String {
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
                return "You seem to be offline. Check your connection and try again."
            case .timedOut:
                return "The connection timed out. Please try again."
            default:
                return "Something went wrong while talking to the server."
            }
        }

        if let authError = error as? SupabaseAuthService.AuthError {
            return authError.errorDescription ?? "Sign in was cancelled."
        }

        if let localized = error as? LocalizedError,
           let text = localized.errorDescription,
           !text.isEmpty {
            let lowered = text.lowercased()
            if lowered.contains("invalid login credentials") {
                return "Wrong email or password."
            }
            if lowered.contains("already registered") {
                return "An account with this email already exists."
            }
            if lowered.contains("email not confirmed") {
                return "Please confirm your email first — check your inbox."
            }
            if lowered.contains("rate limit") {
                return "Too many attempts. Please wait a moment and try again."
            }
            return text
        }

        return "Something went wrong. Please try again."
    }
}

private extension View {
    func ttInputStyle() -> some View {
        self
            .foregroundStyle(TTTheme.ink)
            .padding(12)
            .background(TTTheme.canvas.opacity(0.65),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(TTTheme.stroke, lineWidth: 1)
            )
    }
}

struct LoginView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case signIn
        case createAccount

        var id: String { rawValue }

        var title: String {
            switch self {
            case .signIn: return "Sign in"
            case .createAccount: return "Create account"
            }
        }
    }

    @EnvironmentObject private var session: UserSession
    @Environment(\.dismiss) private var dismiss

    @State private var mode: Mode = .signIn
    @State private var email = ""
    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var showPassword = false
    @State private var currentNonce: String?
    @State private var errorMessage: String?
    @State private var isSubmitting = false
    @State private var isGoogleSigningIn = false
    @State private var oauthPresenter = OAuthPresentationAnchorProvider()

    private enum Field: Hashable {
        case email
        case password
        case confirmPassword
    }

    @FocusState private var focusedField: Field?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    header
                    googleButton
                    appleButton
                    divider
                    formCard
                    submitButton

                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.circle.fill")
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(Color.red.opacity(0.08),
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    Text("Your account is stored on Thrift's server. Community shops, ratings, and reports are tied to it.")
                        .font(.caption)
                        .foregroundStyle(TTTheme.subtleInk)
                        .multilineTextAlignment(.center)
                }
                .padding(20)
            }
            .background(TTBackground())
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(mode == .signIn ? "Sign In" : "Create Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .animation(.easeOut(duration: 0.2), value: errorMessage)
        }
    }

    private var header: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(TTTheme.accentSoft)
                    .frame(width: 76, height: 76)
                Image(systemName: "bag.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(TTTheme.accent)
            }

            Text("Welcome to Thrift")
                .font(.title2.bold())
                .foregroundStyle(TTTheme.ink)

            Text("Sign in to add shops, rate finds, and keep your trips.")
                .font(.subheadline)
                .foregroundStyle(TTTheme.subtleInk)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 8)
    }

    private var googleButton: some View {
        Button(action: startGoogleSignIn) {
            HStack(spacing: 10) {
                if isGoogleSigningIn {
                    ProgressView()
                } else {
                    Text("G")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(Color(red: 0.26, green: 0.52, blue: 0.96))
                }

                Text(isGoogleSigningIn ? "Connecting…" : "Continue with Google")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(TTTheme.ink)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(TTTheme.paper,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(TTTheme.stroke, lineWidth: 1)
            )
        }
        .disabled(isSubmitting || isGoogleSigningIn)
    }

    private var appleButton: some View {
        SignInWithAppleButton(.signIn) { request in
            request.requestedScopes = [.fullName, .email]
            let rawNonce = SupabaseAuthService.randomNonceString()
            currentNonce = rawNonce
            request.nonce = SupabaseAuthService.sha256(rawNonce)
        } onCompletion: { result in
            handleAppleSignIn(result)
        }
        .frame(height: 48)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .signInWithAppleButtonStyle(.black)
        .disabled(isSubmitting || isGoogleSigningIn)
    }

    private var divider: some View {
        HStack(spacing: 12) {
            Rectangle().fill(TTTheme.stroke).frame(height: 1)
            Text("or use an email")
                .font(.caption)
                .foregroundStyle(TTTheme.subtleInk)
            Rectangle().fill(TTTheme.stroke).frame(height: 1)
        }
    }

    private var formCard: some View {
        TTCard {
            VStack(alignment: .leading, spacing: 14) {
                Picker("Mode", selection: $mode) {
                    ForEach(Mode.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.segmented)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Email")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(TTTheme.subtleInk)

                    TextField("your@email.com", text: $email)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.emailAddress)
                        .focused($focusedField, equals: .email)
                        .submitLabel(.next)
                        .onSubmit { focusedField = .password }
                        .ttInputStyle()
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Password")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(TTTheme.subtleInk)

                    HStack {
                        Group {
                            if showPassword {
                                TextField(mode == .createAccount ? "At least 8 characters" : "Your password",
                                          text: $password)
                            } else {
                                SecureField(mode == .createAccount ? "At least 8 characters" : "Your password",
                                            text: $password)
                            }
                        }
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(mode == .createAccount ? .newPassword : .password)
                        .focused($focusedField, equals: .password)
                        .submitLabel(mode == .createAccount ? .next : .done)
                        .onSubmit {
                            if mode == .createAccount {
                                focusedField = .confirmPassword
                            } else {
                                submit()
                            }
                        }

                        Button {
                            showPassword.toggle()
                        } label: {
                            Image(systemName: showPassword ? "eye.slash.fill" : "eye.fill")
                                .foregroundStyle(TTTheme.subtleInk)
                        }
                        .buttonStyle(.plain)
                    }
                    .ttInputStyle()
                }

                if mode == .signIn {
                    HStack {
                        Spacer()
                        NavigationLink {
                            ForgotPasswordView()
                        } label: {
                            Text("Forgot Password?")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(TTTheme.accent)
                        }
                    }
                }

                if mode == .createAccount {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Confirm password")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(TTTheme.subtleInk)

                        HStack {
                            Group {
                                if showPassword {
                                    TextField("Repeat your password", text: $confirmPassword)
                                } else {
                                    SecureField("Repeat your password", text: $confirmPassword)
                                }
                            }
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .textContentType(.newPassword)
                            .focused($focusedField, equals: .confirmPassword)
                            .submitLabel(.done)
                            .onSubmit { submit() }
                        }
                        .ttInputStyle()
                    }
                }
            }
        }
    }

    private var submitButton: some View {
        Button(action: submit) {
            HStack(spacing: 8) {
                if isSubmitting {
                    ProgressView().tint(.white)
                }
                Text(mode == .signIn ? "Continue" : "Create Account")
            }
        }
        .buttonStyle(TTPrimaryButtonStyle())
        .disabled(!canSubmit || isSubmitting || isGoogleSigningIn)
    }

    private var canSubmit: Bool {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              InputValidator.validateEmail(trimmed),
              !password.isEmpty else {
            return false
        }

        if mode == .createAccount {
            return InputValidator.validatePassword(password) == nil
                && password == confirmPassword
        }

        return true
    }

    private func submit() {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)

        guard InputValidator.validateEmail(trimmed) else {
            errorMessage = "Enter a valid email address."
            return
        }

        if mode == .createAccount {
            if let message = InputValidator.validatePassword(password) {
                errorMessage = message
                return
            }
            guard password == confirmPassword else {
                errorMessage = "Passwords don't match."
                return
            }
        }

        errorMessage = nil
        isSubmitting = true
        focusedField = nil

        Task {
            do {
                if mode == .createAccount {
                    try await session.signUp(email: trimmed, password: password)
                } else {
                    try await session.signIn(email: trimmed, password: password)
                }

                Haptics.success()
                dismiss()
            } catch let authError as SupabaseAuthService.AuthError {
                isSubmitting = false

                if case .emailConfirmationRequired = authError {
                    errorMessage = "Account created. Check your inbox to confirm your email, then sign in."
                    mode = .signIn
                    password = ""
                    confirmPassword = ""
                } else {
                    errorMessage = FriendlyError.message(for: authError)
                }
            } catch {
                isSubmitting = false
                errorMessage = FriendlyError.message(for: error)
            }
        }
    }

    private func startGoogleSignIn() {
        guard let authorizeURL = SupabaseAuthService.googleAuthorizeURL() else {
            errorMessage = "Google sign-in isn't configured."
            return
        }

        errorMessage = nil
        isGoogleSigningIn = true

        let webSession = ASWebAuthenticationSession(
            url: authorizeURL,
            callbackURLScheme: SupabaseConfig.oauthCallbackScheme
        ) { callbackURL, error in
            if let callbackURL {
                Task {
                    do {
                        try await session.signInWithGoogle(callbackURL: callbackURL)
                        isGoogleSigningIn = false
                        Haptics.success()
                        dismiss()
                    } catch {
                        isGoogleSigningIn = false
                        errorMessage = FriendlyError.message(for: error)
                    }
                }
                return
            }

            isGoogleSigningIn = false

            guard let error else { return }
            if let authError = error as? ASWebAuthenticationSessionError,
               authError.code == .canceledLogin {
                return
            }

            errorMessage = FriendlyError.message(for: error)
        }

        webSession.presentationContextProvider = oauthPresenter
        webSession.prefersEphemeralWebBrowserSession = true
        webSession.start()
    }

    private func handleAppleSignIn(_ result: Result<ASAuthorization, Error>) {
        guard case .success(let authorization) = result,
              let credential = authorization.credential as? ASAuthorizationAppleIDCredential else {
            if let error = result.failure {
                if (error as? ASAuthorizationError)?.code == .canceled {
                    return
                }
                errorMessage = FriendlyError.message(for: error)
            }
            return
        }

        guard let rawNonce = currentNonce else {
            errorMessage = "Sign in with Apple failed. Please try again."
            return
        }

        errorMessage = nil
        isSubmitting = true

        Task {
            do {
                try await session.signInWithApple(credential: credential,
                                                  rawNonce: rawNonce)
                Haptics.success()
                dismiss()
            } catch {
                isSubmitting = false
                errorMessage = FriendlyError.message(for: error)
            }
        }
    }
}

private extension Result where Success == ASAuthorization, Failure == Error {
    var failure: Error? {
        if case .failure(let error) = self {
            return error
        }
        return nil
    }
}

struct ForgotPasswordView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var email = ""
    @State private var isSubmitting = false
    @State private var didSend = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if didSend {
                    TTCard {
                        VStack(spacing: 12) {
                            Image(systemName: "envelope.badge")
                                .font(.system(size: 40))
                                .foregroundStyle(TTTheme.accent)

                            Text("Check your inbox")
                                .font(.title3.bold())
                                .foregroundStyle(TTTheme.ink)

                            Text("We sent a reset link to \(email). Follow it to choose a new password.")
                                .font(.subheadline)
                                .foregroundStyle(TTTheme.subtleInk)
                                .multilineTextAlignment(.center)

                            Button("Back to Sign In") { dismiss() }
                                .buttonStyle(TTSecondaryButtonStyle())
                        }
                        .frame(maxWidth: .infinity)
                    }
                } else {
                    TTCard {
                        VStack(alignment: .leading, spacing: 14) {
                            TTSectionHeader(title: "Reset Password",
                                            subtitle: "Enter your email and we'll send a reset link.")

                            TextField("your@email.com", text: $email)
                                .keyboardType(.emailAddress)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .textContentType(.emailAddress)
                                .ttInputStyle()

                            if let errorMessage {
                                Text(errorMessage)
                                    .font(.footnote)
                                    .foregroundStyle(.red)
                            }

                            Button {
                                Task { await submit() }
                            } label: {
                                HStack(spacing: 8) {
                                    if isSubmitting {
                                        ProgressView().tint(.white)
                                    }
                                    Text("Send Reset Link")
                                }
                            }
                            .buttonStyle(TTPrimaryButtonStyle())
                            .disabled(!InputValidator.validateEmail(email) || isSubmitting)
                        }
                    }
                }
            }
            .padding(18)
        }
        .background(TTBackground())
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle("Reset Password")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func submit() async {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard InputValidator.validateEmail(trimmed) else {
            errorMessage = "Enter a valid email address."
            return
        }

        isSubmitting = true
        errorMessage = nil

        do {
            try await SupabaseAuthService.shared.resetPassword(email: trimmed)
            didSend = true
        } catch {
            errorMessage = FriendlyError.message(for: error)
        }

        isSubmitting = false
    }
}

struct AccountView: View {
    @EnvironmentObject private var session: UserSession
    @Environment(\.dismiss) private var dismiss

    @State private var showingLogin = false
    @State private var showingNameEditor = false
    @State private var showingChangePassword = false
    @State private var showingDeleteAccount = false
    @State private var showingModeration = false
    @State private var showingEditSuggestions = false
    @State private var showingIssueReports = false
    @State private var showingAdminDashboard = false
    @State private var showingSignOutConfirmation = false
    @State private var nameDraft = ""
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let user = session.currentUser {
                        profileCard(user)
                        securityCard
                        if user.isAdmin {
                            moderationCard
                        }
                        signOutButton
                        deleteButton
                    } else {
                        TTEmptyState(icon: "person.crop.circle.badge.exclamationmark",
                                     title: "You're signed out",
                                     message: "Sign in to add shops, rate finds, and keep your trips.") {
                            Button("Sign In") { showingLogin = true }
                                .buttonStyle(TTPrimaryButtonStyle())
                        }
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                .padding(18)
            }
            .background(TTBackground())
            .navigationTitle("Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showingLogin) {
                LoginView()
                    .environmentObject(session)
            }
            .sheet(isPresented: $showingChangePassword) {
                ChangePasswordView()
                    .environmentObject(session)
            }
            .sheet(isPresented: $showingModeration) {
                PhotoModerationView()
            }
            .sheet(isPresented: $showingEditSuggestions) {
                EditSuggestionsView()
            }
            .sheet(isPresented: $showingIssueReports) {
                IssueReportsView()
            }
            .sheet(isPresented: $showingAdminDashboard) {
                AdminDashboardView()
            }
            .confirmationDialog("Sign out?",
                                isPresented: $showingSignOutConfirmation,
                                titleVisibility: .visible) {
                Button("Sign Out", role: .destructive) {
                    Task {
                        await session.logout()
                        dismiss()
                    }
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("You’ll need to sign in again to add shops or review finds.")
            }
            .sheet(isPresented: $showingDeleteAccount) {
                DeleteAccountView {
                    dismiss()
                }
                .environmentObject(session)
            }
            .alert("Display Name", isPresented: $showingNameEditor) {
                TextField("Name", text: $nameDraft)
                Button("Save") { saveName() }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("This name appears on your passport and community reports.")
            }
        }
    }

    private func profileCard(_ user: ThriftUser) -> some View {
        TTCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    ZStack {
                        Circle().fill(TTTheme.accentSoft).frame(width: 54, height: 54)
                        Text(initials(for: user.username))
                            .font(.headline)
                            .foregroundStyle(TTTheme.accent)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(user.username)
                            .font(.headline)
                            .foregroundStyle(TTTheme.ink)
                        Text(user.email)
                            .font(.caption)
                            .foregroundStyle(TTTheme.subtleInk)
                    }

                    Spacer()
                }

                Button {
                    nameDraft = user.username
                    showingNameEditor = true
                } label: {
                    Label("Change display name", systemImage: "pencil")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(TTSecondaryButtonStyle())
            }
        }
    }

    private var securityCard: some View {
        TTCard {
            VStack(alignment: .leading, spacing: 12) {
                TTSectionHeader(title: "Security")

                Button {
                    showingChangePassword = true
                } label: {
                    Label("Change Password", systemImage: "lock.rotation")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(TTSecondaryButtonStyle())
            }
        }
    }

    private var moderationCard: some View {
        TTCard {
            VStack(alignment: .leading, spacing: 12) {
                TTSectionHeader(title: "Moderation",
                                subtitle: "Review reported photos")

                Button {
                    showingAdminDashboard = true
                } label: {
                    Label("Admin Dashboard", systemImage: "chart.bar.xaxis")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(TTSecondaryButtonStyle())

                Button {
                    showingEditSuggestions = true
                } label: {
                    Label("Edit Suggestions", systemImage: "pencil.and.list.clipboard")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(TTSecondaryButtonStyle())

                Button {
                    showingIssueReports = true
                } label: {
                    Label("Shop Reports", systemImage: "exclamationmark.bubble")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(TTSecondaryButtonStyle())

                Button {
                    showingModeration = true
                } label: {
                    Label("Photo Moderation", systemImage: "checkmark.shield")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(TTSecondaryButtonStyle())
            }
        }
    }

    private var signOutButton: some View {
        Button(role: .destructive) {
            showingSignOutConfirmation = true
        } label: {
            Label("Sign Out", systemImage: "rectangle.portrait.and.arrow.right")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(TTSecondaryButtonStyle())
    }

    private var deleteButton: some View {
        Button(role: .destructive) {
            showingDeleteAccount = true
        } label: {
            Label("Delete Account", systemImage: "trash")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(TTSecondaryButtonStyle())
        .foregroundStyle(.red)
    }

    private func initials(for name: String) -> String {
        let letters = name.split(separator: " ").prefix(2).compactMap { $0.first }
        return letters.isEmpty ? "TT" : String(letters).uppercased()
    }

    private func saveName() {
        let trimmed = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard trimmed.count <= InputValidator.maxDisplayNameLength else {
            errorMessage = "Names must be \(InputValidator.maxDisplayNameLength) characters or fewer."
            return
        }
        if let message = ContentFilter.message(for: [trimmed]) {
            errorMessage = message
            return
        }

        Task {
            do {
                try await session.updateUsername(trimmed)
                errorMessage = nil
            } catch {
                errorMessage = FriendlyError.message(for: error)
            }
        }
    }
}

private struct ChangePasswordView: View {
    @EnvironmentObject private var session: UserSession
    @Environment(\.dismiss) private var dismiss

    @State private var currentPassword = ""
    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @State private var didChange = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    TTCard {
                        VStack(alignment: .leading, spacing: 12) {
                            TTSectionHeader(title: "Change Password",
                                            subtitle: "Confirm your current password first.")

                            secureField("Current password", text: $currentPassword)
                            secureField("New password", text: $newPassword)
                            secureField("Confirm new password", text: $confirmPassword)

                            if let errorMessage {
                                Text(errorMessage)
                                    .font(.footnote)
                                    .foregroundStyle(.red)
                            }

                            if didChange {
                                Label("Password updated", systemImage: "checkmark.circle.fill")
                                    .font(.footnote)
                                    .foregroundStyle(TTTheme.accent)
                            }

                            Button {
                                Task { await submit() }
                            } label: {
                                HStack(spacing: 8) {
                                    if isSubmitting {
                                        ProgressView().tint(.white)
                                    }
                                    Text("Update Password")
                                }
                            }
                            .buttonStyle(TTPrimaryButtonStyle())
                            .disabled(!canSubmit || isSubmitting)
                        }
                    }
                }
                .padding(18)
            }
            .background(TTBackground())
            .navigationTitle("Password")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }

    private func secureField(_ title: String, text: Binding<String>) -> some View {
        SecureField(title, text: text)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .textContentType(.password)
            .ttInputStyle()
    }

    private var canSubmit: Bool {
        !currentPassword.isEmpty
            && InputValidator.validatePassword(newPassword) == nil
            && newPassword == confirmPassword
    }

    private func submit() async {
        if let message = InputValidator.validatePassword(newPassword) {
            errorMessage = message
            return
        }

        guard newPassword == confirmPassword else {
            errorMessage = "Passwords don't match."
            return
        }

        isSubmitting = true
        errorMessage = nil
        didChange = false

        do {
            try await session.changePassword(currentPassword: currentPassword,
                                             newPassword: newPassword)
            didChange = true
            currentPassword = ""
            newPassword = ""
            confirmPassword = ""
            Haptics.success()
        } catch {
            errorMessage = FriendlyError.message(for: error)
        }

        isSubmitting = false
    }
}

private struct DeleteAccountView: View {
    @EnvironmentObject private var session: UserSession
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss

    let onDeleted: () -> Void

    @State private var confirmation = ""
    @State private var isDeleting = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                ZStack {
                    Circle()
                        .fill(Color.red.opacity(0.12))
                        .frame(width: 72, height: 72)
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 30))
                        .foregroundStyle(.red)
                }
                .padding(.top, 24)

                Text("Delete your account?")
                    .font(.title3.bold())

                Text("This permanently deletes your profile, shops you added, ratings, reports, and account. This can't be undone.")
                    .font(.subheadline)
                    .foregroundStyle(TTTheme.subtleInk)
                    .multilineTextAlignment(.center)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Type DELETE to confirm")
                        .font(.caption)
                        .foregroundStyle(TTTheme.subtleInk)

                    TextField("DELETE", text: $confirmation)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .ttInputStyle()
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }

                Button {
                    Task { await delete() }
                } label: {
                    HStack(spacing: 8) {
                        if isDeleting {
                            ProgressView().tint(.white)
                        }
                        Text("Delete Account")
                    }
                }
                .buttonStyle(TTPrimaryButtonStyle())
                .disabled(confirmation != "DELETE" || isDeleting)

                Spacer()
            }
            .padding(18)
            .background(TTBackground())
            .navigationTitle("Delete Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func delete() async {
        isDeleting = true
        errorMessage = nil

        do {
            try await session.deleteAccount()
            store.resetAllData()
            isDeleting = false
            Haptics.success()
            dismiss()
            onDeleted()
        } catch {
            isDeleting = false
            errorMessage = FriendlyError.message(for: error)
        }
    }
}
