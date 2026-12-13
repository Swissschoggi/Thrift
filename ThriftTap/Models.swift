import Foundation
import CoreLocation
import MapKit

struct ShopTag: Identifiable, Codable, Hashable, Sendable {
    let id: String
    var name: String
}

extension ShopTag {
    static let presets: [ShopTag] = [
        ShopTag(id: "menswear", name: "Men's Clothing"),
        ShopTag(id: "womenswear", name: "Women's Clothing"),
        ShopTag(id: "vintage", name: "Vintage"),
        ShopTag(id: "furniture", name: "Furniture"),
        ShopTag(id: "home", name: "Home & Decor"),
        ShopTag(id: "records", name: "Records"),
        ShopTag(id: "books", name: "Books"),
        ShopTag(id: "electronics", name: "Electronics"),
        ShopTag(id: "kids", name: "Kids"),
        ShopTag(id: "accessories", name: "Accessories"),
        ShopTag(id: "shoes", name: "Shoes"),
        ShopTag(id: "flea", name: "Flea Market"),
        ShopTag(id: "consignment", name: "Consignment"),
        ShopTag(id: "charity", name: "Charity")
    ]
}

struct Visit: Identifiable, Codable, Hashable, Sendable {
    let id: String
    var shop: Shop
    let date: Date
    var note: String?
}

enum ShopSort: String, CaseIterable, Identifiable, Codable, Sendable {
    case distance = "Distance"
    case name = "Name"
    case lastVisited = "Last Visited"

    var id: String { rawValue }
}

enum ShopPriceTier: String, CaseIterable, Identifiable, Codable, Sendable {
    case budget = "Budget"
    case mid = "Mid-range"
    case premium = "Premium"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .budget: return "$"
        case .mid: return "$$"
        case .premium: return "$$$"
        }
    }
}

struct ShopAmenity: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let icon: String

    static let presets: [ShopAmenity] = [
        ShopAmenity(id: "parking", name: "Parking", icon: "parkingsign"),
        ShopAmenity(id: "accessible", name: "Accessible", icon: "figure.roll"),
        ShopAmenity(id: "cash_only", name: "Cash Only", icon: "banknote"),
        ShopAmenity(id: "donations", name: "Donations", icon: "heart"),
        ShopAmenity(id: "fitting_rooms", name: "Fitting Rooms", icon: "tshirt"),
        ShopAmenity(id: "delivery", name: "Delivery", icon: "shippingbox"),
        ShopAmenity(id: "open_late", name: "Open Late", icon: "moon.stars")
    ]
}

enum ActivityKind: String, Codable, CaseIterable, Hashable, Sendable {
    case saved
    case unsaved
    case visited
    case added
    case updated
    case rated
    case tagged
    case trip

    var icon: String {
        switch self {
        case .saved: return "heart.fill"
        case .unsaved: return "heart.slash"
        case .visited: return "mappin.circle.fill"
        case .added: return "plus.circle.fill"
        case .updated: return "pencil.circle.fill"
        case .rated: return "star.fill"
        case .tagged: return "tag.fill"
        case .trip: return "map.fill"
        }
    }

    var title: String {
        switch self {
        case .saved: return "Saved a shop"
        case .unsaved: return "Removed a saved shop"
        case .visited: return "Checked in"
        case .added: return "Added a shop"
        case .updated: return "Updated a shop"
        case .rated: return "Rated a shop"
        case .tagged: return "Tagged a shop"
        case .trip: return "Changed trip"
        }
    }
}

struct ActivityItem: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let kind: ActivityKind
    let shopID: String?
    let shopName: String
    let detail: String?
    let date: Date
}

struct ShopStats: Sendable {
    var distinctVisited = 0
    var totalVisits = 0
    var saved = 0
    var added = 0
    var rated = 0
    var tagged = 0
    var tripStops = 0
    var points = 0

    static let levelThresholds = [0, 50, 150, 300, 600, 1000]
    static let levelNames = ["Newcomer", "Regular", "Explorer", "Curator", "Expert", "Legend"]

