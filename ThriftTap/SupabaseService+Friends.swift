import Foundation

extension SupabaseService {
    func fetchFollowingIDs() async throws -> [String] {
        guard let userID = AuthTokenStore.shared.userID else {
            throw SupabaseError.notSignedIn
        }

        let token = try await authorizedToken()
        let rows: [RemoteFollow] = try await get(
            "rest/v1/follows",
            queryItems: [
                URLQueryItem(name: "select", value: "following_id"),
                URLQueryItem(name: "follower_id", value: "eq.\(userID.uuidString.lowercased())")
            ],
            token: token
        )
        return rows.map(\.followingID)
    }
    func follow(userID: String) async throws {
        let token = try await authorizedToken()
        var request = try makeRequest(path: "rest/v1/follows",
                                      queryItems: [],
                                      token: token)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        request.httpBody = try JSONEncoder().encode(NewFollow(followingID: userID))

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
    }
    func unfollow(userID: String) async throws {
        guard let currentUserID = AuthTokenStore.shared.userID else {
            throw SupabaseError.notSignedIn
        }

        let token = try await authorizedToken()
        var request = try makeRequest(
            path: "rest/v1/follows",
            queryItems: [
                URLQueryItem(name: "follower_id", value: "eq.\(currentUserID.uuidString.lowercased())"),
                URLQueryItem(name: "following_id", value: "eq.\(userID.lowercased())")
            ],
            token: token
        )
        request.httpMethod = "DELETE"

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
    }
}

private struct RemoteFollow: Codable, Sendable {
    let followingID: String
    enum CodingKeys: String, CodingKey { case followingID = "following_id" }
}
private struct NewFollow: Encodable {
    let followingID: String
    enum CodingKeys: String, CodingKey { case followingID = "following_id" }
}
