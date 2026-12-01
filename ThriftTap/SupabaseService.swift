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

    enum CodingKeys: String, CodingKey {
        case id, name, address, latitude, longitude, phone, website
        case openingHours = "opening_hours"
        case scheduleNotes = "schedule_notes"
        case publicNotes = "public_notes"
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
            publicNotes: remote.publicNotes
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
                                              queryItems: [URLQueryItem]) async throws -> T {
        var request = try makeRequest(path: path, queryItems: queryItems)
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

        let bearer = token ?? AuthTokenStore.shared.accessToken ?? SupabaseConfig.anonKey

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
               Date().addingTimeInterval(60) >= expiresAt,
               let refreshed = try? await SupabaseAuthService.shared.refreshSession() {
                return refreshed.tokens.accessToken
            }
            return stored
        }

        if let refreshed = try? await SupabaseAuthService.shared.refreshSession() {
            return refreshed.tokens.accessToken
        }

        throw SupabaseError.notSignedIn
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
                URLQueryItem(name: "select", value: "id,display_name,avatar_url"),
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

    enum CodingKeys: String, CodingKey {
        case id
        case displayName = "display_name"
        case avatarURL = "avatar_url"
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
    let userID: String?
    let storagePath: String
    let caption: String?
    let createdAt: String?

    enum CodingKeys: String, CodingKey {
        case id, caption
        case shopID = "shop_id"
        case shopName = "shop_name"
        case userID = "user_id"
        case storagePath = "storage_path"
        case createdAt = "created_at"
    }
}

extension ShopPhoto {
    init(remote: RemoteShopPhoto) {
        self.init(
            id: remote.id,
            shopID: remote.shopID,
            shopName: remote.shopName,
            userID: remote.userID ?? "",
            storagePath: remote.storagePath,
            caption: remote.caption,
            createdAt: Self.parseDate(remote.createdAt)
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
    let storagePath: String
    let caption: String?

    enum CodingKeys: String, CodingKey {
        case caption
        case shopID = "shop_id"
        case shopName = "shop_name"
        case storagePath = "storage_path"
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
    }

    enum CodingKeys: String, CodingKey {
        case id, name, address, latitude, longitude, phone, website
        case openingHours = "opening_hours"
        case scheduleNotes = "schedule_notes"
        case publicNotes = "public_notes"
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
