import Foundation

extension SupabaseService {
    func fetchProfile(userID: UUID) async throws -> RemoteProfile {
        let token = try await authorizedToken()
        var request = try makeRequest(
            path: "rest/v1/profiles",
            queryItems: [
                URLQueryItem(name: "select", value: "id,display_name,avatar_url,is_admin"),
                URLQueryItem(name: "id", value: "eq.\(userID.uuidString)"),
                URLQueryItem(name: "limit", value: "1")
            ],
            token: token
        )
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)

        let profiles = try JSONDecoder().decode([RemoteProfile].self, from: data)
        guard let profile = profiles.first else {
            throw SupabaseError.requestFailed(404, "Profile not found")
        }
        return profile
    }
    func updateProfileDisplayName(userID: UUID, displayName: String) async throws {
        let token = try await authorizedToken()
        var request = try makeRequest(
            path: "rest/v1/profiles",
            queryItems: [URLQueryItem(name: "on_conflict", value: "id")],
            token: token
        )
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("resolution=merge-duplicates,return=minimal",
                         forHTTPHeaderField: "Prefer")
        request.httpBody = try JSONEncoder().encode(
            ProfileUpsert(id: userID, displayName: displayName)
        )

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
    }
}

struct RemoteProfile: Codable, Sendable {
    let id: UUID
    let displayName: String?
    let avatarURL: String?
    let isAdmin: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case displayName = "display_name"
        case avatarURL = "avatar_url"
        case isAdmin = "is_admin"
    }
}
private struct ProfileUpsert: Encodable {
    let id: UUID
    let displayName: String

    enum CodingKeys: String, CodingKey {
        case id
        case displayName = "display_name"
    }
}