    var levelIndex: Int {
        var result = 0
        for (index, threshold) in Self.levelThresholds.enumerated() where points >= threshold {
            result = index
        }
        return result
    }

    var levelName: String {
        Self.levelNames[min(levelIndex, Self.levelNames.count - 1)]
    }

    var nextLevelThreshold: Int? {
        Self.levelThresholds.first { $0 > points }
    }

    var currentLevelThreshold: Int {
        Self.levelThresholds[levelIndex]
    }

    var progressToNextLevel: Double {
        guard let next = nextLevelThreshold else { return 1 }
        let span = Double(next - currentLevelThreshold)
        guard span > 0 else { return 1 }
        return min(max(Double(points - currentLevelThreshold) / span, 0), 1)
    }
}

struct Achievement: Identifiable, Sendable {
    let id: String
    let name: String
    let detail: String
    let icon: String
    let current: Int
    let target: Int

    var isEarned: Bool { current >= target }
    var progress: Double { min(1, Double(current) / Double(max(target, 1))) }
}

struct AppBackup: Codable, Sendable {
    var savedShops: [Shop] = []
    var visits: [Visit] = []
    var customShops: [Shop] = []
    var taggedShops: [Shop] = []
    var shopTags: [String: [String]] = [:]
    var shopNotes: [String: String] = [:]
    var tripShopIDs: [String] = []
    var tripShopCache: [Shop] = []
    var searchRadiusKm: Int = 25
    var filterMaxDistanceKm: Int = 0
    var filterRequirePhone: Bool = false
    var filterRequireWebsite: Bool = false
    var filterOnlyCustom: Bool = false
    var filterOnlySaved: Bool = false
    var filterOnlyVisited: Bool = false
    var filterOnlyTrip: Bool = false
    var filterOpenNow: Bool = false
    var sortOption: ShopSort = .distance
    var filterMinRating: Int = 0
    var filterPriceTier: ShopPriceTier?
    var filterAmenities: [String] = []
    var selectedTagID: String?
    var recentSearches: [String] = []
    var shopRatings: [String: Int] = [:]
    var shopAmenities: [String: [String]] = [:]
    var shopPriceTiers: [String: ShopPriceTier] = [:]
    var activity: [ActivityItem] = []
    var displayName: String = ""
    var searchCenterLatitude: Double?
    var searchCenterLongitude: Double?
    var searchCenterLabel: String?

