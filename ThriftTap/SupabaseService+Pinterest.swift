import Foundation

extension SupabaseService {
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
