import Foundation

enum SupabaseConfig {
    static let projectURL = "https://kpxjcwyhqemmgershtyj.supabase.co"
    static let anonKey = "sb_publishable_68P85ScB-19_iZ0mHnQF2Q_xZTR_BJK"

    /// Deep-link scheme used for OAuth callbacks and password reset links.
    /// Must match the CFBundleURLTypes entry in Info.plist.
    static let oauthCallbackScheme = "ThriftTap"

    static var baseURL: URL {
        URL(string: projectURL)!
    }

    static var isConfigured: Bool {
        !projectURL.contains("YOUR-PROJECT-REF")
            && !anonKey.contains("YOUR-ANON-KEY")
            && !anonKey.isEmpty
            && URL(string: projectURL) != nil
    }
}

/// Holds the signed-in user's access token so every REST call runs with the
/// caller's identity. Row Level Security uses `auth.uid()`, so the anon key
/// alone cannot insert or update community data.
final class AuthTokenStore {
    static let shared = AuthTokenStore()

    private let lock = NSLock()

    private(set) var accessToken: String?
    private(set) var refreshToken: String?
    private(set) var expiresAt: Date?
    private(set) var userID: UUID?

    private init() {}

    var hasToken: Bool {
        lock.lock()
        defer { lock.unlock() }
        return accessToken != nil
    }

    func update(accessToken: String,
                refreshToken: String,
                expiresAt: Date?,
                userID: UUID? = nil) {
        lock.lock()
        defer { lock.unlock() }
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        if let userID {
            self.userID = userID
        }
    }

    func clear() {
        lock.lock()
        defer { lock.unlock() }
        accessToken = nil
        refreshToken = nil
        expiresAt = nil
        userID = nil
    }
}
