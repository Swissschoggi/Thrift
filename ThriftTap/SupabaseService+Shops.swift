import Foundation

extension SupabaseService {
    func fetchShops() async throws -> [RemoteShop] {
        try await get("rest/v1/community_shops",
                      queryItems: [
                        URLQueryItem(name: "select", value: "*"),
                        URLQueryItem(name: "order", value: "created_at.desc")
                      ])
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
}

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
