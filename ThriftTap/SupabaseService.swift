import Foundation

struct RemoteShop: Codable, Identifiable, Sendable {
    let id: String
    let name: String
    let address: String?
    let latitude: Double
    let longitude: Double
    let phone: String?
    let website: String?
    let openingHours: String?
    let scheduleNotes: String?
    let publicNotes: String?
    let hoursSchedule: ShopSchedule?

    enum CodingKeys: String, CodingKey {
        case id, name, address, latitude, longitude, phone, website
        case openingHours = "opening_hours"
        case scheduleNotes = "schedule_notes"
        case publicNotes = "public_notes"
        case hoursSchedule = "hours_schedule"
    }
}

extension Shop {
    init(remote: RemoteShop) {
        self.init(
            id: remote.id,
            name: remote.name,
            latitude: remote.latitude,
            longitude: remote.longitude,
            address: remote.address ?? "",
            phoneNumber: remote.phone,
            websiteURLString: remote.website,
            openingHours: remote.openingHours,
            scheduleNotes: remote.scheduleNotes,
            publicNotes: remote.publicNotes,
            schedule: remote.hoursSchedule
        )
    }
}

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

    func fetchShops() async throws -> [RemoteShop] {
        try await get("rest/v1/community_shops",
                      queryItems: [
                        URLQueryItem(name: "select", value: "*"),
                        URLQueryItem(name: "order", value: "created_at.desc")
                      ])
    }

    private func get<T: Decodable & Sendable>(_ path: String,
                                              queryItems: [URLQueryItem],
                                              token: String? = nil) async throws -> T {
        var request = try makeRequest(path: path, queryItems: queryItems, token: token)
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func makeRequest(path: String,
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
    private func authorizedToken() async throws -> String {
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

    private func validate(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard (200..<300).contains(http.statusCode) else {
            let message = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw SupabaseError.requestFailed(http.statusCode, message)
        }
    }

    func fetchReports(shopIDs: [String]) async throws -> [RemoteShopReport] {
        guard isConfigured else { throw SupabaseError.notConfigured }
        let unique = Array(Set(shopIDs)).filter { !$0.isEmpty }
        guard !unique.isEmpty else { return [] }

        var reports: [RemoteShopReport] = []
        var start = 0
        while start < unique.count {
            let end = min(start + 40, unique.count)
            let chunk = unique[start..<end].map {
                "\"\($0.replacingOccurrences(of: "\"", with: ""))\""
            }
            let filter = "in.(\(chunk.joined(separator: ",")))"
            let page: [RemoteShopReport] = try await get(
                "rest/v1/shop_reports",
                queryItems: [
                    URLQueryItem(name: "select", value: "*"),
                    URLQueryItem(name: "shop_id", value: filter)
                ]
            )
            reports.append(contentsOf: page)
            start = end
        }
        return reports
    }

    func submitIssueReport(shopID: String,
                           shopName: String,
                           deviceID: String,
                           reason: String,
                           note: String?) async throws {
        let token = try await authorizedToken()
        var request = try makeRequest(path: "rest/v1/shop_issue_reports",
                                      queryItems: [],
                                      token: token)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        request.httpBody = try JSONEncoder().encode(
            NewShopIssueReport(shopID: shopID,
                               shopName: shopName,
                               deviceID: deviceID,
                               reason: reason,
                               note: note)
        )

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
    }

    func upsertShop(_ shop: Shop) async throws {
        let token = try await authorizedToken()
        var request = try makeRequest(
            path: "rest/v1/community_shops",
            queryItems: [URLQueryItem(name: "on_conflict", value: "id")],
            token: token
        )
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("resolution=merge-duplicates,return=minimal", forHTTPHeaderField: "Prefer")
        request.httpBody = try JSONEncoder().encode(NewRemoteShop(shop: shop))

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
    }

    func submitReport(_ report: NewShopReport) async throws {
        let token = try await authorizedToken()
        var request = try makeRequest(
            path: "rest/v1/shop_reports",
            queryItems: [URLQueryItem(name: "on_conflict", value: "shop_id,user_id")],
            token: token
        )
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("resolution=merge-duplicates,return=minimal", forHTTPHeaderField: "Prefer")
        request.httpBody = try JSONEncoder().encode(report)

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
    }

    // MARK: - Profiles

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

    // MARK: - Shop photos

    func fetchPhotos(shopID: String, limit: Int = 40) async throws -> [RemoteShopPhoto] {
        try await get(
            "rest/v1/shop_photos",
            queryItems: [
                URLQueryItem(name: "select", value: "*"),
                URLQueryItem(name: "shop_id", value: "eq.\(shopID)"),
                URLQueryItem(name: "order", value: "created_at.desc"),
                URLQueryItem(name: "limit", value: "\(limit)")
            ]
        )
    }

    func fetchRecentPhotos(limit: Int = 60) async throws -> [RemoteShopPhoto] {
        try await get(
            "rest/v1/shop_photos",
            queryItems: [
                URLQueryItem(name: "select", value: "*"),
                URLQueryItem(name: "order", value: "created_at.desc"),
                URLQueryItem(name: "limit", value: "\(limit)")
            ]
        )
    }

    func uploadShopPhoto(shop: Shop,
                         jpegData: Data,
                         caption: String?) async throws -> RemoteShopPhoto {
        let token = try await authorizedToken()

        guard let userID = AuthTokenStore.shared.userID else {
            throw SupabaseError.notSignedIn
        }

        let storagePath = "\(userID.uuidString.lowercased())/\(UUID().uuidString.lowercased()).jpg"
        guard let storageURL = URL(
            string: "\(SupabaseConfig.projectURL)/storage/v1/object/shop-photos/\(storagePath)"
        ) else {
            throw SupabaseError.invalidURL
        }

        var upload = URLRequest(url: storageURL)
        upload.httpMethod = "POST"
        upload.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        upload.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        upload.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        upload.setValue("false", forHTTPHeaderField: "x-upsert")
        upload.httpBody = jpegData

        let (uploadData, uploadResponse) = try await URLSession.shared.data(for: upload)
        try validate(response: uploadResponse, data: uploadData)

        let trimmed = caption?.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = (trimmed?.isEmpty ?? true) ? nil : trimmed

        do {
            var request = try makeRequest(path: "rest/v1/shop_photos",
                                          queryItems: [],
                                          token: token)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("return=representation", forHTTPHeaderField: "Prefer")
            request.httpBody = try JSONEncoder().encode(
                NewShopPhoto(shopID: shop.id,
                             shopName: shop.name,
                             shopAddress: shop.address,
                             shopLatitude: shop.latitude,
                             shopLongitude: shop.longitude,
                             storagePath: storagePath,
                             caption: note)
            )

            let (data, response) = try await URLSession.shared.data(for: request)
            try validate(response: response, data: data)

            let rows = try JSONDecoder().decode([RemoteShopPhoto].self, from: data)
            guard let row = rows.first else {
                throw SupabaseError.requestFailed(500, "Photo was uploaded but not saved.")
            }
            return row
        } catch {
            try? await deleteStorageObject(path: storagePath, token: token)
            throw error
        }
    }

    func deleteShopPhoto(_ photo: ShopPhoto) async throws {
        let token = try await authorizedToken()

        var request = try makeRequest(
            path: "rest/v1/shop_photos",
            queryItems: [URLQueryItem(name: "id", value: "eq.\(photo.id)")],
            token: token
        )
        request.httpMethod = "DELETE"

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)

        try? await deleteStorageObject(path: photo.storagePath, token: token)
    }

    private func deleteStorageObject(path: String, token: String) async throws {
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

    func fetchPhotoLikes(photoIDs: [String]) async throws -> [RemotePhotoLike] {
        let unique = Array(Set(photoIDs)).filter { !$0.isEmpty }
        guard !unique.isEmpty else { return [] }

        var likes: [RemotePhotoLike] = []
        var start = 0

        while start < unique.count {
            let end = min(start + 50, unique.count)
            let chunk = unique[start..<end].map {
                "\"\($0.replacingOccurrences(of: "\"", with: ""))\""
            }
            let page: [RemotePhotoLike] = try await get(
                "rest/v1/shop_photo_likes",
                queryItems: [
                    URLQueryItem(name: "select", value: "photo_id,user_id"),
                    URLQueryItem(name: "photo_id", value: "in.(\(chunk.joined(separator: ",")))")
                ]
            )
            likes.append(contentsOf: page)
            start = end
        }

        return likes
    }

    func addPhotoLike(photoID: String) async throws {
        let token = try await authorizedToken()
        var request = try makeRequest(path: "rest/v1/shop_photo_likes",
                                      queryItems: [],
                                      token: token)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        request.httpBody = try JSONEncoder().encode(NewPhotoLike(photoID: photoID))

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
    }

    func removePhotoLike(photoID: String) async throws {
        let token = try await authorizedToken()
        guard let userID = AuthTokenStore.shared.userID else {
            throw SupabaseError.notSignedIn
        }

        var request = try makeRequest(
            path: "rest/v1/shop_photo_likes",
            queryItems: [
                URLQueryItem(name: "photo_id", value: "eq.\(photoID)"),
                URLQueryItem(name: "user_id", value: "eq.\(userID.uuidString.lowercased())")
            ],
            token: token
        )
        request.httpMethod = "DELETE"

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
    }

    func fetchPhotoComments(photoID: String) async throws -> [RemotePhotoComment] {
        try await get(
            "rest/v1/shop_photo_comments",
            queryItems: [
                URLQueryItem(name: "select", value: "*"),
                URLQueryItem(name: "photo_id", value: "eq.\(photoID)"),
                URLQueryItem(name: "order", value: "created_at.asc")
            ]
        )
    }

    func addPhotoComment(photoID: String,
                         body: String,
                         authorName: String) async throws -> RemotePhotoComment {
        let token = try await authorizedToken()
        var request = try makeRequest(path: "rest/v1/shop_photo_comments",
                                      queryItems: [],
                                      token: token)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("return=representation", forHTTPHeaderField: "Prefer")
        request.httpBody = try JSONEncoder().encode(
            NewPhotoComment(photoID: photoID,
                            authorName: authorName,
                            body: body)
        )

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)

        let rows = try JSONDecoder().decode([RemotePhotoComment].self, from: data)
        guard let row = rows.first else {
            throw SupabaseError.requestFailed(500, "Comment was not saved.")
        }
        return row
    }

    func deletePhotoComment(id: String) async throws {
        let token = try await authorizedToken()
        var request = try makeRequest(
            path: "rest/v1/shop_photo_comments",
            queryItems: [URLQueryItem(name: "id", value: "eq.\(id)")],
            token: token
        )
        request.httpMethod = "DELETE"

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
    }

    func submitPhotoReport(photoID: String,
                           reason: String,
                           note: String?) async throws {
        let token = try await authorizedToken()
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let noteValue = (trimmed?.isEmpty ?? true) ? nil : trimmed

        var request = try makeRequest(path: "rest/v1/shop_photo_reports",
                                      queryItems: [],
                                      token: token)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("resolution=merge-duplicates,return=minimal",
                         forHTTPHeaderField: "Prefer")
        request.httpBody = try JSONEncoder().encode(
            NewPhotoReport(photoID: photoID,
                           reason: reason,
                           note: noteValue)
        )

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
    }

    func fetchPhotoReports() async throws -> [RemotePhotoReport] {
        let token = try await authorizedToken()
        return try await get(
            "rest/v1/shop_photo_reports",
            queryItems: [
                URLQueryItem(name: "select", value: "*"),
                URLQueryItem(name: "order", value: "created_at.desc")
            ],
            token: token
        )
    }

    func fetchPhotosByIDs(_ ids: [String]) async throws -> [RemoteShopPhoto] {
        let unique = Array(Set(ids)).filter { !$0.isEmpty }
        guard !unique.isEmpty else { return [] }

        let token = try await authorizedToken()
        var photos: [RemoteShopPhoto] = []
        var start = 0

        while start < unique.count {
            let end = min(start + 50, unique.count)
            let chunk = unique[start..<end].map { "\"\($0)\"" }
            let page: [RemoteShopPhoto] = try await get(
                "rest/v1/shop_photos",
                queryItems: [
                    URLQueryItem(name: "select", value: "*"),
                    URLQueryItem(name: "id", value: "in.(\(chunk.joined(separator: ",")))")
                ],
                token: token
            )
            photos.append(contentsOf: page)
            start = end
        }

        return photos
    }

    func setPhotoHidden(photoID: String, hidden: Bool) async throws {
        let token = try await authorizedToken()
        var request = try makeRequest(
            path: "rest/v1/shop_photos",
            queryItems: [URLQueryItem(name: "id", value: "eq.\(photoID)")],
            token: token
        )
        request.httpMethod = "PATCH"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        request.httpBody = try JSONEncoder().encode(PhotoHiddenUpdate(isHidden: hidden))

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
    }

    // MARK: - Boards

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

    // MARK: - Pinterest

    func isPinterestConnected() async throws -> Bool {
        let token = try await authorizedToken()
        var request = try makeRequest(path: "rest/v1/rpc/pinterest_connected",
                                      queryItems: [],
                                      token: token)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("{}".utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
        return try JSONDecoder().decode(Bool.self, from: data)
    }

    func startPinterestOAuth() async throws -> URL {
        let response: PinterestStartResponse = try await callFunction("pinterest-start")
        guard let url = URL(string: response.url) else {
            throw SupabaseError.invalidURL
        }
        return url
    }

    func exportBoardToPinterest(name: String,
                                description: String?,
                                photoIDs: [String],
                                isPublic: Bool) async throws -> PinterestExportResult {
        try await callFunction(
            "pinterest-export",
            body: [
                "name": name,
                "description": description ?? "",
                "photoIDs": photoIDs,
                "isPublic": isPublic
            ]
        )
    }

    func disconnectPinterest() async throws {
        let _: PinterestDisconnectResponse = try await callFunction("pinterest-disconnect")
    }

    private func callFunction<T: Decodable>(_ name: String,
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

    func submitEditSuggestion(shop: Shop,
                              payload: SuggestedShopPayload,
                              note: String?) async throws {
        let token = try await authorizedToken()
        var request = try makeRequest(path: "rest/v1/shop_edit_suggestions",
                                      queryItems: [],
                                      token: token)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        request.httpBody = try JSONEncoder().encode(
            NewEditSuggestion(shopID: shop.id,
                              shopName: shop.name,
                              payload: payload,
                              note: note)
        )

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
    }

    func fetchEditSuggestions(status: String = "pending") async throws -> [RemoteEditSuggestion] {
        let token = try await authorizedToken()
        return try await get(
            "rest/v1/shop_edit_suggestions",
            queryItems: [
                URLQueryItem(name: "select", value: "*"),
                URLQueryItem(name: "status", value: "eq.\(status)"),
                URLQueryItem(name: "order", value: "created_at.desc")
            ],
            token: token
        )
    }

    func approveEditSuggestion(_ suggestion: ShopEditSuggestion) async throws {
        try await upsertShop(suggestion.payload.shop)
        try await reviewEditSuggestion(id: suggestion.id, status: "approved")
    }

    func rejectEditSuggestion(_ suggestion: ShopEditSuggestion) async throws {
        try await reviewEditSuggestion(id: suggestion.id, status: "rejected")
    }

    private func reviewEditSuggestion(id: String, status: String) async throws {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        var body: [String: Any] = [
            "status": status,
            "reviewed_at": formatter.string(from: Date())
        ]
        if let userID = AuthTokenStore.shared.userID {
            body["reviewed_by"] = userID.uuidString.lowercased()
        }

        try await patchRows(path: "rest/v1/shop_edit_suggestions",
                            id: id,
                            body: body)
    }

    // MARK: - Issue reports (admin)

    func fetchIssueReports(status: String = "pending") async throws -> [RemoteIssueReport] {
        let token = try await authorizedToken()
        return try await get(
            "rest/v1/shop_issue_reports",
            queryItems: [
                URLQueryItem(name: "select", value: "*"),
                URLQueryItem(name: "status", value: "eq.\(status)"),
                URLQueryItem(name: "order", value: "created_at.desc")
            ],
            token: token
        )
    }

    func reviewIssueReport(id: String, status: String) async throws {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        var body: [String: Any] = [
            "status": status,
            "reviewed_at": formatter.string(from: Date())
        ]
        if let userID = AuthTokenStore.shared.userID {
            body["reviewed_by"] = userID.uuidString.lowercased()
        }

        try await patchRows(path: "rest/v1/shop_issue_reports",
                            id: id,
                            body: body)
    }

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

    // MARK: - Admin analytics

    func fetchAdminStats() async throws -> AdminDashboardStats {
        let token = try await authorizedToken()
        var request = try makeRequest(path: "rest/v1/rpc/admin_dashboard_stats",
                                      queryItems: [],
                                      token: token)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("{}".utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
        return try JSONDecoder().decode(AdminDashboardStats.self, from: data)
    }

    // MARK: - Wishlist / shopping / prices

    func fetchWishlist() async throws -> [RemoteWishlistItem] {
        let token = try await authorizedToken()
        return try await get(
            "rest/v1/wishlist_items",
            queryItems: [
                URLQueryItem(name: "select", value: "*"),
                URLQueryItem(name: "order", value: "is_fulfilled.asc,created_at.desc")
            ],
            token: token
        )
    }

    func addWishlistItem(title: String,
                         note: String?,
                         categoryID: String?,
                         shopID: String?,
                         targetPrice: Double?,
                         currency: String,
                         photoPath: String?,
                         referenceURL: String?,
                         referencePageURL: String?) async throws -> RemoteWishlistItem {
        let token = try await authorizedToken()
        var request = try makeRequest(path: "rest/v1/wishlist_items",
                                      queryItems: [],
                                      token: token)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("return=representation", forHTTPHeaderField: "Prefer")
        request.httpBody = try JSONEncoder().encode(
            NewWishlistItem(title: title,
                            note: note,
                            categoryID: categoryID,
                            shopID: shopID,
                            targetPrice: targetPrice,
                            currency: currency,
                            photoPath: photoPath,
                            referenceURL: referenceURL,
                            referencePageURL: referencePageURL)
        )

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
        let rows = try JSONDecoder().decode([RemoteWishlistItem].self, from: data)
        guard let row = rows.first else {
            throw SupabaseError.requestFailed(500, "Wishlist item was not saved.")
        }
        return row
    }

    func setWishlistFulfilled(id: String, fulfilled: Bool) async throws {
        try await patchRows(path: "rest/v1/wishlist_items",
                            id: id,
                            body: ["is_fulfilled": fulfilled])
    }

    func deleteWishlistItem(id: String, photoPath: String?) async throws {
        let token = try await authorizedToken()
        var request = try makeRequest(
            path: "rest/v1/wishlist_items",
            queryItems: [URLQueryItem(name: "id", value: "eq.\(id)")],
            token: token
        )
        request.httpMethod = "DELETE"

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)

        if let photoPath {
            try? await deleteStorageObject(path: photoPath, token: token)
        }
    }

    func fetchShoppingList() async throws -> [RemoteShoppingItem] {
        let token = try await authorizedToken()
        return try await get(
            "rest/v1/shopping_list_items",
            queryItems: [
                URLQueryItem(name: "select", value: "*"),
                URLQueryItem(name: "order", value: "is_checked.asc,created_at.desc")
            ],
            token: token
        )
    }

    func addShoppingItem(title: String,
                         quantity: Int,
                         categoryID: String?,
                         estimatedPrice: Double?,
                         currency: String,
                         actualPrice: Double? = nil,
                         spentAt: Date? = nil,
                         shopName: String? = nil,
                         purchaseNote: String? = nil,
                         isChecked: Bool = false) async throws -> RemoteShoppingItem {
        let token = try await authorizedToken()
        var request = try makeRequest(path: "rest/v1/shopping_list_items",
                                      queryItems: [],
                                      token: token)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("return=representation", forHTTPHeaderField: "Prefer")
        request.httpBody = try JSONEncoder().encode(
            NewShoppingItem(title: title,
                            quantity: quantity,
                            categoryID: categoryID,
                            estimatedPrice: estimatedPrice,
                            currency: currency,
                            actualPrice: actualPrice,
                            spentAt: spentAt,
                            shopName: shopName,
                            purchaseNote: purchaseNote,
                            isChecked: isChecked)
        )

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
        let rows = try JSONDecoder().decode([RemoteShoppingItem].self, from: data)
        guard let row = rows.first else {
            throw SupabaseError.requestFailed(500, "Shopping item was not saved.")
        }
        return row
    }

    func setShoppingItemChecked(id: String, checked: Bool) async throws {
        try await patchRows(path: "rest/v1/shopping_list_items",
                            id: id,
                            body: ["is_checked": checked])
    }

    func deleteShoppingItem(id: String) async throws {
        try await deleteRow(path: "rest/v1/shopping_list_items", id: id)
    }

    func fetchPriceEntries(limit: Int = 100) async throws -> [RemotePriceEntry] {
        let token = try await authorizedToken()
        return try await get(
            "rest/v1/price_entries",
            queryItems: [
                URLQueryItem(name: "select", value: "*"),
                URLQueryItem(name: "order", value: "created_at.desc"),
                URLQueryItem(name: "limit", value: "\(limit)")
            ],
            token: token
        )
    }

    func addPriceEntry(shopID: String?,
                       shopName: String?,
                       itemName: String,
                       price: Double,
                       currency: String,
                       note: String?,
                       wishlistItemID: String?) async throws -> RemotePriceEntry {
        let token = try await authorizedToken()
        var request = try makeRequest(path: "rest/v1/price_entries",
                                      queryItems: [],
                                      token: token)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("return=representation", forHTTPHeaderField: "Prefer")
        request.httpBody = try JSONEncoder().encode(
            NewPriceEntry(shopID: shopID,
                          shopName: shopName,
                          itemName: itemName,
                          price: price,
                          currency: currency,
                          note: note,
                          wishlistItemID: wishlistItemID)
        )

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
        let rows = try JSONDecoder().decode([RemotePriceEntry].self, from: data)
        guard let row = rows.first else {
            throw SupabaseError.requestFailed(500, "Price entry was not saved.")
        }
        return row
    }

    func deletePriceEntry(id: String) async throws {
        try await deleteRow(path: "rest/v1/price_entries", id: id)
    }

    private func patchRows(path: String,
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

    private func deleteRow(path: String, id: String) async throws {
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

    func uploadWishlistPhoto(jpegData: Data) async throws -> String {
        let token = try await authorizedToken()
        guard let userID = AuthTokenStore.shared.userID else {
            throw SupabaseError.notSignedIn
        }

        let storagePath = "\(userID.uuidString.lowercased())/wishlist/\(UUID().uuidString.lowercased()).jpg"
        guard let url = URL(
            string: "\(SupabaseConfig.projectURL)/storage/v1/object/shop-photos/\(storagePath)"
        ) else {
            throw SupabaseError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        request.setValue("false", forHTTPHeaderField: "x-upsert")
        request.httpBody = jpegData

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
        return storagePath
    }

    func updateWishlistPhoto(id: String, photoPath: String?) async throws {
        try await patchRows(
            path: "rest/v1/wishlist_items",
            id: id,
            body: [
                "photo_path": photoPath ?? NSNull(),
                "reference_url": NSNull(),
                "reference_page_url": NSNull()
            ]
        )
    }

    func updateWishlistReference(id: String,
                                 imageURL: String,
                                 pageURL: String?) async throws {
        try await patchRows(
            path: "rest/v1/wishlist_items",
            id: id,
            body: [
                "photo_path": NSNull(),
                "reference_url": imageURL,
                "reference_page_url": pageURL ?? NSNull()
            ]
        )
    }

    func deleteWishlistPhoto(path: String) async {
        let token = try? await authorizedToken()
        guard let token else { return }
        try? await deleteStorageObject(path: path, token: token)
    }

    func recordShoppingSpend(id: String,
                             amount: Double,
                             shopName: String?,
                             note: String?,
                             spentAt: Date) async throws {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        try await patchRows(
            path: "rest/v1/shopping_list_items",
            id: id,
            body: [
                "actual_price": amount,
                "shop_name": shopName ?? NSNull(),
                "purchase_note": note ?? NSNull(),
                "spent_at": formatter.string(from: spentAt),
                "is_checked": true
            ]
        )
    }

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

struct RemoteShopPhoto: Codable, Identifiable, Sendable {
    let id: String
    let shopID: String
    let shopName: String?
    let shopAddress: String?
    let shopLatitude: Double?
    let shopLongitude: Double?
    let userID: String?
    let storagePath: String
    let caption: String?
    let createdAt: String?
    let isHidden: Bool?

    enum CodingKeys: String, CodingKey {
        case id, caption
        case shopID = "shop_id"
        case shopName = "shop_name"
        case shopAddress = "shop_address"
        case shopLatitude = "shop_latitude"
        case shopLongitude = "shop_longitude"
        case userID = "user_id"
        case storagePath = "storage_path"
        case createdAt = "created_at"
        case isHidden = "is_hidden"
    }
}

extension ShopPhoto {
    init(remote: RemoteShopPhoto) {
        self.init(
            id: remote.id,
            shopID: remote.shopID,
            shopName: remote.shopName,
            shopAddress: remote.shopAddress,
            shopLatitude: remote.shopLatitude,
            shopLongitude: remote.shopLongitude,
            userID: remote.userID ?? "",
            storagePath: remote.storagePath,
            caption: remote.caption,
            createdAt: Self.parseDate(remote.createdAt),
            isHidden: remote.isHidden ?? false
        )
    }

    private static func parseDate(_ value: String?) -> Date {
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

private struct NewShopPhoto: Encodable {
    let shopID: String
    let shopName: String?
    let shopAddress: String?
    let shopLatitude: Double?
    let shopLongitude: Double?
    let storagePath: String
    let caption: String?

    enum CodingKeys: String, CodingKey {
        case caption
        case shopID = "shop_id"
        case shopName = "shop_name"
        case shopAddress = "shop_address"
        case shopLatitude = "shop_latitude"
        case shopLongitude = "shop_longitude"
        case storagePath = "storage_path"
    }
}

struct RemotePhotoLike: Codable, Sendable {
    let photoID: String
    let userID: String

    enum CodingKeys: String, CodingKey {
        case photoID = "photo_id"
        case userID = "user_id"
    }
}

struct RemotePhotoComment: Codable, Identifiable, Sendable {
    let id: String
    let photoID: String
    let userID: String?
    let authorName: String?
    let body: String
    let createdAt: String?

    enum CodingKeys: String, CodingKey {
        case id, body
        case photoID = "photo_id"
        case userID = "user_id"
        case authorName = "author_name"
        case createdAt = "created_at"
    }
}

extension ShopPhotoComment {
    init(remote: RemotePhotoComment) {
        self.init(
            id: remote.id,
            photoID: remote.photoID,
            userID: remote.userID ?? "",
            authorName: remote.authorName,
            body: remote.body,
            createdAt: SupabaseTimestamp.parse(remote.createdAt)
        )
    }
}

struct RemotePhotoReport: Codable, Identifiable, Sendable {
    let id: String
    let photoID: String
    let reporterID: String?
    let reason: String
    let note: String?
    let createdAt: String?

    enum CodingKeys: String, CodingKey {
        case id, reason, note
        case photoID = "photo_id"
        case reporterID = "reporter_id"
        case createdAt = "created_at"
    }
}

extension PhotoReport {
    init(remote: RemotePhotoReport) {
        self.init(
            id: remote.id,
            photoID: remote.photoID,
            reporterID: remote.reporterID ?? "",
            reason: remote.reason,
            note: remote.note,
            createdAt: SupabaseTimestamp.parse(remote.createdAt)
        )
    }
}

private enum SupabaseTimestamp {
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

private struct NewPhotoLike: Encodable {
    let photoID: String
    enum CodingKeys: String, CodingKey { case photoID = "photo_id" }
}

private struct NewPhotoComment: Encodable {
    let photoID: String
    let authorName: String
    let body: String

    enum CodingKeys: String, CodingKey {
        case body
        case photoID = "photo_id"
        case authorName = "author_name"
    }
}

private struct NewPhotoReport: Encodable {
    let photoID: String
    let reason: String
    let note: String?

    enum CodingKeys: String, CodingKey {
        case reason, note
        case photoID = "photo_id"
    }
}

private struct PhotoHiddenUpdate: Encodable {
    let isHidden: Bool
    enum CodingKeys: String, CodingKey { case isHidden = "is_hidden" }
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

struct PinterestStartResponse: Decodable, Sendable {
    let url: String
}

struct PinterestExportResult: Decodable, Sendable {
    let boardID: String?
    let created: Int?
    let failed: Int?
    let total: Int?

    enum CodingKeys: String, CodingKey {
        case created, failed, total
        case boardID = "boardID"
    }
}

struct PinterestDisconnectResponse: Decodable, Sendable {
    let ok: Bool?
}

struct RemoteWishlistItem: Codable, Identifiable, Sendable {
    let id: String
    let userID: String?
    let title: String
    let note: String?
    let categoryID: String?
    let shopID: String?
    let targetPrice: Double?
    let currency: String?
    let isFulfilled: Bool?
    let photoPath: String?
    let referenceURL: String?
    let referencePageURL: String?
    let createdAt: String?
    let updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case id, title, note, currency
        case userID = "user_id"
        case categoryID = "category_id"
        case shopID = "shop_id"
        case targetPrice = "target_price"
        case isFulfilled = "is_fulfilled"
        case photoPath = "photo_path"
        case referenceURL = "reference_url"
        case referencePageURL = "reference_page_url"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

extension WishlistItem {
    init(remote: RemoteWishlistItem) {
        self.init(
            id: remote.id,
            userID: remote.userID ?? "",
            title: remote.title,
            note: remote.note,
            categoryID: remote.categoryID,
            shopID: remote.shopID,
            targetPrice: remote.targetPrice,
            currency: remote.currency ?? "USD",
            isFulfilled: remote.isFulfilled ?? false,
            photoPath: remote.photoPath,
            referenceURL: remote.referenceURL,
            referencePageURL: remote.referencePageURL,
            createdAt: SupabaseTimestamp.parse(remote.createdAt),
            updatedAt: SupabaseTimestamp.parse(remote.updatedAt)
        )
    }
}

struct RemoteShoppingItem: Codable, Identifiable, Sendable {
    let id: String
    let userID: String?
    let title: String
    let quantity: Int?
    let categoryID: String?
    let estimatedPrice: Double?
    let currency: String?
    let isChecked: Bool?
    let actualPrice: Double?
    let spentAt: String?
    let shopName: String?
    let purchaseNote: String?
    let createdAt: String?
    let updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case id, title, quantity, currency
        case userID = "user_id"
        case categoryID = "category_id"
        case estimatedPrice = "estimated_price"
        case isChecked = "is_checked"
        case actualPrice = "actual_price"
        case spentAt = "spent_at"
        case shopName = "shop_name"
        case purchaseNote = "purchase_note"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

extension ShoppingListItem {
    init(remote: RemoteShoppingItem) {
        self.init(
            id: remote.id,
            userID: remote.userID ?? "",
            title: remote.title,
            quantity: remote.quantity ?? 1,
            categoryID: remote.categoryID,
            estimatedPrice: remote.estimatedPrice,
            currency: remote.currency ?? "USD",
            isChecked: remote.isChecked ?? false,
            actualPrice: remote.actualPrice,
            spentAt: remote.spentAt.flatMap { SupabaseTimestamp.parseOptional($0) },
            shopName: remote.shopName,
            purchaseNote: remote.purchaseNote,
            createdAt: SupabaseTimestamp.parse(remote.createdAt),
            updatedAt: SupabaseTimestamp.parse(remote.updatedAt)
        )
    }
}

struct RemotePriceEntry: Codable, Identifiable, Sendable {
    let id: String
    let userID: String?
    let shopID: String?
    let shopName: String?
    let itemName: String
    let price: Double
    let currency: String?
    let note: String?
    let wishlistItemID: String?
    let createdAt: String?

    enum CodingKeys: String, CodingKey {
        case id, price, currency, note
        case userID = "user_id"
        case shopID = "shop_id"
        case shopName = "shop_name"
        case itemName = "item_name"
        case wishlistItemID = "wishlist_item_id"
        case createdAt = "created_at"
    }
}

extension PriceEntry {
    init(remote: RemotePriceEntry) {
        self.init(
            id: remote.id,
            userID: remote.userID ?? "",
            shopID: remote.shopID,
            shopName: remote.shopName,
            itemName: remote.itemName,
            price: remote.price,
            currency: remote.currency ?? "USD",
            note: remote.note,
            wishlistItemID: remote.wishlistItemID,
            createdAt: SupabaseTimestamp.parse(remote.createdAt)
        )
    }
}

private struct NewWishlistItem: Encodable {
    let title: String
    let note: String?
    let categoryID: String?
    let shopID: String?
    let targetPrice: Double?
    let currency: String
    let photoPath: String?
    let referenceURL: String?
    let referencePageURL: String?

    enum CodingKeys: String, CodingKey {
        case title, note, currency
        case categoryID = "category_id"
        case shopID = "shop_id"
        case targetPrice = "target_price"
        case photoPath = "photo_path"
        case referenceURL = "reference_url"
        case referencePageURL = "reference_page_url"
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

private struct NewShoppingItem: Encodable {
    let title: String
    let quantity: Int
    let categoryID: String?
    let estimatedPrice: Double?
    let currency: String
    let actualPrice: Double?
    let spentAt: Date?
    let shopName: String?
    let purchaseNote: String?
    let isChecked: Bool

    enum CodingKeys: String, CodingKey {
        case title, quantity, currency
        case categoryID = "category_id"
        case estimatedPrice = "estimated_price"
        case actualPrice = "actual_price"
        case spentAt = "spent_at"
        case shopName = "shop_name"
        case purchaseNote = "purchase_note"
        case isChecked = "is_checked"
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(title, forKey: .title)
        try container.encode(quantity, forKey: .quantity)
        try container.encode(categoryID, forKey: .categoryID)
        try container.encode(estimatedPrice, forKey: .estimatedPrice)
        try container.encode(currency, forKey: .currency)
        try container.encode(actualPrice, forKey: .actualPrice)
        try container.encode(shopName, forKey: .shopName)
        try container.encode(purchaseNote, forKey: .purchaseNote)
        try container.encode(isChecked, forKey: .isChecked)

        if let spentAt {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            try container.encode(formatter.string(from: spentAt), forKey: .spentAt)
        } else {
            try container.encodeNil(forKey: .spentAt)
        }
    }
}

private struct NewPriceEntry: Encodable {
    let shopID: String?
    let shopName: String?
    let itemName: String
    let price: Double
    let currency: String
    let note: String?
    let wishlistItemID: String?

    enum CodingKeys: String, CodingKey {
        case price, currency, note
        case shopID = "shop_id"
        case shopName = "shop_name"
        case itemName = "item_name"
        case wishlistItemID = "wishlist_item_id"
    }
}

struct RemoteEditSuggestion: Codable, Identifiable, Sendable {
    let id: String
    let shopID: String
    let shopName: String?
    let userID: String?
    let payload: SuggestedShopPayload
    let note: String?
    let status: String
    let createdAt: String?

    enum CodingKeys: String, CodingKey {
        case id, payload, note, status
        case shopID = "shop_id"
        case shopName = "shop_name"
        case userID = "user_id"
        case createdAt = "created_at"
    }
}

extension ShopEditSuggestion {
    init(remote: RemoteEditSuggestion) {
        self.init(
            id: remote.id,
            shopID: remote.shopID,
            shopName: remote.shopName,
            userID: remote.userID ?? "",
            payload: remote.payload,
            note: remote.note,
            status: remote.status,
            createdAt: SupabaseTimestamp.parse(remote.createdAt)
        )
    }
}

private struct NewEditSuggestion: Encodable {
    let shopID: String
    let shopName: String?
    let payload: SuggestedShopPayload
    let note: String?

    enum CodingKeys: String, CodingKey {
        case payload, note
        case shopID = "shop_id"
        case shopName = "shop_name"
    }
}

struct RemoteIssueReport: Codable, Identifiable, Sendable {
    let id: String
    let shopID: String
    let shopName: String?
    let userID: String?
    let reason: String
    let note: String?
    let status: String
    let createdAt: String?
    let reviewedAt: String?

    enum CodingKeys: String, CodingKey {
        case id, reason, note, status
        case shopID = "shop_id"
        case shopName = "shop_name"
        case userID = "user_id"
        case createdAt = "created_at"
        case reviewedAt = "reviewed_at"
    }
}

extension ShopIssueReport {
    init(remote: RemoteIssueReport) {
        self.init(
            id: remote.id,
            shopID: remote.shopID,
            shopName: remote.shopName,
            userID: remote.userID ?? "",
            reason: remote.reason,
            note: remote.note,
            status: remote.status,
            createdAt: SupabaseTimestamp.parse(remote.createdAt),
            reviewedAt: remote.reviewedAt.flatMap { SupabaseTimestamp.parseOptional($0) }
        )
    }
}

struct RemoteShopReport: Codable, Identifiable, Sendable {
    let id: String
    let shopID: String
    let deviceID: String?
    let userID: String?
    let rating: Int?
    let priceTier: String?
    let categories: [String]?
    let amenities: [String]?

    enum CodingKeys: String, CodingKey {
        case id, rating, categories, amenities
        case shopID = "shop_id"
        case deviceID = "device_id"
        case userID = "user_id"
        case priceTier = "price_tier"
    }
}

extension ShopReport {
    init(remote: RemoteShopReport) {
        self.init(id: remote.id,
                  shopID: remote.shopID,
                  deviceID: remote.deviceID,
                  userID: remote.userID,
                  rating: remote.rating,
                  priceTier: remote.priceTier.flatMap(ShopPriceTier.init(rawValue:)),
                  categories: remote.categories ?? [],
                  amenities: remote.amenities ?? [])
    }
}

struct NewShopReport: Encodable, Sendable {
    let shopID: String
    let shopName: String
    let deviceID: String
    let rating: Int?
    let priceTier: String?
    let categories: [String]
    let amenities: [String]

    enum CodingKeys: String, CodingKey {
        case rating, categories, amenities
        case shopID = "shop_id"
        case shopName = "shop_name"
        case deviceID = "device_id"
        case priceTier = "price_tier"
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(shopID, forKey: .shopID)
        try container.encode(shopName, forKey: .shopName)
        try container.encode(deviceID, forKey: .deviceID)
        try container.encode(rating, forKey: .rating)
        try container.encode(priceTier, forKey: .priceTier)
        try container.encode(categories, forKey: .categories)
        try container.encode(amenities, forKey: .amenities)
    }
}

struct NewRemoteShop: Encodable, Sendable {
    let id: String
    let name: String
    let address: String?
    let latitude: Double
    let longitude: Double
    let phone: String?
    let website: String?
    let openingHours: String?
    let scheduleNotes: String?
    let publicNotes: String?
    let hoursSchedule: ShopSchedule?

    init(shop: Shop) {
        self.id = shop.id
        self.name = shop.name
        self.address = shop.address
        self.latitude = shop.latitude
        self.longitude = shop.longitude
        self.phone = shop.phoneNumber
        self.website = shop.websiteURLString
        self.openingHours = shop.openingHours
        self.scheduleNotes = shop.scheduleNotes
        self.publicNotes = shop.publicNotes
        self.hoursSchedule = shop.schedule
    }

    enum CodingKeys: String, CodingKey {
        case id, name, address, latitude, longitude, phone, website
        case openingHours = "opening_hours"
        case scheduleNotes = "schedule_notes"
        case publicNotes = "public_notes"
        case hoursSchedule = "hours_schedule"
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(address, forKey: .address)
        try container.encode(latitude, forKey: .latitude)
        try container.encode(longitude, forKey: .longitude)
        try container.encode(phone, forKey: .phone)
        try container.encode(website, forKey: .website)
        try container.encode(openingHours, forKey: .openingHours)
        try container.encode(scheduleNotes, forKey: .scheduleNotes)
        try container.encode(publicNotes, forKey: .publicNotes)
        try container.encode(hoursSchedule, forKey: .hoursSchedule)
    }
}

struct NewShopIssueReport: Encodable, Sendable {
    let shopID: String
    let shopName: String
    let deviceID: String
    let reason: String
    let note: String?

    enum CodingKeys: String, CodingKey {
        case reason, note
        case shopID = "shop_id"
        case shopName = "shop_name"
        case deviceID = "device_id"
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(shopID, forKey: .shopID)
        try container.encode(shopName, forKey: .shopName)
        try container.encode(deviceID, forKey: .deviceID)
        try container.encode(reason, forKey: .reason)
        try container.encode(note, forKey: .note)
    }
}