    enum CodingKeys: String, CodingKey {
        case savedShops, visits, customShops, taggedShops, shopTags, shopNotes
        case tripShopIDs, tripShopCache, searchRadiusKm, filterMaxDistanceKm
        case filterRequirePhone, filterRequireWebsite, filterOnlyCustom
        case filterOnlySaved, filterOnlyVisited, filterOnlyTrip, filterOpenNow
        case sortOption, filterMinRating, filterPriceTier, filterAmenities, selectedTagID
        case recentSearches
        case shopRatings, shopAmenities, shopPriceTiers, activity, displayName
        case searchCenterLatitude, searchCenterLongitude, searchCenterLabel
    }

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        savedShops = try container.decodeIfPresent([Shop].self, forKey: .savedShops) ?? []
        visits = try container.decodeIfPresent([Visit].self, forKey: .visits) ?? []
        customShops = try container.decodeIfPresent([Shop].self, forKey: .customShops) ?? []
        taggedShops = try container.decodeIfPresent([Shop].self, forKey: .taggedShops) ?? []
        shopTags = try container.decodeIfPresent([String: [String]].self, forKey: .shopTags) ?? [:]
        shopNotes = try container.decodeIfPresent([String: String].self, forKey: .shopNotes) ?? [:]
        tripShopIDs = try container.decodeIfPresent([String].self, forKey: .tripShopIDs) ?? []
        tripShopCache = try container.decodeIfPresent([Shop].self, forKey: .tripShopCache) ?? []
        searchRadiusKm = try container.decodeIfPresent(Int.self, forKey: .searchRadiusKm) ?? 25
        filterMaxDistanceKm = try container.decodeIfPresent(Int.self, forKey: .filterMaxDistanceKm) ?? 0
        filterRequirePhone = try container.decodeIfPresent(Bool.self, forKey: .filterRequirePhone) ?? false
        filterRequireWebsite = try container.decodeIfPresent(Bool.self, forKey: .filterRequireWebsite) ?? false
        filterOnlyCustom = try container.decodeIfPresent(Bool.self, forKey: .filterOnlyCustom) ?? false
        filterOnlySaved = try container.decodeIfPresent(Bool.self, forKey: .filterOnlySaved) ?? false
        filterOnlyVisited = try container.decodeIfPresent(Bool.self, forKey: .filterOnlyVisited) ?? false
        filterOnlyTrip = try container.decodeIfPresent(Bool.self, forKey: .filterOnlyTrip) ?? false
        filterOpenNow = try container.decodeIfPresent(Bool.self, forKey: .filterOpenNow) ?? false
        sortOption = try container.decodeIfPresent(ShopSort.self, forKey: .sortOption) ?? .distance
        filterMinRating = try container.decodeIfPresent(Int.self, forKey: .filterMinRating) ?? 0
        filterPriceTier = try container.decodeIfPresent(ShopPriceTier.self, forKey: .filterPriceTier)
        filterAmenities = try container.decodeIfPresent([String].self, forKey: .filterAmenities) ?? []
        selectedTagID = try container.decodeIfPresent(String.self, forKey: .selectedTagID)
        recentSearches = try container.decodeIfPresent([String].self, forKey: .recentSearches) ?? []
        shopRatings = try container.decodeIfPresent([String: Int].self, forKey: .shopRatings) ?? [:]
        shopAmenities = try container.decodeIfPresent([String: [String]].self, forKey: .shopAmenities) ?? [:]
        shopPriceTiers = try container.decodeIfPresent([String: ShopPriceTier].self, forKey: .shopPriceTiers) ?? [:]
        activity = try container.decodeIfPresent([ActivityItem].self, forKey: .activity) ?? []
        displayName = try container.decodeIfPresent(String.self, forKey: .displayName) ?? ""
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
        try container.encode(shopTags, forKey: .shopTags)
        try container.encode(shopNotes, forKey: .shopNotes)
        try container.encode(tripShopIDs, forKey: .tripShopIDs)
        try container.encode(tripShopCache, forKey: .tripShopCache)
        try container.encode(searchRadiusKm, forKey: .searchRadiusKm)
        try container.encode(filterMaxDistanceKm, forKey: .filterMaxDistanceKm)
        try container.encode(filterRequirePhone, forKey: .filterRequirePhone)
        try container.encode(filterRequireWebsite, forKey: .filterRequireWebsite)
        try container.encode(filterOnlyCustom, forKey: .filterOnlyCustom)
        try container.encode(filterOnlySaved, forKey: .filterOnlySaved)
        try container.encode(filterOnlyVisited, forKey: .filterOnlyVisited)
        try container.encode(filterOnlyTrip, forKey: .filterOnlyTrip)
        try container.encode(filterOpenNow, forKey: .filterOpenNow)
        try container.encode(sortOption, forKey: .sortOption)
        try container.encode(filterMinRating, forKey: .filterMinRating)
        try container.encodeIfPresent(filterPriceTier, forKey: .filterPriceTier)
        try container.encode(filterAmenities, forKey: .filterAmenities)
        try container.encodeIfPresent(selectedTagID, forKey: .selectedTagID)
        try container.encode(recentSearches, forKey: .recentSearches)
        try container.encode(shopRatings, forKey: .shopRatings)
        try container.encode(shopAmenities, forKey: .shopAmenities)
        try container.encode(shopPriceTiers, forKey: .shopPriceTiers)
        try container.encode(activity, forKey: .activity)
        try container.encode(displayName, forKey: .displayName)
        try container.encodeIfPresent(searchCenterLatitude, forKey: .searchCenterLatitude)
        try container.encodeIfPresent(searchCenterLongitude, forKey: .searchCenterLongitude)
        try container.encodeIfPresent(searchCenterLabel, forKey: .searchCenterLabel)
    }
}

