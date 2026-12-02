import Foundation

extension SupabaseService {
    func fetchBoards() async throws -> [RemoteBoard] {
        let token = try await authorizedToken()
        guard let userID = AuthTokenStore.shared.userID else {
            throw SupabaseError.notSignedIn
        }

        return try await get(
            "rest/v1/boards",
            queryItems: [
                URLQueryItem(name: "select", value: "*"),
                URLQueryItem(name: "user_id", value: "eq.\(userID.uuidString.lowercased())"),
                URLQueryItem(name: "order", value: "updated_at.desc")
            ],
            token: token
        )
    }
    func createBoard(name: String,
                     description: String?,
                     isPublic: Bool) async throws -> RemoteBoard {
        let token = try await authorizedToken()
        var request = try makeRequest(path: "rest/v1/boards",
                                      queryItems: [],
                                      token: token)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("return=representation", forHTTPHeaderField: "Prefer")
        request.httpBody = try JSONEncoder().encode(
            NewBoard(name: name, description: description, isPublic: isPublic)
        )

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)

        let rows = try JSONDecoder().decode([RemoteBoard].self, from: data)
        guard let row = rows.first else {
            throw SupabaseError.requestFailed(500, "Board was not saved.")
        }
        return row
    }
    func deleteBoard(id: String) async throws {
        let token = try await authorizedToken()
        var request = try makeRequest(
            path: "rest/v1/boards",
            queryItems: [URLQueryItem(name: "id", value: "eq.\(id)")],
            token: token
        )
        request.httpMethod = "DELETE"

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
    }
    func fetchBoardPhotoIDs(boardID: String) async throws -> [String] {
        let token = try await authorizedToken()
        let items: [RemoteBoardItem] = try await get(
            "rest/v1/board_items",
            queryItems: [
                URLQueryItem(name: "select", value: "photo_id"),
                URLQueryItem(name: "board_id", value: "eq.\(boardID)"),
                URLQueryItem(name: "order", value: "created_at.desc")
            ],
            token: token
        )
        return items.map(\.photoID)
    }
    func addPhotoToBoard(boardID: String, photoID: String) async throws {
        let token = try await authorizedToken()
        var request = try makeRequest(path: "rest/v1/board_items",
                                      queryItems: [],
                                      token: token)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("resolution=merge-duplicates,return=minimal",
                         forHTTPHeaderField: "Prefer")
        request.httpBody = try JSONEncoder().encode(
            NewBoardItem(boardID: boardID, photoID: photoID)
        )

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
    }
    func removePhotoFromBoard(boardID: String, photoID: String) async throws {
        let token = try await authorizedToken()
        var request = try makeRequest(
            path: "rest/v1/board_items",
            queryItems: [
                URLQueryItem(name: "board_id", value: "eq.\(boardID)"),
                URLQueryItem(name: "photo_id", value: "eq.\(photoID)")
            ],
            token: token
        )
        request.httpMethod = "DELETE"

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
    }
}

struct RemoteBoard: Codable, Identifiable, Sendable {
    let id: String
    let userID: String?
    let name: String
    let description: String?
    let isPublic: Bool?
    let createdAt: String?
    let updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case id, name, description
        case userID = "user_id"
        case isPublic = "is_public"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}
extension Board {
    init(remote: RemoteBoard) {
        self.init(
            id: remote.id,
            userID: remote.userID ?? "",
            name: remote.name,
            description: remote.description,
            isPublic: remote.isPublic ?? false,
            createdAt: SupabaseTimestamp.parse(remote.createdAt),
            updatedAt: SupabaseTimestamp.parse(remote.updatedAt)
        )
    }
}
private struct RemoteBoardItem: Codable, Sendable {
    let photoID: String
    enum CodingKeys: String, CodingKey { case photoID = "photo_id" }
}
private struct NewBoard: Encodable {
    let name: String
    let description: String?
    let isPublic: Bool

    enum CodingKeys: String, CodingKey {
        case name, description
        case isPublic = "is_public"
    }
}
private struct NewBoardItem: Encodable {
    let boardID: String
    let photoID: String
    enum CodingKeys: String, CodingKey {
        case boardID = "board_id"
        case photoID = "photo_id"
    }
}
