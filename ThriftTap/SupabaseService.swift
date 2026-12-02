import Foundation

enum SupabaseError: LocalizedError, Sendable {
    case notConfigured
    case notSignedIn
    case invalidURL
    case requestFailed(Int, String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "The community backend is not configured."
        case .notSignedIn:
            return "Sign in to add shops, rate places, and share reports."
        case .invalidURL:
            return "The community backend URL is invalid."
        case .requestFailed(let status, let message):
            return "Community request failed (\(status)): \(message)"
        }
    }
}

final class SupabaseService: @unchecked Sendable {
    static let shared = SupabaseService()

    private init() {}

    var isConfigured: Bool { SupabaseConfig.isConfigured }

    func get<T: Decodable & Sendable>(_ path: String,
                                              queryItems: [URLQueryItem],
                                              token: String? = nil) async throws -> T {
        var request = try makeRequest(path: path, queryItems: queryItems, token: token)
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
        return try JSONDecoder().decode(T.self, from: data)
    }

    func makeRequest(path: String,
                             queryItems: [URLQueryItem],
                             token: String? = nil) throws -> URLRequest {
        guard isConfigured else { throw SupabaseError.notConfigured }
        guard var components = URLComponents(string: "\(SupabaseConfig.projectURL)/\(path)") else {
            throw SupabaseError.invalidURL
        }
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }
        guard let url = components.url else { throw SupabaseError.invalidURL }

        // Public reads always use the publishable key. Passing a stale user
        // token here would fail with "JWT expired" before RLS even runs.
        let bearer = token ?? SupabaseConfig.anonKey

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
        return request
    }

    /// Returns a usable access token, refreshing it first when it is close to
    /// expiry. Throws `.notSignedIn` when there is no session at all.
    func authorizedToken() async throws -> String {
        if let stored = AuthTokenStore.shared.accessToken {
            if let expiresAt = AuthTokenStore.shared.expiresAt,
               Date().addingTimeInterval(60) >= expiresAt {
                guard let refreshed = try? await SupabaseAuthService.shared.refreshSession() else {
                    throw SupabaseError.notSignedIn
                }
                return refreshed.tokens.accessToken
            }
            return stored
        }

        guard let refreshed = try? await SupabaseAuthService.shared.refreshSession() else {
            throw SupabaseError.notSignedIn
        }
        return refreshed.tokens.accessToken
    }

    func validate(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard (200..<300).contains(http.statusCode) else {
            let message = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw SupabaseError.requestFailed(http.statusCode, message)
        }
    }

    // MARK: - Profiles

    // MARK: - Shop photos

    func deleteStorageObject(path: String, token: String) async throws {
        guard let url = URL(
            string: "\(SupabaseConfig.projectURL)/storage/v1/object/shop-photos/\(path)"
        ) else {
            throw SupabaseError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
    }

    // MARK: - Photo social

    // MARK: - Boards

    // MARK: - Pinterest

    func callFunction<T: Decodable>(_ name: String,
                                            body: [String: Any]? = nil) async throws -> T {
        guard let url = URL(string: "\(SupabaseConfig.projectURL)/functions/v1/\(name)") else {
            throw SupabaseError.invalidURL
        }

        let token = try await authorizedToken()
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body ?? [:])

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
        return try JSONDecoder().decode(T.self, from: data)
    }

    // MARK: - Edit suggestions

    // MARK: - Issue reports (admin)

    // MARK: - Friends

    func searchProfiles(query: String) async throws -> [ProfileSummary] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return [] }

        let token = try await authorizedToken()
        let currentUserID = AuthTokenStore.shared.userID?.uuidString.lowercased()

        var items = [
            URLQueryItem(name: "select", value: "id,display_name"),
            URLQueryItem(name: "display_name", value: "ilike.*\(trimmed)*"),
            URLQueryItem(name: "order", value: "display_name.asc"),
            URLQueryItem(name: "limit", value: "30")
        ]
        if let currentUserID {
            items.append(URLQueryItem(name: "id", value: "neq.\(currentUserID)"))
        }

        return try await get("rest/v1/profiles", queryItems: items, token: token)
    }

    func fetchProfiles(ids: [String]) async throws -> [ProfileSummary] {
        let unique = Array(Set(ids)).filter { !$0.isEmpty }
        guard !unique.isEmpty else { return [] }

        let token = try await authorizedToken()
        var profiles: [ProfileSummary] = []
        var start = 0

        while start < unique.count {
            let end = min(start + 50, unique.count)
            let chunk = unique[start..<end].map { "\"\($0)\"" }
            let page: [ProfileSummary] = try await get(
                "rest/v1/profiles",
                queryItems: [
                    URLQueryItem(name: "select", value: "id,display_name"),
                    URLQueryItem(name: "id", value: "in.(\(chunk.joined(separator: ",")))")
                ],
                token: token
            )
            profiles.append(contentsOf: page)
            start = end
        }

        return profiles
    }

    // MARK: - Admin analytics

    // MARK: - Wishlist / shopping / prices

    func patchRows(path: String,
                           id: String,
                           body: [String: Any]) async throws {
        let token = try await authorizedToken()
        var request = try makeRequest(
            path: path,
            queryItems: [URLQueryItem(name: "id", value: "eq.\(id)")],
            token: token
        )
        request.httpMethod = "PATCH"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
    }

    func deleteRow(path: String, id: String) async throws {
        let token = try await authorizedToken()
        var request = try makeRequest(
            path: path,
            queryItems: [URLQueryItem(name: "id", value: "eq.\(id)")],
            token: token
        )
        request.httpMethod = "DELETE"

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
    }

    // MARK: - Wishlist photos & shopping spend

    func deleteAccount() async throws {
        guard let url = URL(string: "\(SupabaseConfig.projectURL)/functions/v1/delete-account") else {
            throw SupabaseError.invalidURL
        }

        let token = try await authorizedToken()
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
    }
}

enum SupabaseTimestamp {
    static func parseOptional(_ value: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: value) {
            return date
        }

        let standard = ISO8601DateFormatter()
        return standard.date(from: value)
    }

    static func parse(_ value: String?) -> Date {
        guard let value else { return Date() }

        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: value) {
            return date
        }

        let standard = ISO8601DateFormatter()
        return standard.date(from: value) ?? Date()
    }
}