struct Shop: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let name: String
    let latitude: Double
    let longitude: Double
    let address: String
    let phoneNumber: String?
    let websiteURLString: String?
    let openingHours: String?
    let scheduleNotes: String?
    let publicNotes: String?
    let schedule: ShopSchedule?

    init(id: String,
         name: String,
         latitude: Double,
         longitude: Double,
         address: String,
         phoneNumber: String? = nil,
         websiteURLString: String? = nil,
         openingHours: String? = nil,
         scheduleNotes: String? = nil,
         publicNotes: String? = nil,
         schedule: ShopSchedule? = nil) {
        self.id = id
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.address = address
        self.phoneNumber = phoneNumber
        self.websiteURLString = websiteURLString
        self.openingHours = openingHours
        self.scheduleNotes = scheduleNotes
        self.publicNotes = publicNotes
        self.schedule = schedule
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    func distance(from location: CLLocation) -> CLLocationDistance {
        CLLocation(latitude: latitude, longitude: longitude).distance(from: location)
    }
}

enum ShopClassifier {
    private static let strongKeywords = [
        "thrift", "second hand", "secondhand", "consignment", "charity shop",
        "flea market", "flea", "goodwill", "good will", "salvation army",
        "savers", "value village", "buffalo exchange", "plato's closet",
        "platos closet", "crossroads trading", "housing works", "out of the closet",
        "st. vincent", "st vincent", "oxfam", "barnardo", "sue ryder",
        "opportunity shop", "op shop", "swap meet", "rummage sale", "estate sale"
    ]

    private static let mediumKeywords = [
        "vintage", "antique", "resale", "re-sale", "used goods", "used clothing",
        "used furniture", "used books", "used records", "consigned"
    ]

    private static let negativeKeywords = [
        "restaurant", "cafe", "coffee", "bistro", "brewery", " pub", "pub ",
        " bar", "bar ", " bank", "bank ", "pharmacy", "salon", " spa", "spa ",
        " gym", "gym ", "fitness", "hotel", "motel", "school", "church",
        "museum", "theater", "cinema", "dentist", "clinic", "grocery",
        "supermarket", "hardware", "auto repair", "car wash"
    ]

    static func hasThriftSignal(_ text: String) -> Bool {
        let haystack = text.lowercased()
        return strongKeywords.contains { haystack.contains($0) }
            || mediumKeywords.contains { haystack.contains($0) }
    }

    static func isEstablishedThrift(_ shop: Shop) -> Bool {
        let haystack = (shop.name + " " + shop.address).lowercased()
        if strongKeywords.contains(where: { haystack.contains($0) }) {
            return true
        }
        if negativeKeywords.contains(where: { haystack.contains($0) }) {
            return false
        }
        return mediumKeywords.contains { haystack.contains($0) }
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

enum ShopEventKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case popUp = "pop_up"
    case fleaMarket = "flea_market"
    case sale = "sale"
    case charity = "charity"
    case community = "community"
    case other = "other"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .popUp: return "Pop-up"
        case .fleaMarket: return "Flea market"
        case .sale: return "Sale"
        case .charity: return "Charity"
        case .community: return "Community"
        case .other: return "Other"
        }
    }

    var icon: String {
        switch self {
        case .popUp: return "sparkles"
        case .fleaMarket: return "tent"
        case .sale: return "tag.fill"
        case .charity: return "heart.fill"
        case .community: return "person.3.fill"
        case .other: return "calendar"
        }
    }
}

