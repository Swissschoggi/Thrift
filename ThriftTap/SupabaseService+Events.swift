import Foundation

extension SupabaseService {
    func fetchEvents() async throws -> [RemoteShopEvent] {
        try await get(
            "rest/v1/shop_events",
            queryItems: [
                URLQueryItem(name: "select", value: "*"),
                URLQueryItem(name: "order", value: "start_date.asc"),
                URLQueryItem(name: "limit", value: "200")
            ]
        )
    }

    func createEvent(_ event: ShopEvent) async throws -> RemoteShopEvent {
        let token = try await authorizedToken()
        var request = try makeRequest(path: "rest/v1/shop_events",
                                      queryItems: [],
                                      token: token)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("return=representation", forHTTPHeaderField: "Prefer")

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        request.httpBody = try encoder.encode(NewShopEvent(event: event))

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)

        let rows = try JSONDecoder().decode([RemoteShopEvent].self, from: data)
        guard let row = rows.first else {
            throw SupabaseError.requestFailed(500, "Event was not saved.")
        }
        return row
    }

    func deleteEvent(id: String) async throws {
        try await deleteRow(path: "rest/v1/shop_events", id: id)
    }
}

struct RemoteShopEvent: Codable, Identifiable, Sendable {
    let id: String
    let userID: String?
    let title: String
    let details: String?
    let kind: String?
    let latitude: Double
    let longitude: Double
    let locationName: String
    let address: String?
    let startDate: String?
    let endDate: String?
    let shopID: String?
    let shopName: String?
    let createdAt: String?

    enum CodingKeys: String, CodingKey {
        case id, title, details, kind, latitude, longitude, address
        case userID = "user_id"
        case locationName = "location_name"
        case startDate = "start_date"
        case endDate = "end_date"
        case shopID = "shop_id"
        case shopName = "shop_name"
        case createdAt = "created_at"
    }
}

extension ShopEvent {
    init(remote: RemoteShopEvent) {
        self.init(
            id: remote.id,
            userID: remote.userID,
            title: remote.title,
            details: remote.details,
            kind: remote.kind.flatMap(ShopEventKind.init(rawValue:)) ?? .popUp,
            latitude: remote.latitude,
            longitude: remote.longitude,
            locationName: remote.locationName,
            address: remote.address,
            startDate: SupabaseTimestamp.parse(remote.startDate),
            endDate: SupabaseTimestamp.parse(remote.endDate),
            shopID: remote.shopID,
            shopName: remote.shopName,
            createdAt: SupabaseTimestamp.parse(remote.createdAt)
        )
    }
}

private struct NewShopEvent: Encodable {
    let id: String
    let title: String
    let details: String?
    let kind: String
    let latitude: Double
    let longitude: Double
    let locationName: String
    let address: String?
    let startDate: Date
    let endDate: Date
    let shopID: String?
    let shopName: String?

    init(event: ShopEvent) {
        id = event.id
        title = event.title
        details = event.details
        kind = event.kind.rawValue
        latitude = event.latitude
        longitude = event.longitude
        locationName = event.locationName
        address = event.address
        startDate = event.startDate
        endDate = event.endDate
        shopID = event.shopID
        shopName = event.shopName
    }

    enum CodingKeys: String, CodingKey {
        case id, title, details, kind, latitude, longitude, address
        case locationName = "location_name"
        case startDate = "start_date"
        case endDate = "end_date"
        case shopID = "shop_id"
        case shopName = "shop_name"
    }
}
