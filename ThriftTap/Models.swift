import Foundation
import CoreLocation
import MapKit

enum ShopCategory: String, CaseIterable, Identifiable {
    case all = "All"
    case clothing = "Clothing"
    case furniture = "Furniture"
    case records = "Records"
    case books = "Books"
    case flea = "Flea Markets"

    var id: String { rawValue }

    var searchQueries: [String] {
        switch self {
        case .all:
            return [
                "thrift store",
                "second hand store",
                "consignment shop",
                "vintage clothing store",
                "charity shop",
                "flea market"
            ]
        case .clothing:
            return ["thrift clothing store", "vintage clothing store", "consignment shop"]
        case .furniture:
            return ["used furniture store", "thrift furniture", "consignment furniture"]
        case .records:
            return ["used record store", "vinyl record shop"]
        case .books:
            return ["used bookstore", "second hand books"]
        case .flea:
            return ["flea market", "swap meet"]
        }
    }
}

struct ShopTag: Identifiable, Codable, Hashable {
    let id: String
    var name: String
}

struct Visit: Identifiable, Codable, Hashable {
    let id: String
    var shop: Shop
    let date: Date
    var note: String?
}

enum ShopSort: String, CaseIterable, Identifiable, Codable {
    case distance = "Distance"
    case name = "Name"
    case lastVisited = "Last Visited"

    var id: String { rawValue }
}

struct AppBackup: Codable {
    var savedShops: [Shop] = []
    var visits: [Visit] = []
    var customShops: [Shop] = []
    var taggedShops: [Shop] = []
    var customCategories: [ShopTag] = []
    var shopTags: [String: [String]] = [:]
    var shopNotes: [String: String] = [:]
    var tripShopIDs: [String] = []
    var searchRadiusKm: Int = 25
    var filterMaxDistanceKm: Int = 0
    var filterRequirePhone: Bool = false
    var filterRequireWebsite: Bool = false
    var filterOnlyCustom: Bool = false
    var sortOption: ShopSort = .distance
    var searchCenterLatitude: Double?
    var searchCenterLongitude: Double?
    var searchCenterLabel: String?

    enum CodingKeys: String, CodingKey {
        case savedShops, visits, customShops, taggedShops, customCategories, shopTags, shopNotes
        case tripShopIDs, searchRadiusKm, filterMaxDistanceKm
        case filterRequirePhone, filterRequireWebsite, filterOnlyCustom, sortOption
        case searchCenterLatitude, searchCenterLongitude, searchCenterLabel
    }

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        savedShops = try container.decodeIfPresent([Shop].self, forKey: .savedShops) ?? []
        visits = try container.decodeIfPresent([Visit].self, forKey: .visits) ?? []
        customShops = try container.decodeIfPresent([Shop].self, forKey: .customShops) ?? []
        taggedShops = try container.decodeIfPresent([Shop].self, forKey: .taggedShops) ?? []
        customCategories = try container.decodeIfPresent([ShopTag].self, forKey: .customCategories) ?? []
        shopTags = try container.decodeIfPresent([String: [String]].self, forKey: .shopTags) ?? [:]
        shopNotes = try container.decodeIfPresent([String: String].self, forKey: .shopNotes) ?? [:]
        tripShopIDs = try container.decodeIfPresent([String].self, forKey: .tripShopIDs) ?? []
        searchRadiusKm = try container.decodeIfPresent(Int.self, forKey: .searchRadiusKm) ?? 25
        filterMaxDistanceKm = try container.decodeIfPresent(Int.self, forKey: .filterMaxDistanceKm) ?? 0
        filterRequirePhone = try container.decodeIfPresent(Bool.self, forKey: .filterRequirePhone) ?? false
        filterRequireWebsite = try container.decodeIfPresent(Bool.self, forKey: .filterRequireWebsite) ?? false
        filterOnlyCustom = try container.decodeIfPresent(Bool.self, forKey: .filterOnlyCustom) ?? false
        sortOption = try container.decodeIfPresent(ShopSort.self, forKey: .sortOption) ?? .distance
        searchCenterLatitude = try container.decodeIfPresent(Double.self, forKey: .searchCenterLatitude)
        searchCenterLongitude = try container.decodeIfPresent(Double.self, forKey: .searchCenterLongitude)
        searchCenterLabel = try container.decodeIfPresent(String.self, forKey: .searchCenterLabel)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(savedShops, forKey: .savedShops)
        try container.encode(visits, forKey: .visits)
        try container.encode(customShops, forKey: .customShops)
        try container.encode(taggedShops, forKey: .taggedShops)
        try container.encode(customCategories, forKey: .customCategories)
        try container.encode(shopTags, forKey: .shopTags)
        try container.encode(shopNotes, forKey: .shopNotes)
        try container.encode(tripShopIDs, forKey: .tripShopIDs)
        try container.encode(searchRadiusKm, forKey: .searchRadiusKm)
        try container.encode(filterMaxDistanceKm, forKey: .filterMaxDistanceKm)
        try container.encode(filterRequirePhone, forKey: .filterRequirePhone)
        try container.encode(filterRequireWebsite, forKey: .filterRequireWebsite)
        try container.encode(filterOnlyCustom, forKey: .filterOnlyCustom)
        try container.encode(sortOption, forKey: .sortOption)
        try container.encodeIfPresent(searchCenterLatitude, forKey: .searchCenterLatitude)
        try container.encodeIfPresent(searchCenterLongitude, forKey: .searchCenterLongitude)
        try container.encodeIfPresent(searchCenterLabel, forKey: .searchCenterLabel)
    }
}

struct Shop: Identifiable, Codable, Hashable {
    let id: String
    let name: String
    let latitude: Double
    let longitude: Double
    let address: String
    let phoneNumber: String?
    let websiteURLString: String?

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    func distance(from location: CLLocation) -> CLLocationDistance {
        CLLocation(latitude: latitude, longitude: longitude).distance(from: location)
    }
}

extension Shop {
    init?(mapItem: MKMapItem) {
        guard let name = mapItem.name?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty else { return nil }

        let coordinate = mapItem.placemark.coordinate
        guard CLLocationCoordinate2DIsValid(coordinate),
              coordinate.latitude != 0 || coordinate.longitude != 0 else { return nil }

        let placemark = mapItem.placemark
        let title = placemark.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let fallbackAddress = [
            placemark.thoroughfare,
            placemark.locality,
            placemark.administrativeArea,
            placemark.postalCode
        ]
        .compactMap { $0 }
        .joined(separator: ", ")

        self.init(
            id: Shop.makeID(name: name, coordinate: coordinate),
            name: name,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            address: title.isEmpty ? fallbackAddress : title,
            phoneNumber: mapItem.phoneNumber,
            websiteURLString: mapItem.url?.absoluteString
        )
    }

    static func makeID(name: String, coordinate: CLLocationCoordinate2D) -> String {
        let latitude = (coordinate.latitude * 10000).rounded() / 10000
        let longitude = (coordinate.longitude * 10000).rounded() / 10000
        return "\(name.lowercased())|\(latitude)|\(longitude)"
    }
}