struct ShopEvent: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let userID: String?
    var title: String
    var details: String?
    var kind: ShopEventKind
    var latitude: Double
    var longitude: Double
    var locationName: String
    var address: String?
    var startDate: Date
    var endDate: Date
    var shopID: String?
    var shopName: String?
    var createdAt: Date

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var hasEnded: Bool { endDate < Date() }
    var isLive: Bool { startDate <= Date() && endDate >= Date() }
    var isUpcoming: Bool { startDate > Date() }

    var dateRangeText: String {
        let calendar = Calendar.current
        if calendar.isDate(startDate, inSameDayAs: endDate) {
            let start = startDate.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute())
            let end = endDate.formatted(.dateTime.hour().minute())
            return "\(start) – \(end)"
        }
        let start = startDate.formatted(.dateTime.month(.abbreviated).day().hour().minute())
        let end = endDate.formatted(.dateTime.month(.abbreviated).day().hour().minute())
        return "\(start) – \(end)"
    }

    var isOwnedByCurrentUser: Bool {
        guard let userID else { return false }
        return AuthTokenStore.shared.userID?.uuidString.lowercased() == userID.lowercased()
    }

    func distance(from location: CLLocation) -> CLLocationDistance {
        CLLocation(latitude: latitude, longitude: longitude).distance(from: location)
    }
}

struct ShopPhoto: Identifiable, Hashable, Sendable {
    let id: String
    let shopID: String
    let shopName: String?
    let shopAddress: String?
    let shopLatitude: Double?
    let shopLongitude: Double?
    let userID: String
    let storagePath: String
    let caption: String?
    let createdAt: Date
    var isHidden: Bool

    var imageURL: URL? {
        let encodedPath = storagePath
            .split(separator: "/", omittingEmptySubsequences: false)
            .map {
                String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)
                    ?? String($0)
            }
            .joined(separator: "/")

        return URL(string: "\(SupabaseConfig.projectURL)/storage/v1/object/public/shop-photos/\(encodedPath)")
    }

    var shop: Shop? {
        guard let shopName, !shopName.isEmpty,
              let shopLatitude, let shopLongitude else {
            return nil
        }

        return Shop(id: shopID,
                    name: shopName,
                    latitude: shopLatitude,
                    longitude: shopLongitude,
                    address: shopAddress ?? "")
    }

    var isOwnedByCurrentUser: Bool {
        AuthTokenStore.shared.userID?.uuidString.lowercased() == userID.lowercased()
    }
}

struct SuggestedShopPayload: Codable, Hashable, Sendable {
    var id: String
    var name: String
    var latitude: Double
    var longitude: Double
    var address: String
    var phoneNumber: String?
    var websiteURLString: String?
    var openingHours: String?
    var scheduleNotes: String?
    var publicNotes: String?
    var schedule: ShopSchedule?

    init(shop: Shop) {
        self.id = shop.id
        self.name = shop.name
        self.latitude = shop.latitude
        self.longitude = shop.longitude
        self.address = shop.address
        self.phoneNumber = shop.phoneNumber
        self.websiteURLString = shop.websiteURLString
        self.openingHours = shop.openingHours
        self.scheduleNotes = shop.scheduleNotes
        self.publicNotes = shop.publicNotes
        self.schedule = shop.schedule
    }

    var shop: Shop {
        Shop(id: id,
             name: name,
             latitude: latitude,
             longitude: longitude,
             address: address,
             phoneNumber: phoneNumber,
             websiteURLString: websiteURLString,
             openingHours: openingHours,
             scheduleNotes: scheduleNotes,
             publicNotes: publicNotes,
             schedule: schedule)
    }
}

struct ShopEditSuggestion: Identifiable, Hashable, Sendable {
    let id: String
    let shopID: String
    let shopName: String?
    let userID: String
    let payload: SuggestedShopPayload
    let note: String?
    let status: String
    let createdAt: Date
}

struct WishlistItem: Identifiable, Hashable, Sendable {
    let id: String
    let userID: String
    var title: String
    var note: String?
    var categoryID: String?
    var shopID: String?
    var targetPrice: Double?
    var currency: String
    var isFulfilled: Bool
    var photoPath: String?
    var referenceURL: String?
    var referencePageURL: String?
    let createdAt: Date
    var updatedAt: Date

