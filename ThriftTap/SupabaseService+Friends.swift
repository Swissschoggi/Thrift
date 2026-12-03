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
                URLQueryItem(name: "follower_id", value: "eq.\(userID.uuidString.lowercased())"),
                URLQueryItem(name: "status", value: "eq.accepted")
            ],
            token: token
        )
        return rows.map(\.followingID)
    }
    func fetchFollowerIDs() async throws -> [String] {
        guard let userID = AuthTokenStore.shared.userID else {
            throw SupabaseError.notSignedIn
        }

        let token = try await authorizedToken()
        let rows: [RemoteFollower] = try await get(
            "rest/v1/follows",
            queryItems: [
                URLQueryItem(name: "select", value: "follower_id"),
                URLQueryItem(name: "following_id", value: "eq.\(userID.uuidString.lowercased())"),
                URLQueryItem(name: "status", value: "eq.accepted")
            ],
            token: token
        )
        return rows.map(\.followerID)
    }
    func fetchIncomingFollowRequestIDs() async throws -> [String] {
        guard let userID = AuthTokenStore.shared.userID else {
            throw SupabaseError.notSignedIn
        }

        let token = try await authorizedToken()
        let rows: [RemoteFollower] = try await get(
            "rest/v1/follows",
            queryItems: [
                URLQueryItem(name: "select", value: "follower_id"),
                URLQueryItem(name: "following_id", value: "eq.\(userID.uuidString.lowercased())"),
                URLQueryItem(name: "status", value: "eq.pending")
            ],
            token: token
        )
        return rows.map(\.followerID)
    }
    func fetchOutgoingFollowRequestIDs() async throws -> [String] {
        guard let userID = AuthTokenStore.shared.userID else {
            throw SupabaseError.notSignedIn
        }

        let token = try await authorizedToken()
        let rows: [RemoteFollow] = try await get(
            "rest/v1/follows",
            queryItems: [
                URLQueryItem(name: "select", value: "following_id"),
                URLQueryItem(name: "follower_id", value: "eq.\(userID.uuidString.lowercased())"),
                URLQueryItem(name: "status", value: "eq.pending")
            ],
            token: token
        )
        return rows.map(\.followingID)
    }
    func fetchFriendLeaderboard(windowDays: Int?) async throws -> [FriendLeaderboardEntry] {
        let token = try await authorizedToken()
        var request = try makeRequest(path: "rest/v1/rpc/friend_leaderboard",
                                      queryItems: [],
                                      token: token)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(
            FriendLeaderboardRequest(windowDays: windowDays)
        )

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
        return try JSONDecoder().decode([FriendLeaderboardEntry].self, from: data)
    }
    func follow(userID: String) async throws {
        let token = try await authorizedToken()
        var request = try makeRequest(path: "rest/v1/follows",
                                      queryItems: [],
                                      token: token)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        request.httpBody = try JSONEncoder().encode(
            NewFollow(followingID: userID, status: "pending")
        )

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
    }
    func acceptFollowRequest(followerID: String) async throws {
        guard let userID = AuthTokenStore.shared.userID else {
            throw SupabaseError.notSignedIn
        }

        let token = try await authorizedToken()
        var request = try makeRequest(
            path: "rest/v1/follows",
            queryItems: [
                URLQueryItem(name: "follower_id", value: "eq.\(followerID.lowercased())"),
                URLQueryItem(name: "following_id", value: "eq.\(userID.uuidString.lowercased())")
            ],
            token: token
        )
        request.httpMethod = "PATCH"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        request.httpBody = try JSONEncoder().encode(FollowStatusUpdate(status: "accepted"))

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
    }
    func declineFollowRequest(followerID: String) async throws {
        guard let userID = AuthTokenStore.shared.userID else {
            throw SupabaseError.notSignedIn
        }

        let token = try await authorizedToken()
        var request = try makeRequest(
            path: "rest/v1/follows",
            queryItems: [
                URLQueryItem(name: "follower_id", value: "eq.\(followerID.lowercased())"),
                URLQueryItem(name: "following_id", value: "eq.\(userID.uuidString.lowercased())")
            ],
            token: token
        )
        request.httpMethod = "DELETE"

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
private struct RemoteFollower: Codable, Sendable {
    let followerID: String
    enum CodingKeys: String, CodingKey { case followerID = "follower_id" }
}
private struct NewFollow: Encodable {
    let followingID: String
    let status: String
    enum CodingKeys: String, CodingKey {
        case followingID = "following_id"
        case status
    }
}
private struct FollowStatusUpdate: Encodable {
    let status: String
}
private struct FriendLeaderboardRequest: Encodable {
    let windowDays: Int?
    enum CodingKeys: String, CodingKey { case windowDays = "window_days" }
}
