import Foundation
import MapKit
import Combine
import CoreLocation

final class PlaceSearchService: NSObject, ObservableObject {
    @Published var query = ""
    @Published private(set) var results: [MKLocalSearchCompletion] = []

    private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
    }

    func updateQuery(_ query: String) {
        self.query = query
        completer.queryFragment = query
    }

    func setRegion(_ region: MKCoordinateRegion) {
        completer.region = region
    }

    func clearResults() {
        query = ""
        results = []
        completer.queryFragment = ""
    }
}

extension PlaceSearchService: MKLocalSearchCompleterDelegate {
    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        DispatchQueue.main.async {
            self.results = completer.results
        }
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: any Error) {
        DispatchQueue.main.async {
            self.results = []
        }
    }
}

struct OSMShopResult: Sendable {
    let shop: Shop
    let categoryIDs: [String]
}

enum OpenStreetMapError: LocalizedError, Sendable {
    case badResponse
    case requestFailed(Int)

    var errorDescription: String? {
        switch self {
        case .badResponse:
            return "The OpenStreetMap index returned an unexpected response."
        case .requestFailed(let status):
            return "The OpenStreetMap index request failed (\(status))."
        }
    }
}

final class OpenStreetMapService: Sendable {
    static let shared = OpenStreetMapService()

    private let endpoints = [
        "https://overpass.private.coffee/api/interpreter",
        "https://overpass.kumi.systems/api/interpreter",
        "https://overpass-api.de/api/interpreter"
    ].compactMap(URL.init(string:))

    private init() {}

    func fetchSecondHandShops(latitude: Double,
                              longitude: Double,
                              radiusMeters: CLLocationDistance) async throws -> [OSMShopResult] {
        let radius = Int(min(max(radiusMeters, 500), 50_000))
        let query = """
        [out:json][timeout:25];
        (
          nwr["shop"~"^(second_hand|charity|antiques|flea_market|consignment|vintage)$"](around:\(radius),\(latitude),\(longitude));
          nwr["amenity"="marketplace"]["marketplace"="flea_market"](around:\(radius),\(latitude),\(longitude));
          nwr["second_hand"="yes"](around:\(radius),\(latitude),\(longitude));
        );
        out center tags;
        """

        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let encoded = query.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        let body = "data=\(encoded)".data(using: .utf8)

        var lastError: any Error = OpenStreetMapError.badResponse
        for endpoint in endpoints {
            do {
                return try await fetch(from: endpoint, body: body)
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    private func fetch(from endpoint: URL, body: Data?) async throws -> [OSMShopResult] {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/x-www-form-urlencoded; charset=utf-8",
                         forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Thrift/1.0 (iOS flea market index)",
                         forHTTPHeaderField: "User-Agent")
        request.httpBody = body

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw OpenStreetMapError.badResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw OpenStreetMapError.requestFailed(http.statusCode)
        }

        let decoded = try JSONDecoder().decode(OverpassResponse.self, from: data)
        return decoded.elements.compactMap(makeResult(for:))
    }

    private func makeResult(for element: OverpassElement) -> OSMShopResult? {
        guard let tags = element.tags else { return nil }

        let latitude = element.lat ?? element.center?.lat
        let longitude = element.lon ?? element.center?.lon
        guard let latitude, let longitude,
              CLLocationCoordinate2DIsValid(CLLocationCoordinate2D(latitude: latitude,
                                                                    longitude: longitude)),
              latitude != 0 || longitude != 0 else {
            return nil
        }

        let isFleaMarket = tags["shop"] == "flea_market"
            || (tags["amenity"] == "marketplace" && tags["marketplace"] == "flea_market")
        guard let name = displayName(for: tags, isFleaMarket: isFleaMarket) else { return nil }

        let shop = Shop(
            id: "osm:\(element.type)/\(element.id)",
            name: name,
            latitude: latitude,
            longitude: longitude,
            address: address(from: tags),
            phoneNumber: firstValue(in: tags, keys: ["phone", "contact:phone"]),
            websiteURLString: firstValue(in: tags, keys: ["website", "contact:website", "url"]),
            openingHours: firstValue(in: tags, keys: ["opening_hours", "service_times"])
        )

        let resaleFriendlyTypes: Set<String> = [
            "second_hand", "charity", "antiques", "flea_market", "consignment",
            "vintage", "clothes", "books", "records", "furniture", "electronics",
            "shoes", "bags", "jewelry", "toys"
        ]
        let shopType = tags["shop"] ?? ""
        if tags["second_hand"] == "yes",
           !resaleFriendlyTypes.contains(shopType),
           !ShopClassifier.isEstablishedThrift(shop) {
            return nil
        }

        return OSMShopResult(shop: shop, categoryIDs: categoryIDs(for: tags))
    }

    private func displayName(for tags: [String: String], isFleaMarket: Bool) -> String? {
        let candidates = [
            tags["name"],
            tags["alt_name"],
            tags["official_name"],
            tags["short_name"],
            tags["operator"],
            tags["brand"]
        ]
        for candidate in candidates {
            let trimmed = candidate?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !trimmed.isEmpty { return trimmed }
        }
        return isFleaMarket ? "Flea Market" : "Second-hand shop"
    }

    private func address(from tags: [String: String]) -> String {
        var parts: [String] = []
        let street = tags["addr:street"]
        if let number = tags["addr:housenumber"], let street {
            parts.append("\(number) \(street)")
        } else if let street {
            parts.append(street)
        } else if let place = tags["addr:place"] {
            parts.append(place)
        }
        if let city = tags["addr:city"] { parts.append(city) }
        if let state = tags["addr:state"] { parts.append(state) }
        if let postcode = tags["addr:postcode"] { parts.append(postcode) }
        return parts.joined(separator: ", ")
    }

    private func firstValue(in tags: [String: String], keys: [String]) -> String? {
        for key in keys {
            let value = tags[key]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !value.isEmpty { return value }
        }
        return nil
    }

    private func categoryIDs(for tags: [String: String]) -> [String] {
        var ids = Set<String>()
        switch tags["shop"] ?? "" {
        case "charity": ids.insert("charity")
        case "second_hand", "antiques", "vintage": ids.insert("vintage")
        case "flea_market": ids.insert("flea")
        case "consignment": ids.insert("consignment")
        case "clothes": ids.insert("clothing")
        case "books": ids.insert("books")
        case "records": ids.insert("records")
        case "furniture": ids.insert("furniture")
        case "electronics": ids.insert("electronics")
        case "shoes": ids.insert("shoes")
        case "bags", "jewelry": ids.insert("accessories")
        case "toys": ids.insert("kids")
        default: break
        }

        if tags["amenity"] == "marketplace" && tags["marketplace"] == "flea_market" {
            ids.insert("flea")
        }
        if tags["second_hand"] == "yes" { ids.insert("vintage") }
        if tags["clothes"] == "second_hand" || tags["clothes"] == "yes" {
            ids.insert("clothing")
        }
        return Array(ids)
    }
}

private struct OverpassResponse: Decodable {
    let elements: [OverpassElement]
}

private struct OverpassElement: Decodable {
    let type: String
    let id: Int
    let lat: Double?
    let lon: Double?
    let center: OverpassCenter?
    let tags: [String: String]?
}

private struct OverpassCenter: Decodable {
    let lat: Double
    let lon: Double
}
