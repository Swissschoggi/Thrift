import Foundation

extension SupabaseService {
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
    func reviewEditSuggestion(id: String, status: String) async throws {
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