    var referenceImageURL: URL? {
        photoURL ?? referenceURL.flatMap(URL.init(string:))
    }

    var isPinterestReference: Bool {
        referencePageURL?.lowercased().contains("pinterest.") == true
            || referenceURL?.lowercased().contains("pinimg.com") == true
    }

    var photoURL: URL? {
        guard let photoPath, !photoPath.isEmpty else { return nil }
        let encoded = photoPath
            .split(separator: "/", omittingEmptySubsequences: false)
            .map {
                String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)
                    ?? String($0)
            }
            .joined(separator: "/")
        return URL(string: "\(SupabaseConfig.projectURL)/storage/v1/object/public/shop-photos/\(encoded)")
    }
}

struct ShoppingListItem: Identifiable, Hashable, Sendable {
    let id: String
    let userID: String
    var title: String
    var quantity: Int
    var categoryID: String?
    var estimatedPrice: Double?
    var currency: String
    var isChecked: Bool
    var actualPrice: Double?
    var spentAt: Date?
    var shopName: String?
    var purchaseNote: String?
    let createdAt: Date
    var updatedAt: Date

    var spentTotal: Double? {
        actualPrice ?? lineTotal
    }

    var lineTotal: Double? {
        guard let estimatedPrice else { return nil }
        return estimatedPrice * Double(quantity)
    }
}

struct PriceEntry: Identifiable, Hashable, Sendable {
    let id: String
    let userID: String
    var shopID: String?
    var shopName: String?
    var itemName: String
    var price: Double
    var currency: String
    var note: String?
    var wishlistItemID: String?
    let createdAt: Date
}

struct Board: Identifiable, Hashable, Sendable {
    let id: String
    let userID: String
    var name: String
    var description: String?
    var isPublic: Bool
    let createdAt: Date
    var updatedAt: Date

    var isOwnedByCurrentUser: Bool {
        AuthTokenStore.shared.userID?.uuidString.lowercased() == userID.lowercased()
    }
}

struct ShopPhotoComment: Identifiable, Hashable, Sendable {
    let id: String
    let photoID: String
    let userID: String
    let authorName: String?
    let body: String
    let createdAt: Date

    var isOwnedByCurrentUser: Bool {
        AuthTokenStore.shared.userID?.uuidString.lowercased() == userID.lowercased()
    }
}

struct PhotoReport: Identifiable, Hashable, Sendable {
    let id: String
    let photoID: String
    let reporterID: String
    let reason: String
    let note: String?
    let createdAt: Date
}

struct ProfileSummary: Identifiable, Hashable, Codable, Sendable {
    let id: String
    let displayName: String?

    enum CodingKeys: String, CodingKey {
        case id
        case displayName = "display_name"
    }

    var name: String {
        let trimmed = displayName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "Thrifter" : trimmed
    }
}

struct FriendLeaderboardEntry: Identifiable, Decodable, Sendable {
    let userID: String
    let displayName: String?
    let shopsAdded: Int
    let photosUploaded: Int
    let points: Int
    let isMe: Bool

    var id: String { userID }

    var name: String {
        let trimmed = displayName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "Thrifter" : trimmed
    }

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case displayName = "display_name"
        case shopsAdded = "shops_added"
        case photosUploaded = "photos_uploaded"
        case points
        case isMe = "is_me"
    }
}

struct AdminDashboardStats: Decodable, Sendable {
    let pendingEditSuggestions: Int
    let pendingIssueReports: Int
    let photoReports: Int
    let hiddenPhotos: Int
    let profiles: Int
    let shops: Int
    let photos: Int
    let boardsVisible: Int

    enum CodingKeys: String, CodingKey {
        case profiles, shops, photos
        case pendingEditSuggestions = "pending_edit_suggestions"
        case pendingIssueReports = "pending_issue_reports"
        case photoReports = "photo_reports"
        case hiddenPhotos = "hidden_photos"
        case boardsVisible = "boards_visible"
    }
}

