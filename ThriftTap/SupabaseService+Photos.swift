import Foundation

extension SupabaseService {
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
