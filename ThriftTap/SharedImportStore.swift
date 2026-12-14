import Foundation

struct SharedKnownShop: Codable, Hashable, Sendable {
    let id: String
    let name: String
    let address: String
    let latitude: Double
    let longitude: Double
}

enum SharedImportMatchReason: String, Sendable {
    case nearby
    case name
}

struct SharedImportMatch: Identifiable, Equatable, Sendable {
    let shop: SharedKnownShop
    let score: Double
    let reason: SharedImportMatchReason

    var id: String { shop.id }
}

enum SharedImportMatcher {
    static func matches(urlString: String,
                        title: String?,
                        text: String?,
                        knownShops: [SharedKnownShop],
                        limit: Int = 3) -> [SharedImportMatch] {
        guard !knownShops.isEmpty else { return [] }

        let coordinate = coordinate(in: urlString)
        let decodedURL = urlString.removingPercentEncoding ?? urlString
        var haystackParts = [decodedURL]
        if let title, !title.isEmpty { haystackParts.append(title) }
        if let text, !text.isEmpty { haystackParts.append(text) }
        let haystack = normalized(haystackParts.joined(separator: " "))

        var results: [SharedImportMatch] = []

        for shop in knownShops {
            var score = 0.0
            var reason: SharedImportMatchReason?

            if let coordinate {
                let distance = distanceMeters(from: coordinate,
                                              to: (shop.latitude, shop.longitude))
                if distance <= 350 {
                    score += 1_000 - distance
                    reason = .nearby
                }
            }

            let shopName = normalized(shop.name)
            if shopName.count >= 4, haystack.contains(shopName) {
                score += 500 + Double(shopName.count)
                if reason == nil { reason = .name }
            }

            if let reason, score > 0 {
                results.append(SharedImportMatch(shop: shop, score: score, reason: reason))
            }
        }

        return Array(results
            .sorted {
                if $0.score == $1.score {
                    return $0.shop.name.localizedCaseInsensitiveCompare($1.shop.name) == .orderedAscending
                }
                return $0.score > $1.score
            }
            .prefix(max(limit, 0)))
    }

    static func coordinate(in urlString: String) -> (latitude: Double, longitude: Double)? {
        let decoded = urlString.removingPercentEncoding ?? urlString

        if let components = URLComponents(string: decoded),
           let items = components.queryItems {
            let coordinateKeys = ["q", "query", "ll", "center", "destination", "sll"]
            for key in coordinateKeys {
                if let value = items.first(where: { $0.name.lowercased() == key })?.value,
                   let pair = parseCoordinatePair(value) {
                    return pair
                }
            }
        }

        let patterns = [
            #"@(-?\d+(?:\.\d+)?),(-?\d+(?:\.\d+)?)"#,
            #"!3d(-?\d+(?:\.\d+)?).*?!4d(-?\d+(?:\.\d+)?)"#
        ]

        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let nsString = decoded as NSString
            guard let match = regex.firstMatch(
                in: decoded,
                range: NSRange(location: 0, length: nsString.length)
            ), match.numberOfRanges >= 3 else { continue }

            let latRange = match.range(at: 1)
            let lonRange = match.range(at: 2)
            guard latRange.location != NSNotFound, lonRange.location != NSNotFound,
                  let latitude = Double(nsString.substring(with: latRange)),
                  let longitude = Double(nsString.substring(with: lonRange)),
                  isValidCoordinate(latitude: latitude, longitude: longitude) else {
                continue
            }
            return (latitude, longitude)
        }

        return nil
    }

    static func distanceMeters(from lhs: (Double, Double),
                               to rhs: (Double, Double)) -> Double {
        let earthRadius = 6_371_000.0
        let lat1 = lhs.0 * .pi / 180
        let lat2 = rhs.0 * .pi / 180
        let deltaLat = (rhs.0 - lhs.0) * .pi / 180
        let deltaLon = (rhs.1 - lhs.1) * .pi / 180

        let a = sin(deltaLat / 2) * sin(deltaLat / 2)
            + cos(lat1) * cos(lat2) * sin(deltaLon / 2) * sin(deltaLon / 2)
        return 2 * earthRadius * atan2(sqrt(a), sqrt(1 - a))
    }

    private static func parseCoordinatePair(_ raw: String) -> (latitude: Double, longitude: Double)? {
        let stripped = raw
            .replacingOccurrences(of: "loc:", with: "", options: [.caseInsensitive])
            .replacingOccurrences(of: " ", with: "")
        let parts = stripped.split(separator: ",")
        guard parts.count >= 2,
              let latitude = Double(String(parts[0])),
              let longitude = Double(String(parts[1])),
              isValidCoordinate(latitude: latitude, longitude: longitude) else {
            return nil
        }
        return (latitude, longitude)
    }

    private static func isValidCoordinate(latitude: Double, longitude: Double) -> Bool {
        (-90...90).contains(latitude) && (-180...180).contains(longitude)
    }

    private static func normalized(_ text: String) -> String {
        text
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

enum SharedImportStore {
    static let appGroupCandidates = [
        "group.com.thrifttap.ThriftTap",
        "group.com.thrifttap.ThriftTap.LUHP6G9833",
        "group.LUHP6G9833.com.thrifttap.ThriftTap",
    ]
    static let pendingURLKey = "pendingGoogleMapsListURL"
    static let pendingDateKey = "pendingGoogleMapsListCreatedAt"
    static let knownShopsKey = "sharedKnownShopsIndex"

    static let storageErrorMessage = "Thrift couldn't access shared storage — this usually means the App Group entitlement didn't get applied during signing."

    enum StorageError: LocalizedError {
        case unavailable
        case writeFailed
        case missing

        var errorDescription: String? {
            SharedImportStore.storageErrorMessage
        }
    }

    static var resolvedAppGroup: String? {
        appGroupCandidates.first { group in
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil
        }
    }

    static var defaults: UserDefaults? {
        guard let group = resolvedAppGroup else { return nil }
        return UserDefaults(suiteName: group)
    }

    static func writePendingURL(_ url: String) -> StorageError? {
        guard let defaults else { return .unavailable }

        defaults.set(url, forKey: pendingURLKey)
        defaults.set(Date().timeIntervalSince1970, forKey: pendingDateKey)

        guard defaults.string(forKey: pendingURLKey) == url else {
            return .writeFailed
        }

        return nil
    }

    static func consumePendingURL() -> Result<String, StorageError> {
        guard let defaults else { return .failure(.unavailable) }
        guard let url = defaults.string(forKey: pendingURLKey), !url.isEmpty else {
            return .failure(.missing)
        }

        defaults.removeObject(forKey: pendingURLKey)
        defaults.removeObject(forKey: pendingDateKey)
        return .success(url)
    }

    static func syncKnownShops(_ shops: [SharedKnownShop]) {
        guard let defaults else { return }
        let capped = Array(shops.prefix(1_000))
        guard let data = try? JSONEncoder().encode(capped) else { return }
        defaults.set(data, forKey: knownShopsKey)
    }

    static func knownShops() -> [SharedKnownShop] {
        guard let defaults,
              let data = defaults.data(forKey: knownShopsKey),
              let shops = try? JSONDecoder().decode([SharedKnownShop].self, from: data) else {
            return []
        }
        return shops
    }
}
