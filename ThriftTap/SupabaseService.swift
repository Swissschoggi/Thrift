import Foundation

struct RemoteShop: Codable, Identifiable {
    let id: String
    let name: String
    let address: String?
    let latitude: Double
    let longitude: Double
    let phone: String?
    let website: String?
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
            websiteURLString: remote.website
        )
    }
}

enum SupabaseError: LocalizedError {
    case notConfigured
    case invalidURL
    case requestFailed(Int, String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "The community backend is not configured."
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

    private func get<T: Decodable>(_ path: String,
                                   queryItems: [URLQueryItem]) async throws -> T {
        var request = try makeRequest(path: path, queryItems: queryItems)
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func makeRequest(path: String,
                             queryItems: [URLQueryItem]) throws -> URLRequest {
        guard isConfigured else { throw SupabaseError.notConfigured }
        guard var components = URLComponents(string: "\(SupabaseConfig.projectURL)/\(path)") else {
            throw SupabaseError.invalidURL
        }
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }
        guard let url = components.url else { throw SupabaseError.invalidURL }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SupabaseConfig.anonKey)", forHTTPHeaderField: "Authorization")
        return request
    }

    private func validate(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard (200..<300).contains(http.statusCode) else {
            let message = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw SupabaseError.requestFailed(http.statusCode, message)
        }
    }
}
