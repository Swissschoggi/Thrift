import Foundation

extension SupabaseService {
    func fetchGoogleMapsList(url: String) async throws -> GoogleMapsImportResult {
        let token = try await authorizedToken()
        guard let endpoint = URL(
            string: "\(SupabaseConfig.projectURL)/functions/v1/google-maps-list"
        ) else {
            throw SupabaseError.invalidURL
        }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["url": url])

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw GoogleMapsImportError(
                code: "server_error",
                serverMessage: "The import service returned an invalid response.",
                status: nil
            )
        }

        guard (200..<300).contains(http.statusCode) else {
            if let payload = try? JSONDecoder().decode(
                GoogleMapsImportErrorPayload.self,
                from: data
            ) {
                throw GoogleMapsImportError(
                    code: payload.error.code,
                    serverMessage: payload.error.message,
                    status: http.statusCode
                )
            }

            throw GoogleMapsImportError(
                code: "server_error",
                serverMessage: "The import service returned an error.",
                status: http.statusCode
            )
        }

        return try JSONDecoder().decode(GoogleMapsImportResult.self, from: data)
    }
}

struct GoogleMapsImportResult: Decodable, Identifiable, Sendable {
    let list: GoogleMapsImportList
    let places: [GoogleMapsImportPlace]
    let count: Int

    var id: String { "\(list.id):\(count)" }
}

struct GoogleMapsImportList: Decodable, Sendable {
    let id: String
    let title: String
}

struct GoogleMapsImportPlace: Identifiable, Decodable, Sendable {
    let name: String
    let address: String?
    let latitude: Double
    let longitude: Double
    let googlePlaceID: String?
    let googleCID: String?
    let sourceIndex: Int
    let autoImportEligible: Bool?
    let osmType: String?

    var id: String {
        googlePlaceID ?? googleCID ?? "source:\(sourceIndex)"
    }

    enum CodingKeys: String, CodingKey {
        case name
        case address
        case latitude
        case longitude
        case googlePlaceID
        case googleCID
        case sourceIndex
        case autoImportEligible
        case osmType
    }
}

struct GoogleMapsImportErrorPayload: Decodable, Sendable {
    struct Body: Decodable, Sendable {
        let code: String
        let message: String
    }

    let error: Body
}

struct GoogleMapsImportError: LocalizedError, Sendable {
    let code: String
    let serverMessage: String
    let status: Int?

    var errorDescription: String? {
        switch code {
        case "invalid_request":
            return "Thrift couldn't send the import request. Try again."
        case "invalid_url":
            return "That doesn't look like a Google Maps list link."
        case "not_a_list":
            return "That link points to a single place or map view, not a Google Maps list."
        case "list_unavailable":
            return "That Google Maps list isn't publicly readable. Turn on link sharing and confirm the link opens in a private browser without signing in."
        case "rate_limited":
            return "Google Maps is rate limiting imports right now. Try again later."
        case "empty_list":
            return "That Google Maps list is empty. Nothing was imported."
        case "list_truncated":
            return "That Google Maps list has too many places to import at once. Nothing was imported."
        case "parse_failed":
            return "Google Maps returned a format Thrift couldn't read, so nothing was imported."
        case "upstream_error":
            return "Google Maps couldn't be reached. Try again."
        case "unauthorized":
            return "Sign in again and retry the import."
        case "server_error":
            return "The import service is unavailable right now."
        default:
            return serverMessage.isEmpty
                ? "The Google Maps list couldn't be imported."
                : serverMessage
        }
    }
}