struct ShopIssueReport: Identifiable, Hashable, Sendable {
    let id: String
    let shopID: String
    let shopName: String?
    let userID: String
    let reason: String
    let note: String?
    let status: String
    let createdAt: Date
    let reviewedAt: Date?
}

enum PhotoReportReason: String, CaseIterable, Identifiable, Sendable {
    case inappropriate = "Inappropriate or explicit"
    case spam = "Spam or advertising"
    case wrongShop = "Not this shop"
    case copyright = "Copyright concern"
    case other = "Something else"

    var id: String { rawValue }
}

struct ShopReport: Identifiable, Hashable, Sendable {
    let id: String
    let shopID: String
    let deviceID: String?
    let userID: String?
    let rating: Int?
    let priceTier: ShopPriceTier?
    let categories: [String]
    let amenities: [String]
}

struct ShopConsensus: Sendable {
    private(set) var reportCount = 0

    private var ratingValues: [Int] = []
    private var priceValues: [ShopPriceTier] = []
    private var categoryCounts: [String: Int] = [:]
    private var amenityCounts: [String: Int] = [:]

    var ratingCount: Int { ratingValues.count }

    var ratingAverage: Double? {
        guard !ratingValues.isEmpty else { return nil }
        return Double(ratingValues.reduce(0, +)) / Double(ratingValues.count)
    }

    var ratingConfidence: Double {
        Double(ratingValues.count) / Double(max(reportCount, 1))
    }

    var priceCount: Int { priceValues.count }

    var dominantPriceTier: ShopPriceTier? {
        guard !priceValues.isEmpty else { return nil }
        let counts = Dictionary(grouping: priceValues, by: { $0 }).mapValues(\.count)
        return counts.max { $0.value < $1.value }?.key
    }

    var priceConfidence: Double {
        guard let dominantPriceTier else { return 0 }
        return Double(priceValues.filter { $0 == dominantPriceTier }.count) / Double(max(priceValues.count, 1))
    }

    func categoryConfidence(_ id: String) -> Double {
        Double(categoryCounts[id] ?? 0) / Double(max(reportCount, 1))
    }

    func amenityConfidence(_ id: String) -> Double {
        Double(amenityCounts[id] ?? 0) / Double(max(reportCount, 1))
    }

    var topCategories: [(id: String, confidence: Double)] {
        categoryCounts
            .map { (id: $0.key, confidence: Double($0.value) / Double(max(reportCount, 1))) }
            .sorted { $0.confidence > $1.confidence }
    }

    var topAmenities: [(id: String, confidence: Double)] {
        amenityCounts
            .map { (id: $0.key, confidence: Double($0.value) / Double(max(reportCount, 1))) }
            .sorted { $0.confidence > $1.confidence }
    }

    mutating func add(_ report: ShopReport) {
        let hasData = report.rating != nil
            || report.priceTier != nil
            || !report.categories.isEmpty
            || !report.amenities.isEmpty
        guard hasData else { return }

        reportCount += 1
        if let rating = report.rating {
            ratingValues.append(min(max(rating, 1), 5))
        }
        if let priceTier = report.priceTier {
            priceValues.append(priceTier)
        }
        for category in report.categories {
            categoryCounts[category, default: 0] += 1
        }
        for amenity in report.amenities {
            amenityCounts[amenity, default: 0] += 1
        }
    }
}

enum ShopIssueReason: String, CaseIterable, Identifiable, Sendable {
    case closed = "Permanently closed"
    case wrongAddress = "Wrong address"
    case wrongHours = "Wrong hours or dates"
    case notThrift = "Not a thrift shop or flea market"
    case duplicate = "Duplicate listing"
    case other = "Something else"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .closed: return "lock.fill"
        case .wrongAddress: return "mappin.slash"
        case .wrongHours: return "clock.badge.exclamationmark"
        case .notThrift: return "exclamationmark.triangle.fill"
        case .duplicate: return "doc.on.doc.fill"
        case .other: return "ellipsis.circle.fill"
        }
    }
}


extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
