import Foundation
import CoreLocation
import MapKit
import Combine
import UIKit

private struct StoredSettings: Codable {
    var searchRadiusKm = 25
    var filterMaxDistanceKm = 0
    var filterRequirePhone = false
    var filterRequireWebsite = false
    var filterOnlyCustom = false
    var filterOnlySaved = false
    var filterOnlyVisited = false
    var filterOnlyTrip = false
    var filterOpenNow: Bool?
    var sortOption: ShopSort = .distance
    var filterMinRating: Int?
    var filterPriceTier: ShopPriceTier?
    var filterAmenities: [String]?
    var selectedTagID: String?
    var searchCenterLatitude: Double?
    var searchCenterLongitude: Double?
    var searchCenterLabel: String?
}

private final class ShopSearchCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [Shop] = []
    private var errors: [any Error] = []

    func add(_ shops: [Shop]) {
        lock.lock()
        items.append(contentsOf: shops)
        lock.unlock()
    }

    func add(error: any Error) {
        lock.lock()
        errors.append(error)
        lock.unlock()
    }

    func snapshot() -> (items: [Shop], errors: [any Error]) {
        lock.lock()
        defer { lock.unlock() }
        return (items, errors)
    }
}

final class ShopStore: NSObject, ObservableObject, @unchecked Sendable {
    @Published var searchText = ""
    @Published var selectedTagID: String?

    @Published private(set) var shops: [Shop] = []

    @Published private(set) var savedShops: [Shop] = []
    @Published private(set) var visits: [Visit] = []
    @Published private(set) var customShops: [Shop] = []
    @Published private(set) var taggedShops: [Shop] = []
    @Published private(set) var shopTags: [String: [String]] = [:]
    @Published private(set) var shopNotes: [String: String] = [:]
    @Published private(set) var tripShopIDs: [String] = []
    @Published private(set) var tripShopCache: [Shop] = []

    @Published private(set) var communityShops: [Shop] = []
    @Published private(set) var externalShops: [Shop] = []
    @Published private(set) var externalShopTags: [String: [String]] = [:]
    @Published private(set) var isLoadingExternal = false
    @Published private(set) var isSyncing = false
    @Published private(set) var syncError: String?
    @Published private(set) var lastSyncedAt: Date?

    @Published private(set) var communityReportsByShop: [String: [ShopReport]] = [:]
    @Published private(set) var isLoadingReports = false
    @Published private(set) var reportSyncError: String?
    @Published private(set) var issueReportError: String?

    @Published private(set) var photosByShop: [String: [ShopPhoto]] = [:]
    @Published private(set) var photoFeed: [ShopPhoto] = []
    @Published private(set) var isLoadingPhotos = false
    @Published private(set) var photoError: String?

    @Published private(set) var photoLikeCounts: [String: Int] = [:]
    @Published private(set) var likedPhotoIDs: Set<String> = []
    @Published private(set) var photoComments: [String: [ShopPhotoComment]] = [:]
    @Published private(set) var isLoadingComments = false
    @Published private(set) var photoReports: [PhotoReport] = []
    @Published private(set) var moderationPhotos: [String: ShopPhoto] = [:]
    @Published private(set) var isModerating = false

    @Published private(set) var boards: [Board] = []
    @Published private(set) var boardPhotos: [String: [ShopPhoto]] = [:]
    @Published private(set) var pinterestConnected = false
    @Published private(set) var boardsError: String?
    @Published private(set) var isWorkingOnBoard = false

    @Published private(set) var editSuggestions: [ShopEditSuggestion] = []
    @Published private(set) var isLoadingEditSuggestions = false
    @Published private(set) var editSuggestionError: String?

    @Published private(set) var issueReports: [ShopIssueReport] = []
    @Published private(set) var isLoadingIssueReports = false
    @Published private(set) var issueReportsError: String?

    @Published private(set) var wishlist: [WishlistItem] = []
    @Published private(set) var wishlistMatches: [String: [WishlistItem]] = [:]
    @Published private(set) var shoppingList: [ShoppingListItem] = []
    @Published private(set) var priceEntries: [PriceEntry] = []
    @Published private(set) var listsError: String?
    @Published private(set) var isLoadingLists = false

    @Published private(set) var filterMaxDistanceKm = 0
    @Published private(set) var filterRequirePhone = false
    @Published private(set) var filterRequireWebsite = false
    @Published private(set) var filterOnlyCustom = false
    @Published private(set) var filterOnlySaved = false
    @Published private(set) var filterOnlyVisited = false
    @Published private(set) var filterOnlyTrip = false
    @Published private(set) var filterOpenNow = false
    @Published private(set) var filterMinRating = 0
    @Published private(set) var filterPriceTier: ShopPriceTier?
    @Published private(set) var filterAmenities: [String] = []
    @Published private(set) var sortOption: ShopSort = .distance
    @Published private(set) var searchRadiusKm = 25
    @Published private(set) var recentSearches: [String] = []
    @Published private(set) var shopRatings: [String: Int] = [:]
    @Published private(set) var shopAmenities: [String: [String]] = [:]
    @Published private(set) var shopPriceTiers: [String: ShopPriceTier] = [:]
    @Published private(set) var activity: [ActivityItem] = []
    @Published private(set) var displayName: String = ""

    @Published private(set) var userLocation: CLLocation?
    @Published private(set) var locationVersion = 0
    @Published private(set) var authorizationStatus: CLAuthorizationStatus = .notDetermined
    @Published private(set) var searchCenter: CLLocationCoordinate2D?
    @Published private(set) var searchCenterLabel: String?
    @Published private(set) var searchCenterVersion = 0

    @Published private(set) var isLoading = false
    @Published private(set) var hasSearched = false
    @Published private(set) var errorMessage: String?

    private let locationManager = CLLocationManager()
    private var cancellables = Set<AnyCancellable>()
    private var currentSearchID = UUID()

    private var reportsLoadedIDs: Set<String> = []
    private var reportsFetchToken = UUID()
    private var pendingReportWorkItems: [String: DispatchWorkItem] = [:]
    private let deviceIDKey = "thrifttap.v5.deviceID"

    private lazy var deviceID: String = {
        if let existing = UserDefaults.standard.string(forKey: deviceIDKey), !existing.isEmpty {
            return existing
        }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: deviceIDKey)
        return id
    }()

    private let savedKey = "thrifttap.v4.saved"
    private let visitsKey = "thrifttap.v4.visits"
    private let customKey = "thrifttap.v4.customShops"
    private let tagsKey = "thrifttap.v4.shopTags"
    private let taggedKey = "thrifttap.v4.taggedShops"
    private let notesKey = "thrifttap.v4.shopNotes"
    private let tripKey = "thrifttap.v4.trip"
    private let tripCacheKey = "thrifttap.v4.tripCache"
    private let settingsKey = "thrifttap.v4.settings"
    private let recentSearchesKey = "thrifttap.v4.recentSearches"
    private let ratingsKey = "thrifttap.v4.ratings"
    private let amenitiesKey = "thrifttap.v4.amenities"
    private let priceTiersKey = "thrifttap.v4.priceTiers"
    private let activityKey = "thrifttap.v4.activity"
    private let profileKey = "thrifttap.v4.profile"

    private let legacyKeys = [
        "thrifttap.saved",
        "thrifttap.checkins",
        "thrifttap.saved.shops.v2",
        "thrifttap.checkins.shops.v2",
        "thrifttap.custom.shops.v1",
        "thrifttap.v3.saved",
        "thrifttap.v3.visits",
        "thrifttap.v3.customShops",
        "thrifttap.v3.categories",
        "thrifttap.v3.shopTags",
        "thrifttap.v3.taggedShops",
        "thrifttap.v3.shopNotes",
        "thrifttap.v3.trip",
        "thrifttap.v3.settings",
        "thrifttap.v3.recentSearches",
        "thrifttap.v3.checkins",
        "thrifttap.v4.categories"
    ]

    private let distanceFormatter: MKDistanceFormatter = {
        let formatter = MKDistanceFormatter()
        formatter.unitStyle = .abbreviated
        return formatter
    }()

    override init() {
        super.init()
        legacyKeys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
        loadPersistedState()

        authorizationStatus = locationManager.authorizationStatus
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyHundredMeters

        $searchText
            .dropFirst()
            .debounce(for: .milliseconds(400), scheduler: RunLoop.main)
            .removeDuplicates()
            .sink { [weak self] _ in self?.searchNearby() }
            .store(in: &cancellables)
    }

    // MARK: - Location & search

    func start() {
        switch locationManager.authorizationStatus {
        case .notDetermined:
            locationManager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            locationManager.requestLocation()
        default:
            break
        }
    }

    var searchOrigin: CLLocation? {
        if let searchCenter {
            return CLLocation(latitude: searchCenter.latitude, longitude: searchCenter.longitude)
        }
        return userLocation
    }

    var searchOriginLabel: String {
        let label = searchCenterLabel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return label.isEmpty ? "your location" : label
    }

    var searchRadiusMeters: CLLocationDistance {
        CLLocationDistance(searchRadiusKm) * 1000
    }

    func setSearchCenter(coordinate: CLLocationCoordinate2D?, label: String?) {
        searchCenter = coordinate
        searchCenterLabel = coordinate == nil ? nil : label
        searchCenterVersion += 1
        persistSettings()
        searchNearby()
        Haptics.tap()
    }

    func clearSearchCenter() {
        setSearchCenter(coordinate: nil, label: nil)
    }

    func updateSearchRadius(km: Int) {
        let clamped = min(max(km, 1), 200)
        guard clamped != searchRadiusKm else { return }
        searchRadiusKm = clamped
        persistSettings()
        searchNearby()
    }

    func searchNearby() {
        guard let origin = searchOrigin else { return }

        let queries = resolvedQueries
        guard !queries.isEmpty else {
            shops = []
            externalShops = []
            externalShopTags = [:]
            externalCacheKey = nil
            externalCacheDate = nil
            externalFetchInFlightKey = nil
            externalRequestToken = UUID()
            isLoadingExternal = false
            hasSearched = false
            errorMessage = nil
            isLoading = false
            return
        }

        let searchID = UUID()
        currentSearchID = searchID
        isLoading = true
        errorMessage = nil

        fetchExternalShops(around: origin.coordinate, radiusMeters: searchRadiusMeters)

        let region = MKCoordinateRegion(center: origin.coordinate,
                                        latitudinalMeters: searchRadiusMeters * 2,
                                        longitudinalMeters: searchRadiusMeters * 2)
        let group = DispatchGroup()
        let collector = ShopSearchCollector()
        let originLatitude = origin.coordinate.latitude
        let originLongitude = origin.coordinate.longitude

        for query in queries {
            group.enter()
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = query
            request.region = region
            request.resultTypes = .pointOfInterest
            let search = MKLocalSearch(request: request)
            search.start { response, error in
                defer { group.leave() }
                if let error {
                    collector.add(error: error)
                    return
                }
                guard let items = response?.mapItems else { return }
                collector.add(items.compactMap(Shop.init(mapItem:)))
            }
        }

        group.notify(queue: .main) { [weak self] in
            guard let self, self.currentSearchID == searchID else { return }
            self.isLoading = false
            self.hasSearched = true

            let snapshot = collector.snapshot()
            let origin = CLLocation(latitude: originLatitude, longitude: originLongitude)

            var seen = Set<String>()
            let unique = snapshot.items.filter { seen.insert($0.id).inserted }
            let established = unique.filter(ShopClassifier.isEstablishedThrift)
            self.shops = established.sorted { $0.distance(from: origin) < $1.distance(from: origin) }
            self.syncReports(for: self.shops)
            self.refreshWishlistMatches()

            if established.isEmpty {
                self.errorMessage = snapshot.errors.isEmpty
                    ? "No established thrift shops or flea markets matched nearby."
                    : "Couldn't reach the maps service. Check your connection and try again."
            }
        }
    }

    private var externalCacheKey: String?
    private var externalCacheDate: Date?
    private var externalFetchInFlightKey: String?
    private var externalRequestToken = UUID()

    private func fetchExternalShops(around coordinate: CLLocationCoordinate2D,
                                    radiusMeters: CLLocationDistance) {
        let latitude = (coordinate.latitude * 100).rounded() / 100
        let longitude = (coordinate.longitude * 100).rounded() / 100
        let key = "\(latitude),\(longitude),\(Int(radiusMeters))"
        let fetchLatitude = coordinate.latitude
        let fetchLongitude = coordinate.longitude

        if key == externalCacheKey,
           let externalCacheDate,
           Date().timeIntervalSince(externalCacheDate) < 600 {
            return
        }
        if key == externalFetchInFlightKey { return }

        externalFetchInFlightKey = key
        let token = UUID()
        externalRequestToken = token
        isLoadingExternal = true

        Task { @MainActor [weak self] in
            do {
                let results = try await OpenStreetMapService.shared.fetchSecondHandShops(
                    latitude: fetchLatitude,
                    longitude: fetchLongitude,
                    radiusMeters: radiusMeters
                )
                guard let self, self.externalRequestToken == token else { return }
                self.externalFetchInFlightKey = nil
                self.externalCacheKey = key
                self.externalCacheDate = Date()
                self.externalShops = results.map(\.shop)
                self.externalShopTags = Dictionary(
                    results.map { ($0.shop.id, $0.categoryIDs) },
                    uniquingKeysWith: { $0 + $1 }
                )
                self.isLoadingExternal = false
                self.syncReports(for: self.externalShops)
            } catch {
                guard let self, self.externalRequestToken == token else { return }
                self.externalFetchInFlightKey = nil
                self.isLoadingExternal = false
            }
        }
    }

    var resolvedQueries: [String] {
        let text = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        if ShopClassifier.hasThriftSignal(text) {
            return [text]
        }
        return [text, "\(text) thrift store"]
    }

    func runSearch(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        searchText = trimmed
        recordSearch(trimmed)
        searchNearby()
    }

    func search(around coordinate: CLLocationCoordinate2D, label: String?) {
        searchCenter = coordinate
        searchCenterLabel = label
        persistSettings()
        searchNearby()
    }

    func recordSearch(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return }

        recentSearches.removeAll { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
        recentSearches.insert(trimmed, at: 0)
        if recentSearches.count > 8 {
            recentSearches = Array(recentSearches.prefix(8))
        }
        persistRecentSearches()
    }

    func clearRecentSearches() {
        recentSearches = []
        persistRecentSearches()
    }

    func distanceText(for shop: Shop) -> String {
        guard let origin = searchOrigin else { return "" }
        return distanceFormatter.string(fromDistance: shop.distance(from: origin))
    }

    var selectableShops: [Shop] {
        var seen = Set<String>()
        return (customShops + communityShops + externalShops + shops + savedShops + taggedShops + visits.map(\.shop) + tripShopCache)
            .filter { seen.insert($0.id).inserted }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // MARK: - Filters

    var hasActiveFilters: Bool {
        activeFilterCount > 0
    }

    var activeFilterCount: Int {
        var count = 0
        if filterMaxDistanceKm > 0 { count += 1 }
        if filterRequirePhone { count += 1 }
        if filterRequireWebsite { count += 1 }
        if filterOnlyCustom { count += 1 }
        if filterOnlySaved { count += 1 }
        if filterOnlyVisited { count += 1 }
        if filterOnlyTrip { count += 1 }
        if filterOpenNow { count += 1 }
        if filterMinRating > 0 { count += 1 }
        if filterPriceTier != nil { count += 1 }
        if !filterAmenities.isEmpty { count += 1 }
        if selectedTagID != nil { count += 1 }
        if sortOption != .distance { count += 1 }
        return count
    }

    func applyFilters(maxDistanceKm: Int,
                      requirePhone: Bool,
                      requireWebsite: Bool,
                      onlyCustom: Bool,
                      onlySaved: Bool,
                      onlyVisited: Bool,
                      onlyTrip: Bool,
                      openNow: Bool = false,
                      sort: ShopSort,
                      minRating: Int = 0,
                      priceTier: ShopPriceTier? = nil,
                      amenities: [String] = []) {
        filterMaxDistanceKm = max(0, maxDistanceKm)
        filterRequirePhone = requirePhone
        filterRequireWebsite = requireWebsite
        filterOnlyCustom = onlyCustom
        filterOnlySaved = onlySaved
        filterOnlyVisited = onlyVisited
        filterOnlyTrip = onlyTrip
        filterOpenNow = openNow
        sortOption = sort
        filterMinRating = min(max(minRating, 0), 5)
        filterPriceTier = priceTier
        filterAmenities = amenities
        persistSettings()
    }

    func resetFilters() {
        selectedTagID = nil
        applyFilters(maxDistanceKm: 0,
                     requirePhone: false,
                     requireWebsite: false,
                     onlyCustom: false,
                     onlySaved: false,
                     onlyVisited: false,
                     onlyTrip: false,
                     openNow: false,
                     sort: .distance)
    }

    func setSort(_ sort: ShopSort) {
        guard sort != sortOption else { return }
        sortOption = sort
        persistSettings()
        Haptics.tap()
    }

    func selectTag(_ id: String?) {
        guard selectedTagID != id else { return }
        selectedTagID = id
        persistSettings()
        Haptics.tap()
    }

    func toggleOnlySaved() {
        filterOnlySaved.toggle()
        persistSettings()
        Haptics.tap()
    }

    func toggleOnlyVisited() {
        filterOnlyVisited.toggle()
        persistSettings()
        Haptics.tap()
    }

    func toggleOnlyTrip() {
        filterOnlyTrip.toggle()
        persistSettings()
        Haptics.tap()
    }

    func toggleOpenNow() {
        filterOpenNow.toggle()
        persistSettings()
        Haptics.tap()
    }

    // MARK: - Visible results

    var visibleShops: [Shop] {
        let text = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        func matchesText(_ shop: Shop) -> Bool {
            text.isEmpty
                || shop.name.localizedCaseInsensitiveContains(text)
                || shop.address.localizedCaseInsensitiveContains(text)
        }

        let matchingCustom = customShops.filter(matchesText)
        let origin = searchOrigin
        let nearbyCommunity = origin.map { origin in
            communityShops.filter { $0.distance(from: origin) <= searchRadiusMeters }
        } ?? []
        let matchingExternal = (origin == nil || text.isEmpty) ? [] : externalShops.filter(matchesText)
        let searchResults = text.isEmpty ? [] : shops

        let pool = selectedTagID == nil
            ? matchingCustom + matchingExternal + nearbyCommunity + searchResults
            : matchingCustom + matchingExternal + nearbyCommunity + searchResults + taggedShops

        var seen = Set<String>()
        var merged = pool.filter { seen.insert($0.id).inserted }

        if let selectedTagID,
           availableCategories.contains(where: { $0.id == selectedTagID }) {
            merged = merged.filter { shop in
                let consensus = consensus(for: shop)
                if consensus.reportCount > 0 {
                    return consensus.categoryConfidence(selectedTagID) >= 0.5
                }
                return effectiveTagIDs(for: shop).contains(selectedTagID)
            }
        }

        if filterMaxDistanceKm > 0, let origin = searchOrigin {
            let limit = CLLocationDistance(filterMaxDistanceKm) * 1000
            merged = merged.filter { $0.distance(from: origin) <= limit }
        }
        if filterRequirePhone {
            merged = merged.filter { $0.phoneNumber?.isEmpty == false }
        }
        if filterRequireWebsite {
            merged = merged.filter { $0.websiteURLString?.isEmpty == false }
        }
        if filterMinRating > 0 {
            merged = merged.filter { shop in
                guard let average = consensus(for: shop).ratingAverage else { return false }
                return average >= Double(filterMinRating)
            }
        }
        if let filterPriceTier {
            merged = merged.filter { shop in
                consensus(for: shop).dominantPriceTier == filterPriceTier
            }
        }
        if !filterAmenities.isEmpty {
            merged = merged.filter { shop in
                let consensus = consensus(for: shop)
                guard consensus.reportCount > 0 else { return false }
                return filterAmenities.allSatisfy { consensus.amenityConfidence($0) >= 0.5 }
            }
        }
        if filterOnlyCustom {
            let customIDs = Set(customShops.map(\.id))
            merged = merged.filter { customIDs.contains($0.id) }
        }
        if filterOnlySaved {
            let savedIDs = Set(savedShops.map(\.id))
            merged = merged.filter { savedIDs.contains($0.id) }
        }
        if filterOnlyVisited {
            let visitedIDs = Set(visits.map(\.shop.id))
            merged = merged.filter { visitedIDs.contains($0.id) }
        }
        if filterOnlyTrip {
            let tripIDs = Set(tripShopIDs)
            merged = merged.filter { tripIDs.contains($0.id) }
        }
        if filterOpenNow {
            merged = merged.filter { $0.openState == true }
        }

        switch sortOption {
        case .distance:
            guard let origin = searchOrigin else { return merged }
            return merged.sorted { $0.distance(from: origin) < $1.distance(from: origin) }
        case .name:
            return merged.sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
        case .lastVisited:
            return merged.sorted {
                (lastVisit(for: $0)?.date ?? .distantPast) > (lastVisit(for: $1)?.date ?? .distantPast)
            }
        }
    }

    func shop(withID id: String) -> Shop? {
        if let shop = customShops.first(where: { $0.id == id }) { return shop }
        if let shop = communityShops.first(where: { $0.id == id }) { return shop }
        if let shop = externalShops.first(where: { $0.id == id }) { return shop }
        if let shop = shops.first(where: { $0.id == id }) { return shop }
        if let shop = taggedShops.first(where: { $0.id == id }) { return shop }
        if let shop = savedShops.first(where: { $0.id == id }) { return shop }
        return visits.first(where: { $0.shop.id == id })?.shop
    }

    func nearbyShop(near coordinate: CLLocationCoordinate2D,
                    excludingID: String? = nil,
                    radius: CLLocationDistance = 120) -> Shop? {
        let target = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        let candidates = customShops + communityShops + externalShops + shops + taggedShops + savedShops
        return candidates.first { shop in
            shop.id != excludingID
                && CLLocation(latitude: shop.latitude, longitude: shop.longitude)
                    .distance(from: target) <= radius
        }
    }

    // MARK: - Custom shops

    func isCustomShop(_ shop: Shop) -> Bool {
        customShops.contains { $0.id == shop.id }
    }

    func isCommunityShop(_ shop: Shop) -> Bool {
        communityShops.contains { $0.id == shop.id }
    }

    func isExternalShop(_ shop: Shop) -> Bool {
        externalShops.contains { $0.id == shop.id }
    }

    func syncCommunity() {
        guard SupabaseService.shared.isConfigured else { return }
        guard !isSyncing else { return }

        isSyncing = true
        syncError = nil

        Task { @MainActor [weak self] in
            do {
                let shops = try await SupabaseService.shared.fetchShops()
                guard let self else { return }
                self.communityShops = shops.map { Shop(remote: $0) }
                self.isSyncing = false
                self.lastSyncedAt = Date()
                self.syncReports(for: self.communityShops)
                self.refreshWishlistMatches()
            } catch {
                guard let self else { return }
                self.isSyncing = false
                self.syncError = error.localizedDescription
            }
        }
    }

    // MARK: - Community reports

    func consensus(for shop: Shop) -> ShopConsensus {
        let categories = shopTags[shop.id] ?? []
        let amenities = shopAmenities[shop.id] ?? []
        let rating = shopRatings[shop.id]
        let priceTier = shopPriceTiers[shop.id]
        let hasLocalData = !categories.isEmpty
            || !amenities.isEmpty
            || rating != nil
            || priceTier != nil

        let currentUserID = AuthTokenStore.shared.userID?.uuidString.lowercased()

        var result = ShopConsensus()
        for report in communityReportsByShop[shop.id] ?? [] {
            if let currentUserID, report.userID == currentUserID {
                continue
            }
            if report.userID == nil, report.deviceID == deviceID {
                continue
            }
            result.add(report)
        }

        if hasLocalData {
            result.add(ShopReport(id: "local:\(shop.id)",
                                  shopID: shop.id,
                                  deviceID: deviceID,
                                  userID: currentUserID,
                                  rating: rating,
                                  priceTier: priceTier,
                                  categories: categories,
                                  amenities: amenities))
        }
        return result
    }

    func syncReports(for shops: [Shop], force: Bool = false) {
        guard SupabaseService.shared.isConfigured else { return }

        var ids = Array(Set(shops.map(\.id))).filter { !$0.isEmpty }
        if !force {
            ids = ids.filter { !reportsLoadedIDs.contains($0) }
        }
        guard !ids.isEmpty else { return }
        let shopIDs = ids

        let token = UUID()
        reportsFetchToken = token
        isLoadingReports = true

        Task { @MainActor [weak self] in
            do {
                let reports = try await SupabaseService.shared.fetchReports(shopIDs: shopIDs)
                guard let self, self.reportsFetchToken == token else { return }
                var grouped: [String: [ShopReport]] = [:]
                for report in reports {
                    grouped[report.shopID, default: []].append(ShopReport(remote: report))
                }
                for (shopID, items) in grouped {
                    self.communityReportsByShop[shopID] = items
                }
                self.reportsLoadedIDs.formUnion(shopIDs)
                self.isLoadingReports = false
            } catch {
                guard let self, self.reportsFetchToken == token else { return }
                self.isLoadingReports = false
            }
        }
    }

    @MainActor
    func reportIssue(for shop: Shop,
                     reason: ShopIssueReason,
                     note: String?) async -> Bool {
        guard SupabaseService.shared.isConfigured else {
            issueReportError = "Data reports are unavailable right now."
            return false
        }
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let reportNote = (trimmed?.isEmpty ?? true) ? nil : trimmed

        do {
            try await SupabaseService.shared.submitIssueReport(shopID: shop.id,
                                                               shopName: shop.name,
                                                               deviceID: deviceID,
                                                               reason: reason.rawValue,
                                                               note: reportNote)
            issueReportError = nil
            return true
        } catch {
            issueReportError = error.localizedDescription
            return false
        }
    }

    private func scheduleReportSubmit(for shop: Shop) {
        guard SupabaseService.shared.isConfigured else { return }

        pendingReportWorkItems[shop.id]?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let report = NewShopReport(
                shopID: shop.id,
                shopName: shop.name,
                deviceID: self.deviceID,
                rating: self.shopRatings[shop.id],
                priceTier: self.shopPriceTiers[shop.id]?.rawValue,
                categories: Array(self.shopTags[shop.id] ?? []),
                amenities: Array(self.shopAmenities[shop.id] ?? [])
            )
            Task { @MainActor [weak self] in
                do {
                    try await SupabaseService.shared.submitReport(report)
                    guard let self else { return }
                    self.reportSyncError = nil
                    self.syncReports(for: [shop], force: true)
                } catch {
                    self?.reportSyncError = error.localizedDescription
                }
            }
        }
        pendingReportWorkItems[shop.id] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    @discardableResult
    func addCustomShop(name: String,
                       address: String,
                       coordinate: CLLocationCoordinate2D,
                       phoneNumber: String?,
                       websiteURLString: String?,
                       openingHours: String? = nil,
                       scheduleNotes: String? = nil,
                       publicNotes: String? = nil,
                       schedule: ShopSchedule? = nil) -> Shop {
        let shop = Shop(
            id: Shop.makeID(name: name, coordinate: coordinate),
            name: name,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            address: address,
            phoneNumber: phoneNumber,
            websiteURLString: websiteURLString,
            openingHours: openingHours,
            scheduleNotes: scheduleNotes,
            publicNotes: publicNotes,
            schedule: schedule
        )
        customShops.removeAll { $0.id == shop.id }
        customShops.insert(shop, at: 0)
        persistCustomShops()
        publishCustomShop(shop)
        recordActivity(.added, shop: shop, detail: nil)
        Haptics.success()
        return shop
    }

    @discardableResult
    func updateCustomShop(_ original: Shop,
                          name: String,
                          address: String,
                          coordinate: CLLocationCoordinate2D,
                          phoneNumber: String?,
                          websiteURLString: String?,
                          openingHours: String? = nil,
                          scheduleNotes: String? = nil,
                          publicNotes: String? = nil,
                          schedule: ShopSchedule? = nil) -> Shop {
        let updated = Shop(
            id: original.id,
            name: name,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            address: address,
            phoneNumber: phoneNumber,
            websiteURLString: websiteURLString,
            openingHours: openingHours,
            scheduleNotes: scheduleNotes,
            publicNotes: publicNotes,
            schedule: schedule
        )
        if let index = customShops.firstIndex(where: { $0.id == original.id }) {
            customShops[index] = updated
        } else {
            customShops.insert(updated, at: 0)
        }
        replaceShopReferences(id: original.id, with: updated)
        persistCustomShops()
        publishCustomShop(updated)
        recordActivity(.updated, shop: updated, detail: nil)
        refreshWishlistMatches()
        Haptics.success()
        return updated
    }

    private func publishCustomShop(_ shop: Shop) {
        guard SupabaseService.shared.isConfigured else { return }
        Task { @MainActor [weak self] in
            do {
                try await SupabaseService.shared.upsertShop(shop)
                guard let self else { return }
                self.communityShops.removeAll { $0.id == shop.id }
                self.communityShops.insert(shop, at: 0)
                self.refreshWishlistMatches()
            } catch {
                self?.reportSyncError = error.localizedDescription
            }
        }
    }

    func deleteCustomShop(_ shop: Shop) {
        customShops.removeAll { $0.id == shop.id }
        savedShops.removeAll { $0.id == shop.id }
        taggedShops.removeAll { $0.id == shop.id }
        visits.removeAll { $0.shop.id == shop.id }
        tripShopIDs.removeAll { $0 == shop.id }
        tripShopCache.removeAll { $0.id == shop.id }
        shopTags[shop.id] = nil
        shopNotes[shop.id] = nil
        shopRatings[shop.id] = nil
        shopAmenities[shop.id] = nil
        shopPriceTiers[shop.id] = nil
        persistCustomShops()
        persistSavedShops()
        persistTaggedShops()
        persistVisits()
        persistTrip()
        persistTripCache()
        persistShopTags()
        persistNotes()
        persistRatings()
        persistAmenities()
        persistPriceTiers()
        refreshWishlistMatches()
    }

    private func replaceShopReferences(id: String, with shop: Shop) {
        if let index = savedShops.firstIndex(where: { $0.id == id }) {
            savedShops[index] = shop
            persistSavedShops()
        }
        if let index = taggedShops.firstIndex(where: { $0.id == id }) {
            taggedShops[index] = shop
            persistTaggedShops()
        }
        var changedVisits = false
        for index in visits.indices where visits[index].shop.id == id {
            visits[index].shop = shop
            changedVisits = true
        }
        if changedVisits {
            persistVisits()
        }
    }

    // MARK: - Photos

    func photos(for shop: Shop) -> [ShopPhoto] {
        photosByShop[shop.id] ?? []
    }

    func loadPhotos(for shop: Shop, force: Bool = false) {
        guard SupabaseService.shared.isConfigured else { return }
        if !force, photosByShop[shop.id] != nil { return }

        isLoadingPhotos = true

        Task { @MainActor [weak self] in
            do {
                let remote = try await SupabaseService.shared.fetchPhotos(shopID: shop.id)
                guard let self else { return }
                let photos = remote.map { ShopPhoto(remote: $0) }
                self.photosByShop[shop.id] = photos
                self.isLoadingPhotos = false
                self.photoError = nil
                self.loadPhotoLikes(for: photos)
            } catch {
                guard let self else { return }
                self.isLoadingPhotos = false
                self.photoError = "Couldn't load photos right now."
            }
        }
    }

    func loadPhotoFeed(force: Bool = false) {
        guard SupabaseService.shared.isConfigured else { return }
        if !force, !photoFeed.isEmpty { return }

        isLoadingPhotos = true

        Task { @MainActor [weak self] in
            do {
                let remote = try await SupabaseService.shared.fetchRecentPhotos()
                guard let self else { return }
                let photos = remote.map { ShopPhoto(remote: $0) }
                self.photoFeed = photos
                self.isLoadingPhotos = false
                self.photoError = nil
                self.loadPhotoLikes(for: photos)
            } catch {
                guard let self else { return }
                self.isLoadingPhotos = false
                self.photoError = "Couldn't load photos right now."
            }
        }
    }

    private func photoFailureMessage(_ error: Error) -> String {
        let text = error.localizedDescription.lowercased()
        if text.contains("jwt") || text.contains("access denied") || text.contains("unauthorized") {
            return "Your session expired. Sign in again and try once more."
        }
        if text.contains("not signed in") {
            return "Sign in to post photos."
        }
        if text.contains("too large") || text.contains("payload") {
            return "That photo is too large."
        }
        return "Couldn't upload that photo. Please try again."
    }

    @MainActor
    func uploadPhoto(_ image: UIImage,
                     for shop: Shop,
                     caption: String?) async -> Bool {
        guard AuthTokenStore.shared.accessToken != nil else {
            photoError = SupabaseError.notSignedIn.localizedDescription
            return false
        }

        guard let data = ImageProcessing.jpegData(from: image) else {
            photoError = "That photo couldn't be prepared for upload."
            return false
        }

        do {
            let remote = try await SupabaseService.shared.uploadShopPhoto(
                shop: shop,
                jpegData: data,
                caption: caption
            )
            let photo = ShopPhoto(remote: remote)
            photosByShop[shop.id, default: []].insert(photo, at: 0)
            photoFeed.insert(photo, at: 0)
            if photoFeed.count > 100 {
                photoFeed = Array(photoFeed.prefix(100))
            }
            photoError = nil
            Haptics.success()
            return true
        } catch {
            photoError = photoFailureMessage(error)
            return false
        }
    }

    @MainActor
    func deletePhoto(_ photo: ShopPhoto) async -> Bool {
        do {
            try await SupabaseService.shared.deleteShopPhoto(photo)
            photosByShop[photo.shopID]?.removeAll { $0.id == photo.id }
            photoFeed.removeAll { $0.id == photo.id }
            photoError = nil
            Haptics.tap()
            return true
        } catch {
            photoError = photoFailureMessage(error)
            return false
        }
    }

    // MARK: - Photo social

    func loadPhotoLikes(for photos: [ShopPhoto]) {
        guard SupabaseService.shared.isConfigured, !photos.isEmpty else { return }
        let ids = photos.map(\.id)

        Task { @MainActor [weak self] in
            guard let likes = try? await SupabaseService.shared.fetchPhotoLikes(photoIDs: ids) else {
                return
            }

            let currentUserID = AuthTokenStore.shared.userID?.uuidString.lowercased()
            guard let self else { return }

            for id in ids {
                self.photoLikeCounts[id] = 0
                self.likedPhotoIDs.remove(id)
            }
            for like in likes {
                self.photoLikeCounts[like.photoID, default: 0] += 1
                if let currentUserID,
                   like.userID.lowercased() == currentUserID {
                    self.likedPhotoIDs.insert(like.photoID)
                }
            }
        }
    }

    func loadComments(for photo: ShopPhoto, force: Bool = false) {
        if !force, photoComments[photo.id] != nil { return }
        isLoadingComments = true

        Task { @MainActor [weak self] in
            do {
                let remote = try await SupabaseService.shared.fetchPhotoComments(photoID: photo.id)
                guard let self else { return }
                self.photoComments[photo.id] = remote.map { ShopPhotoComment(remote: $0) }
                self.isLoadingComments = false
            } catch {
                guard let self else { return }
                self.isLoadingComments = false
            }
        }
    }

    @MainActor
    func togglePhotoLike(_ photo: ShopPhoto) async -> Bool {
        guard AuthTokenStore.shared.accessToken != nil else {
            photoError = "Sign in to like photos."
            return false
        }

        let wasLiked = likedPhotoIDs.contains(photo.id)

        do {
            if wasLiked {
                try await SupabaseService.shared.removePhotoLike(photoID: photo.id)
                likedPhotoIDs.remove(photo.id)
                photoLikeCounts[photo.id] = max((photoLikeCounts[photo.id] ?? 1) - 1, 0)
            } else {
                try await SupabaseService.shared.addPhotoLike(photoID: photo.id)
                likedPhotoIDs.insert(photo.id)
                photoLikeCounts[photo.id] = (photoLikeCounts[photo.id] ?? 0) + 1
            }
            photoError = nil
            Haptics.tap()
            return true
        } catch {
            photoError = photoFailureMessage(error)
            return false
        }
    }

    @MainActor
    func addComment(to photo: ShopPhoto, body: String) async -> Bool {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        guard trimmed.count <= 500 else {
            photoError = "Comments are limited to 500 characters."
            return false
        }

        let author = displayName.isEmpty ? "Thrifter" : displayName

        do {
            let remote = try await SupabaseService.shared.addPhotoComment(
                photoID: photo.id,
                body: trimmed,
                authorName: author
            )
            let comment = ShopPhotoComment(remote: remote)
            photoComments[photo.id, default: []].append(comment)
            photoError = nil
            return true
        } catch {
            photoError = photoFailureMessage(error)
            return false
        }
    }

    @MainActor
    func deleteComment(_ comment: ShopPhotoComment) async -> Bool {
        do {
            try await SupabaseService.shared.deletePhotoComment(id: comment.id)
            photoComments[comment.photoID]?.removeAll { $0.id == comment.id }
            return true
        } catch {
            photoError = photoFailureMessage(error)
            return false
        }
    }

    @MainActor
    func reportPhoto(_ photo: ShopPhoto,
                     reason: PhotoReportReason,
                     note: String?) async -> Bool {
        do {
            try await SupabaseService.shared.submitPhotoReport(
                photoID: photo.id,
                reason: reason.rawValue,
                note: note
            )
            photoError = nil
            return true
        } catch {
            photoError = photoFailureMessage(error)
            return false
        }
    }

    @MainActor
    func loadPhotoReports() async {
        guard AuthTokenStore.shared.accessToken != nil else { return }
        isModerating = true

        do {
            let remote = try await SupabaseService.shared.fetchPhotoReports()
            let reports = remote.map { PhotoReport(remote: $0) }
            let photos = try await SupabaseService.shared.fetchPhotosByIDs(
                Array(Set(reports.map(\.photoID)))
            )

            var byID: [String: ShopPhoto] = [:]
            for remotePhoto in photos {
                let photo = ShopPhoto(remote: remotePhoto)
                byID[photo.id] = photo
            }

            photoReports = reports
            moderationPhotos = byID
            isModerating = false
        } catch {
            photoError = photoFailureMessage(error)
            isModerating = false
        }
    }

    @MainActor
    func setPhotoHidden(_ photo: ShopPhoto, hidden: Bool) async -> Bool {
        do {
            try await SupabaseService.shared.setPhotoHidden(photoID: photo.id, hidden: hidden)
            if hidden {
                photosByShop[photo.shopID]?.removeAll { $0.id == photo.id }
                photoFeed.removeAll { $0.id == photo.id }
            }
            var stored = moderationPhotos[photo.id] ?? photo
            stored.isHidden = hidden
            moderationPhotos[photo.id] = stored
            return true
        } catch {
            photoError = photoFailureMessage(error)
            return false
        }
    }

    // MARK: - Boards

    @MainActor
    func loadBoards() async {
        guard AuthTokenStore.shared.accessToken != nil else { return }
        isWorkingOnBoard = true

        do {
            let remote = try await SupabaseService.shared.fetchBoards()
            boards = remote.map { Board(remote: $0) }
            boardsError = nil
        } catch {
            boardsError = error.localizedDescription
        }

        isWorkingOnBoard = false
    }

    @MainActor
    func createBoard(name: String,
                     description: String?,
                     isPublic: Bool) async -> Board? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            boardsError = "Give the board a name."
            return nil
        }

        do {
            let remote = try await SupabaseService.shared.createBoard(
                name: trimmed,
                description: description?.trimmingCharacters(in: .whitespacesAndNewlines),
                isPublic: isPublic
            )
            let board = Board(remote: remote)
            boards.insert(board, at: 0)
            boardPhotos[board.id] = []
            boardsError = nil
            return board
        } catch {
            boardsError = error.localizedDescription
            return nil
        }
    }

    @MainActor
    func deleteBoard(_ board: Board) async -> Bool {
        do {
            try await SupabaseService.shared.deleteBoard(id: board.id)
            boards.removeAll { $0.id == board.id }
            boardPhotos[board.id] = nil
            return true
        } catch {
            boardsError = error.localizedDescription
            return false
        }
    }

    @MainActor
    func loadBoardPhotos(_ board: Board, force: Bool = false) async {
        if !force, boardPhotos[board.id] != nil { return }

        do {
            let ids = try await SupabaseService.shared.fetchBoardPhotoIDs(boardID: board.id)
            let remotePhotos = try await SupabaseService.shared.fetchPhotosByIDs(ids)
            boardPhotos[board.id] = remotePhotos.map { ShopPhoto(remote: $0) }
            boardsError = nil
        } catch {
            boardsError = error.localizedDescription
        }
    }

    @MainActor
    func addPhoto(_ photo: ShopPhoto, to board: Board) async -> Bool {
        do {
            try await SupabaseService.shared.addPhotoToBoard(boardID: board.id, photoID: photo.id)
            var photos = boardPhotos[board.id] ?? []
            if !photos.contains(where: { $0.id == photo.id }) {
                photos.insert(photo, at: 0)
            }
            boardPhotos[board.id] = photos
            boardsError = nil
            Haptics.success()
            return true
        } catch {
            boardsError = error.localizedDescription
            return false
        }
    }

    @MainActor
    func removePhoto(_ photo: ShopPhoto, from board: Board) async -> Bool {
        do {
            try await SupabaseService.shared.removePhotoFromBoard(boardID: board.id,
                                                                  photoID: photo.id)
            boardPhotos[board.id]?.removeAll { $0.id == photo.id }
            return true
        } catch {
            boardsError = error.localizedDescription
            return false
        }
    }

    // MARK: - Pinterest

    @MainActor
    func refreshPinterestStatus() async {
        guard AuthTokenStore.shared.accessToken != nil else {
            pinterestConnected = false
            return
        }

        pinterestConnected = (try? await SupabaseService.shared.isPinterestConnected()) ?? false
    }

    @MainActor
    func startPinterestConnection() async -> URL? {
        do {
            return try await SupabaseService.shared.startPinterestOAuth()
        } catch {
            boardsError = error.localizedDescription
            return nil
        }
    }

    @MainActor
    func exportBoard(_ board: Board) async -> PinterestExportResult? {
        let photos = boardPhotos[board.id] ?? []
        guard !photos.isEmpty else {
            boardsError = "Add at least one photo to the board first."
            return nil
        }

        isWorkingOnBoard = true
        defer { isWorkingOnBoard = false }

        do {
            let result = try await SupabaseService.shared.exportBoardToPinterest(
                name: board.name,
                description: board.description,
                photoIDs: photos.map(\.id),
                isPublic: board.isPublic
            )
            boardsError = nil
            return result
        } catch {
            boardsError = error.localizedDescription
            return nil
        }
    }

    @MainActor
    func disconnectPinterest() async {
        do {
            try await SupabaseService.shared.disconnectPinterest()
            pinterestConnected = false
        } catch {
            boardsError = error.localizedDescription
        }
    }

    // MARK: - Edit suggestions

    @MainActor
    func submitEditSuggestion(shop: Shop,
                              payload: SuggestedShopPayload,
                              note: String?) async -> Bool {
        do {
            try await SupabaseService.shared.submitEditSuggestion(
                shop: shop,
                payload: payload,
                note: note?.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            editSuggestionError = nil
            return true
        } catch {
            editSuggestionError = error.localizedDescription
            return false
        }
    }

    @MainActor
    func loadEditSuggestions() async {
        guard AuthTokenStore.shared.accessToken != nil else { return }
        isLoadingEditSuggestions = true

        do {
            let remote = try await SupabaseService.shared.fetchEditSuggestions()
            editSuggestions = remote.map { ShopEditSuggestion(remote: $0) }
            editSuggestionError = nil
        } catch {
            editSuggestionError = error.localizedDescription
        }

        isLoadingEditSuggestions = false
    }

    @MainActor
    func approveEditSuggestion(_ suggestion: ShopEditSuggestion) async -> Bool {
        do {
            try await SupabaseService.shared.approveEditSuggestion(suggestion)
            editSuggestions.removeAll { $0.id == suggestion.id }
            editSuggestionError = nil
            syncCommunity()
            return true
        } catch {
            editSuggestionError = error.localizedDescription
            return false
        }
    }

    @MainActor
    func rejectEditSuggestion(_ suggestion: ShopEditSuggestion) async -> Bool {
        do {
            try await SupabaseService.shared.rejectEditSuggestion(suggestion)
            editSuggestions.removeAll { $0.id == suggestion.id }
            editSuggestionError = nil
            return true
        } catch {
            editSuggestionError = error.localizedDescription
            return false
        }
    }

    // MARK: - Issue reports

    @MainActor
    func loadIssueReports() async {
        guard AuthTokenStore.shared.accessToken != nil else { return }
        isLoadingIssueReports = true

        do {
            let remote = try await SupabaseService.shared.fetchIssueReports()
            issueReports = remote.map { ShopIssueReport(remote: $0) }
            issueReportsError = nil
        } catch {
            issueReportsError = error.localizedDescription
        }

        isLoadingIssueReports = false
    }

    @MainActor
    func resolveIssueReport(_ report: ShopIssueReport) async -> Bool {
        do {
            try await SupabaseService.shared.reviewIssueReport(id: report.id, status: "resolved")
            issueReports.removeAll { $0.id == report.id }
            issueReportsError = nil
            return true
        } catch {
            issueReportsError = error.localizedDescription
            return false
        }
    }

    @MainActor
    func dismissIssueReport(_ report: ShopIssueReport) async -> Bool {
        do {
            try await SupabaseService.shared.reviewIssueReport(id: report.id, status: "dismissed")
            issueReports.removeAll { $0.id == report.id }
            issueReportsError = nil
            return true
        } catch {
            issueReportsError = error.localizedDescription
            return false
        }
    }

    // MARK: - Wishlist, shopping list, prices

    @MainActor
    func loadPersonalLists() async {
        guard AuthTokenStore.shared.accessToken != nil else { return }
        isLoadingLists = true
        listsError = nil

        do {
            async let wishlistRequest = SupabaseService.shared.fetchWishlist()
            async let shoppingRequest = SupabaseService.shared.fetchShoppingList()
            async let pricesRequest = SupabaseService.shared.fetchPriceEntries()

            let remoteWishlist = try await wishlistRequest
            let remoteShopping = try await shoppingRequest
            let remotePrices = try await pricesRequest

            wishlist = remoteWishlist.map { WishlistItem(remote: $0) }
            shoppingList = remoteShopping.map { ShoppingListItem(remote: $0) }
            priceEntries = remotePrices.map { PriceEntry(remote: $0) }
        } catch {
            listsError = error.localizedDescription
        }

        isLoadingLists = false
        refreshWishlistMatches()
    }

    func clearPersonalLists() {
        wishlist = []
        wishlistMatches = [:]
        shoppingList = []
        priceEntries = []
        listsError = nil
        boards = []
        boardPhotos = [:]
        pinterestConnected = false
        boardsError = nil
        editSuggestions = []
        editSuggestionError = nil
        issueReports = []
        issueReportsError = nil
        likedPhotoIDs = []
        photoLikeCounts = [:]
        photoComments = [:]
        photoReports = []
        moderationPhotos = [:]
    }

    @MainActor
    func addWishlistItem(title: String,
                         note: String?,
                         categoryID: String?,
                         shopID: String?,
                         targetPrice: Double?,
                         currency: String = "USD",
                         photoPath: String? = nil,
                         referenceURL: String? = nil,
                         referencePageURL: String? = nil) async -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            listsError = "Give the wishlist item a title."
            return false
        }

        do {
            let remote = try await SupabaseService.shared.addWishlistItem(
                title: trimmed,
                note: note?.trimmingCharacters(in: .whitespacesAndNewlines),
                categoryID: categoryID,
                shopID: shopID,
                targetPrice: targetPrice,
                currency: currency,
                photoPath: photoPath,
                referenceURL: referenceURL,
                referencePageURL: referencePageURL
            )
            wishlist.insert(WishlistItem(remote: remote), at: 0)
            refreshWishlistMatches()
            listsError = nil
            return true
        } catch {
            listsError = error.localizedDescription
            return false
        }
    }

    @MainActor
    func uploadWishlistPhoto(_ image: UIImage) async -> String? {
        guard let data = ImageProcessing.jpegData(from: image) else {
            listsError = "That photo couldn't be prepared for upload."
            return nil
        }

        do {
            let path = try await SupabaseService.shared.uploadWishlistPhoto(jpegData: data)
            listsError = nil
            return path
        } catch {
            listsError = error.localizedDescription
            return nil
        }
    }

    @MainActor
    func setWishlistPhoto(_ item: WishlistItem, image: UIImage) async -> Bool {
        guard let path = await uploadWishlistPhoto(image) else { return false }

        do {
            try await SupabaseService.shared.updateWishlistPhoto(id: item.id, photoPath: path)
            if let oldPath = item.photoPath, oldPath != path {
                await SupabaseService.shared.deleteWishlistPhoto(path: oldPath)
            }
            if let index = wishlist.firstIndex(where: { $0.id == item.id }) {
                wishlist[index].photoPath = path
                wishlist[index].referenceURL = nil
                wishlist[index].referencePageURL = nil
            }
            return true
        } catch {
            listsError = error.localizedDescription
            return false
        }
    }

    @MainActor
    func setWishlistReference(_ item: WishlistItem,
                              imageURL: String,
                              pageURL: String?) async -> Bool {
        do {
            try await SupabaseService.shared.updateWishlistReference(
                id: item.id,
                imageURL: imageURL,
                pageURL: pageURL
            )

            if let oldPath = item.photoPath {
                await SupabaseService.shared.deleteWishlistPhoto(path: oldPath)
            }

            if let index = wishlist.firstIndex(where: { $0.id == item.id }) {
                wishlist[index].photoPath = nil
                wishlist[index].referenceURL = imageURL
                wishlist[index].referencePageURL = pageURL
            }
            listsError = nil
            return true
        } catch {
            listsError = error.localizedDescription
            return false
        }
    }

    @MainActor
    func toggleWishlistFulfilled(_ item: WishlistItem) async {
        let next = !item.isFulfilled

        do {
            try await SupabaseService.shared.setWishlistFulfilled(id: item.id, fulfilled: next)
            if let index = wishlist.firstIndex(where: { $0.id == item.id }) {
                wishlist[index].isFulfilled = next
            }
            refreshWishlistMatches()
            listsError = nil
        } catch {
            listsError = error.localizedDescription
        }
    }

    @MainActor
    func deleteWishlistItem(_ item: WishlistItem) async {
        do {
            try await SupabaseService.shared.deleteWishlistItem(id: item.id, photoPath: item.photoPath)
            wishlist.removeAll { $0.id == item.id }
            refreshWishlistMatches()
        } catch {
            listsError = error.localizedDescription
        }
    }

    @MainActor
    func addShoppingItem(title: String,
                         quantity: Int,
                         categoryID: String?,
                         estimatedPrice: Double?,
                         currency: String = "USD",
                         actualPrice: Double? = nil,
                         spentAt: Date? = nil,
                         shopName: String? = nil,
                         purchaseNote: String? = nil,
                         isChecked: Bool = false) async -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            listsError = "Give the shopping item a title."
            return false
        }

        do {
            let remote = try await SupabaseService.shared.addShoppingItem(
                title: trimmed,
                quantity: min(max(quantity, 1), 99),
                categoryID: categoryID,
                estimatedPrice: estimatedPrice,
                currency: currency,
                actualPrice: actualPrice,
                spentAt: spentAt,
                shopName: shopName,
                purchaseNote: purchaseNote,
                isChecked: isChecked
            )
            shoppingList.insert(ShoppingListItem(remote: remote), at: 0)
            listsError = nil
            return true
        } catch {
            listsError = error.localizedDescription
            return false
        }
    }

    @MainActor
    func addShoppingPurchase(title: String,
                             quantity: Int,
                             amount: Double,
                             shopName: String?,
                             note: String?,
                             currency: String = "USD") async -> Bool {
        await addShoppingItem(
            title: title,
            quantity: quantity,
            categoryID: nil,
            estimatedPrice: nil,
            currency: currency,
            actualPrice: amount,
            spentAt: Date(),
            shopName: shopName?.trimmingCharacters(in: .whitespacesAndNewlines),
            purchaseNote: note?.trimmingCharacters(in: .whitespacesAndNewlines),
            isChecked: true
        )
    }

    @MainActor
    func toggleShoppingItem(_ item: ShoppingListItem) async {
        let next = !item.isChecked

        do {
            try await SupabaseService.shared.setShoppingItemChecked(id: item.id, checked: next)
            if let index = shoppingList.firstIndex(where: { $0.id == item.id }) {
                shoppingList[index].isChecked = next
            }
            listsError = nil
        } catch {
            listsError = error.localizedDescription
        }
    }

    @MainActor
    func recordShoppingSpend(_ item: ShoppingListItem,
                             amount: Double,
                             shopName: String?,
                             note: String?) async -> Bool {
        guard amount >= 0 else {
            listsError = "Enter a valid amount."
            return false
        }

        let trimmedShop = shopName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let spentAt = Date()

        do {
            try await SupabaseService.shared.recordShoppingSpend(
                id: item.id,
                amount: amount,
                shopName: (trimmedShop?.isEmpty ?? true) ? nil : trimmedShop,
                note: (trimmedNote?.isEmpty ?? true) ? nil : trimmedNote,
                spentAt: spentAt
            )

            if let index = shoppingList.firstIndex(where: { $0.id == item.id }) {
                shoppingList[index].actualPrice = amount
                shoppingList[index].spentAt = spentAt
                shoppingList[index].shopName = (trimmedShop?.isEmpty ?? true) ? nil : trimmedShop
                shoppingList[index].purchaseNote = (trimmedNote?.isEmpty ?? true) ? nil : trimmedNote
                shoppingList[index].isChecked = true
            }
            listsError = nil
            return true
        } catch {
            listsError = error.localizedDescription
            return false
        }
    }

    @MainActor
    func deleteShoppingItem(_ item: ShoppingListItem) async {
        do {
            try await SupabaseService.shared.deleteShoppingItem(id: item.id)
            shoppingList.removeAll { $0.id == item.id }
        } catch {
            listsError = error.localizedDescription
        }
    }

    @MainActor
    func clearCheckedShoppingItems() async {
        for item in shoppingList where item.isChecked {
            await deleteShoppingItem(item)
        }
    }

    @MainActor
    func addPriceEntry(shopID: String?,
                       shopName: String?,
                       itemName: String,
                       price: Double,
                       currency: String = "USD",
                       note: String?,
                       wishlistItemID: String?) async -> Bool {
        let trimmed = itemName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, price >= 0 else {
            listsError = "Enter an item and a valid price."
            return false
        }

        do {
            let remote = try await SupabaseService.shared.addPriceEntry(
                shopID: shopID,
                shopName: shopName,
                itemName: trimmed,
                price: price,
                currency: currency,
                note: note?.trimmingCharacters(in: .whitespacesAndNewlines),
                wishlistItemID: wishlistItemID
            )
            priceEntries.insert(PriceEntry(remote: remote), at: 0)
            listsError = nil
            return true
        } catch {
            listsError = error.localizedDescription
            return false
        }
    }

    @MainActor
    func deletePriceEntry(_ entry: PriceEntry) async {
        do {
            try await SupabaseService.shared.deletePriceEntry(id: entry.id)
            priceEntries.removeAll { $0.id == entry.id }
        } catch {
            listsError = error.localizedDescription
        }
    }

    // MARK: - Categories

    var availableCategories: [ShopTag] {
        ShopTag.presets
    }

    func categories(for shop: Shop) -> [ShopTag] {
        let ids = effectiveTagIDs(forShopID: shop.id)
        return availableCategories.filter { ids.contains($0.id) }
    }

    func isTagged(_ shop: Shop, with category: ShopTag) -> Bool {
        effectiveTagIDs(forShopID: shop.id).contains(category.id)
    }

    func toggleTag(_ category: ShopTag, for shop: Shop) {
        var ids = Array(effectiveTagIDs(forShopID: shop.id))
        if let index = ids.firstIndex(of: category.id) {
            ids.remove(at: index)
        } else {
            ids.append(category.id)
        }
        externalShopTags[shop.id]?.removeAll { $0 == category.id }

        if ids.isEmpty {
            shopTags[shop.id] = nil
            taggedShops.removeAll { $0.id == shop.id }
            recordActivity(.tagged, shop: shop, detail: "Removed \(category.name)")
        } else {
            shopTags[shop.id] = ids
            taggedShops.removeAll { $0.id == shop.id }
            taggedShops.insert(shop, at: 0)
            recordActivity(.tagged, shop: shop, detail: category.name)
        }

        persistShopTags()
        persistTaggedShops()
        refreshWishlistMatches()
        Haptics.tap()
        scheduleReportSubmit(for: shop)
    }

    func shopCount(for category: ShopTag) -> Int {
        allKnownShops.reduce(0) { count, shop in
            let consensus = consensus(for: shop)
            let matches: Bool
            if consensus.reportCount > 0 {
                matches = consensus.categoryConfidence(category.id) >= 0.5
            } else {
                matches = effectiveTagIDs(forShopID: shop.id).contains(category.id)
            }
            return count + (matches ? 1 : 0)
        }
    }

    var wishlistMatchShopCount: Int {
        wishlistMatches.count
    }

    func wishlistMatchItems(for shop: Shop) -> [WishlistItem] {
        wishlistMatches[shop.id] ?? []
    }

    func refreshWishlistMatches() {
        let activeItems = wishlist.filter {
            !$0.isFulfilled && ($0.categoryID != nil || $0.shopID != nil)
        }
        guard !activeItems.isEmpty else {
            wishlistMatches = [:]
            return
        }

        var matches: [String: [WishlistItem]] = [:]

        for shop in allKnownShops {
            let categoryIDs = effectiveTagIDs(forShopID: shop.id)
            let consensusIDs = Set(
                consensus(for: shop).topCategories
                    .filter { $0.confidence >= 0.5 }
                    .map(\.id)
            )

            let matchingItems = activeItems.filter { item in
                if item.shopID == shop.id { return true }
                guard let categoryID = item.categoryID else { return false }
                return categoryIDs.contains(categoryID) || consensusIDs.contains(categoryID)
            }

            if !matchingItems.isEmpty {
                matches[shop.id] = matchingItems
            }
        }

        wishlistMatches = matches
    }

    private var allKnownShops: [Shop] {
        var seen = Set<String>()
        return (customShops + communityShops + externalShops + shops + taggedShops + savedShops + visits.map(\.shop))
            .filter { seen.insert($0.id).inserted }
    }

    private func effectiveTagIDs(forShopID id: String) -> Set<String> {
        Set(shopTags[id] ?? []).union(externalShopTags[id] ?? [])
    }

    private func effectiveTagIDs(for shop: Shop) -> [String] {
        Array(effectiveTagIDs(forShopID: shop.id))
    }

    // MARK: - Ratings & attributes

    func rating(for shop: Shop) -> Int? {
        shopRatings[shop.id]
    }

    func setRating(_ rating: Int, for shop: Shop) {
        let clamped = min(max(rating, 0), 5)
        if clamped == 0 {
            shopRatings[shop.id] = nil
            recordActivity(.rated, shop: shop, detail: "Cleared rating")
        } else {
            shopRatings[shop.id] = clamped
            recordActivity(.rated, shop: shop, detail: "\(clamped) star\(clamped == 1 ? "" : "s")")
        }
        persistRatings()
        Haptics.tap()
        scheduleReportSubmit(for: shop)
    }

    func amenities(for shop: Shop) -> [ShopAmenity] {
        let ids = Set(shopAmenities[shop.id] ?? [])
        return ShopAmenity.presets.filter { ids.contains($0.id) }
    }

    func hasAmenity(_ amenity: ShopAmenity, for shop: Shop) -> Bool {
        shopAmenities[shop.id]?.contains(amenity.id) ?? false
    }

    func toggleAmenity(_ amenity: ShopAmenity, for shop: Shop) {
        var ids = shopAmenities[shop.id] ?? []
        if let index = ids.firstIndex(of: amenity.id) {
            ids.remove(at: index)
            recordActivity(.tagged, shop: shop, detail: "Removed \(amenity.name)")
        } else {
            ids.append(amenity.id)
            recordActivity(.tagged, shop: shop, detail: amenity.name)
        }

        if ids.isEmpty {
            shopAmenities[shop.id] = nil
        } else {
            shopAmenities[shop.id] = ids
        }
        persistAmenities()
        Haptics.tap()
        scheduleReportSubmit(for: shop)
    }

    func priceTier(for shop: Shop) -> ShopPriceTier? {
        shopPriceTiers[shop.id]
    }

    func setPriceTier(_ tier: ShopPriceTier?, for shop: Shop) {
        if let tier {
            shopPriceTiers[shop.id] = tier
            recordActivity(.tagged, shop: shop, detail: tier.rawValue)
        } else {
            shopPriceTiers[shop.id] = nil
        }
        persistPriceTiers()
        Haptics.tap()
        scheduleReportSubmit(for: shop)
    }

    // MARK: - Progress

    var stats: ShopStats {
        var result = ShopStats()
        result.distinctVisited = Set(visits.map(\.shop.id)).count
        result.totalVisits = visits.count
        result.saved = savedShops.count
        result.added = customShops.count
        result.rated = shopRatings.count
        result.tagged = shopTags.values.reduce(0) { $0 + $1.count }
        result.tripStops = tripShopIDs.count
        result.points = result.totalVisits * 10
            + result.saved * 5
            + result.added * 25
            + result.rated * 5
            + result.tagged * 3
            + result.tripStops * 5
        return result
    }

    var achievements: [Achievement] {
        let s = stats
        return [
            Achievement(id: "first_save", name: "First Save", detail: "Save your first shop", icon: "heart.fill", current: s.saved, target: 1),
            Achievement(id: "collector", name: "Collector", detail: "Save 10 shops", icon: "heart.circle.fill", current: s.saved, target: 10),
            Achievement(id: "first_visit", name: "First Visit", detail: "Check in at a shop", icon: "mappin.circle.fill", current: s.totalVisits, target: 1),
            Achievement(id: "regular", name: "Regular", detail: "Check in 10 times", icon: "clock.fill", current: s.totalVisits, target: 10),
            Achievement(id: "scout", name: "Scout", detail: "Add a shop", icon: "plus.circle.fill", current: s.added, target: 1),
            Achievement(id: "cartographer", name: "Cartographer", detail: "Add 5 shops", icon: "map.fill", current: s.added, target: 5),
            Achievement(id: "critic", name: "Critic", detail: "Rate a shop", icon: "star.fill", current: s.rated, target: 1),
            Achievement(id: "critic_pro", name: "Critic Pro", detail: "Rate 10 shops", icon: "star.circle.fill", current: s.rated, target: 10),
            Achievement(id: "organizer", name: "Organizer", detail: "Tag a shop", icon: "tag.fill", current: s.tagged, target: 1),
            Achievement(id: "planner", name: "Planner", detail: "Add a trip stop", icon: "map", current: s.tripStops, target: 1),
            Achievement(id: "explorer", name: "Explorer", detail: "Visit 25 shops", icon: "binoculars.fill", current: s.distinctVisited, target: 25)
        ]
    }

    func setDisplayName(_ name: String) {
        displayName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        persistProfile()
    }

    private func recordActivity(_ kind: ActivityKind, shop: Shop, detail: String?) {
        let item = ActivityItem(id: UUID().uuidString,
                                kind: kind,
                                shopID: shop.id,
                                shopName: shop.name,
                                detail: detail,
                                date: Date())
        activity.insert(item, at: 0)
        if activity.count > 100 {
            activity = Array(activity.prefix(100))
        }
        persistActivity()
    }

    // MARK: - Saved

    func isSaved(_ shop: Shop) -> Bool {
        savedShops.contains { $0.id == shop.id }
    }

    func toggleSaved(_ shop: Shop) {
        if let index = savedShops.firstIndex(where: { $0.id == shop.id }) {
            savedShops.remove(at: index)
            recordActivity(.unsaved, shop: shop, detail: nil)
        } else {
            savedShops.insert(shop, at: 0)
            recordActivity(.saved, shop: shop, detail: nil)
        }
        persistSavedShops()
        Haptics.tap()
    }

    // MARK: - Visits

    var checkedInShops: [Shop] {
        var seen = Set<String>()
        return visits.compactMap { visit in
            seen.insert(visit.shop.id).inserted ? visit.shop : nil
        }
    }

    func isCheckedIn(_ shop: Shop) -> Bool {
        visits.contains { $0.shop.id == shop.id }
    }

    func lastVisit(for shop: Shop) -> Visit? {
        visits.first { $0.shop.id == shop.id }
    }

    func visits(for shop: Shop) -> [Visit] {
        visits.filter { $0.shop.id == shop.id }
    }

    func checkIn(_ shop: Shop, note: String? = nil) {
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let visit = Visit(id: UUID().uuidString,
                          shop: shop,
                          date: Date(),
                          note: (trimmed?.isEmpty ?? true) ? nil : trimmed)
        visits.insert(visit, at: 0)
        persistVisits()
        recordActivity(.visited, shop: shop, detail: visit.note)
        Haptics.success()
    }

    func removeVisit(_ visit: Visit) {
        visits.removeAll { $0.id == visit.id }
        persistVisits()
    }

    func updateVisitNote(_ visit: Visit, note: String?) {
        guard let index = visits.firstIndex(where: { $0.id == visit.id }) else { return }
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        visits[index].note = (trimmed?.isEmpty ?? true) ? nil : trimmed
        persistVisits()
    }

    // MARK: - Notes

    func note(for shop: Shop) -> String {
        shopNotes[shop.id] ?? ""
    }

    func setNote(_ note: String, for shop: Shop) {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            shopNotes[shop.id] = nil
        } else {
            shopNotes[shop.id] = note
        }
        persistNotes()
    }

    // MARK: - Trip

    var tripShops: [Shop] {
        tripShopIDs.compactMap { id in
            tripShopCache.first { $0.id == id } ?? shop(withID: id)
        }
    }

    func isInTrip(_ shop: Shop) -> Bool {
        tripShopIDs.contains(shop.id)
    }

    private func cacheTripShop(_ shop: Shop) {
        guard !tripShopCache.contains(where: { $0.id == shop.id }) else { return }
        tripShopCache.append(shop)
    }

    func toggleTrip(_ shop: Shop) {
        if let index = tripShopIDs.firstIndex(of: shop.id) {
            tripShopIDs.remove(at: index)
            recordActivity(.trip, shop: shop, detail: "Removed from trip")
        } else {
            tripShopIDs.append(shop.id)
            cacheTripShop(shop)
            recordActivity(.trip, shop: shop, detail: "Added to trip")
        }
        persistTrip()
        persistTripCache()
        Haptics.tap()
    }

    /// Replaces the current trip with a generated route. Generated stops can
    /// come from MapKit results that are not in any of the live collections,
    /// so a snapshot is cached to keep the trip valid across launches.
    func applyGeneratedTrip(_ shops: [Shop], areaLabel: String) {
        for shop in shops {
            cacheTripShop(shop)
        }
        tripShopIDs = shops.map(\.id)
        tripShopCache = tripShopCache.filter { tripShopIDs.contains($0.id) }
        persistTrip()
        persistTripCache()

        let item = ActivityItem(
            id: UUID().uuidString,
            kind: .trip,
            shopID: shops.first?.id,
            shopName: shops.isEmpty ? "Generated trip" : "\(shops.count)-stop trip",
            detail: areaLabel,
            date: Date()
        )
        activity.insert(item, at: 0)
        if activity.count > 100 {
            activity = Array(activity.prefix(100))
        }
        persistActivity()
        Haptics.success()
    }

    func addSavedShopsToTrip() {
        guard !savedShops.isEmpty else { return }
        for shop in savedShops where !tripShopIDs.contains(shop.id) {
            tripShopIDs.append(shop.id)
            cacheTripShop(shop)
        }
        persistTrip()
        persistTripCache()
        Haptics.success()
    }

    func optimizeTripOrder() {
        let stops = tripShops
        guard stops.count > 1 else { return }

        let start = searchOrigin?.coordinate ?? stops[0].coordinate
        var remaining = stops
        var ordered: [Shop] = []
        var current = CLLocation(latitude: start.latitude, longitude: start.longitude)

        while !remaining.isEmpty {
            let nextIndex = remaining.indices.min { lhs, rhs in
                let left = CLLocation(latitude: remaining[lhs].latitude,
                                      longitude: remaining[lhs].longitude)
                let right = CLLocation(latitude: remaining[rhs].latitude,
                                       longitude: remaining[rhs].longitude)
                return left.distance(from: current) < right.distance(from: current)
            } ?? remaining.startIndex

            let next = remaining.remove(at: nextIndex)
            ordered.append(next)
            current = CLLocation(latitude: next.latitude, longitude: next.longitude)
        }

        tripShopIDs = ordered.map(\.id)
        persistTrip()
        Haptics.success()
    }

    func removeFromTrip(_ shop: Shop) {
        tripShopIDs.removeAll { $0 == shop.id }
        persistTrip()
    }

    func moveTrip(fromOffsets source: IndexSet, toOffset destination: Int) {
        let items = tripShopIDs
        let moving = source.map { items[$0] }
        var remaining = items.enumerated()
            .filter { !source.contains($0.offset) }
            .map { $0.element }
        let removedBefore = source.filter { $0 < destination }.count
        let insertion = max(0, min(remaining.count, destination - removedBefore))
        remaining.insert(contentsOf: moving, at: insertion)
        tripShopIDs = remaining
        persistTrip()
    }

    func clearTrip() {
        tripShopIDs = []
        persistTrip()
    }

    // MARK: - Backup

    func makeBackup() -> AppBackup {
        var backup = AppBackup()
        backup.savedShops = savedShops
        backup.visits = visits
        backup.customShops = customShops
        backup.taggedShops = taggedShops
        backup.shopTags = shopTags
        backup.shopNotes = shopNotes
        backup.tripShopIDs = tripShopIDs
        backup.tripShopCache = tripShopCache
        backup.searchRadiusKm = searchRadiusKm
        backup.filterMaxDistanceKm = filterMaxDistanceKm
        backup.filterRequirePhone = filterRequirePhone
        backup.filterRequireWebsite = filterRequireWebsite
        backup.filterOnlyCustom = filterOnlyCustom
        backup.filterOnlySaved = filterOnlySaved
        backup.filterOnlyVisited = filterOnlyVisited
        backup.filterOnlyTrip = filterOnlyTrip
        backup.filterOpenNow = filterOpenNow
        backup.sortOption = sortOption
        backup.filterMinRating = filterMinRating
        backup.filterPriceTier = filterPriceTier
        backup.filterAmenities = filterAmenities
        backup.selectedTagID = selectedTagID
        backup.recentSearches = recentSearches
        backup.shopRatings = shopRatings
        backup.shopAmenities = shopAmenities
        backup.shopPriceTiers = shopPriceTiers
        backup.activity = activity
        backup.displayName = displayName
        backup.searchCenterLatitude = searchCenter?.latitude
        backup.searchCenterLongitude = searchCenter?.longitude
        backup.searchCenterLabel = searchCenterLabel
        return backup
    }

    func exportBackupFileURL() -> URL? {
        do {
            let data = try JSONEncoder().encode(makeBackup())
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("Thrift-Backup.json")
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    func importBackup(from url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped { url.stopAccessingSecurityScopedResource() }
        }

        let data = try Data(contentsOf: url)
        let backup = try JSONDecoder().decode(AppBackup.self, from: data)

        savedShops = backup.savedShops
        visits = backup.visits
        customShops = backup.customShops
        taggedShops = backup.taggedShops
        shopTags = backup.shopTags
        shopNotes = backup.shopNotes
        tripShopIDs = backup.tripShopIDs
        tripShopCache = backup.tripShopCache
        searchRadiusKm = min(max(backup.searchRadiusKm, 1), 200)
        filterMaxDistanceKm = max(0, backup.filterMaxDistanceKm)
        filterRequirePhone = backup.filterRequirePhone
        filterRequireWebsite = backup.filterRequireWebsite
        filterOnlyCustom = backup.filterOnlyCustom
        filterOnlySaved = backup.filterOnlySaved
        filterOnlyVisited = backup.filterOnlyVisited
        filterOnlyTrip = backup.filterOnlyTrip
        filterOpenNow = backup.filterOpenNow
        sortOption = backup.sortOption
        filterMinRating = min(max(backup.filterMinRating, 0), 5)
        filterPriceTier = backup.filterPriceTier
        filterAmenities = backup.filterAmenities
        selectedTagID = backup.selectedTagID
        recentSearches = backup.recentSearches
        shopRatings = backup.shopRatings
        shopAmenities = backup.shopAmenities
        shopPriceTiers = backup.shopPriceTiers
        activity = backup.activity
        displayName = backup.displayName

        if let latitude = backup.searchCenterLatitude,
           let longitude = backup.searchCenterLongitude {
            searchCenter = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
            searchCenterLabel = backup.searchCenterLabel
        } else {
            searchCenter = nil
            searchCenterLabel = nil
        }

        searchCenterVersion += 1
        persistAll()
        searchNearby()
    }

    func resetAllData() {
        savedShops = []
        visits = []
        customShops = []
        taggedShops = []
        shopTags = [:]
        shopNotes = [:]
        tripShopIDs = []
        tripShopCache = []
        communityShops = []
        externalShops = []
        externalShopTags = [:]
        externalCacheKey = nil
        externalCacheDate = nil
        externalFetchInFlightKey = nil
        externalRequestToken = UUID()
        isLoadingExternal = false
        communityReportsByShop = [:]
        photosByShop = [:]
        photoFeed = []
        photoError = nil
        isLoadingPhotos = false
        photoLikeCounts = [:]
        likedPhotoIDs = []
        photoComments = [:]
        photoReports = []
        moderationPhotos = [:]
        isModerating = false
        boards = []
        boardPhotos = [:]
        pinterestConnected = false
        boardsError = nil
        editSuggestions = []
        editSuggestionError = nil
        issueReports = []
        issueReportsError = nil
        wishlist = []
        wishlistMatches = [:]
        shoppingList = []
        priceEntries = []
        listsError = nil
        isLoadingLists = false
        reportsLoadedIDs = []
        reportsFetchToken = UUID()
        pendingReportWorkItems.values.forEach { $0.cancel() }
        pendingReportWorkItems = [:]
        reportSyncError = nil
        issueReportError = nil
        isLoadingReports = false
        selectedTagID = nil
        searchText = ""
        shops = []
        hasSearched = false
        errorMessage = nil
        syncError = nil
        lastSyncedAt = nil
        isSyncing = false
        searchCenter = nil
        searchCenterLabel = nil
        searchCenterVersion += 1
        searchRadiusKm = 25
        filterMaxDistanceKm = 0
        filterRequirePhone = false
        filterRequireWebsite = false
        filterOnlyCustom = false
        filterOnlySaved = false
        filterOnlyVisited = false
        filterOnlyTrip = false
        filterOpenNow = false
        filterMinRating = 0
        filterPriceTier = nil
        filterAmenities = []
        sortOption = .distance
        recentSearches = []
        shopRatings = [:]
        shopAmenities = [:]
        shopPriceTiers = [:]
        activity = []
        displayName = ""

        allKeys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
        searchNearby()
    }

    private var allKeys: [String] {
        [
            savedKey, visitsKey, customKey, tagsKey, taggedKey,
            notesKey, tripKey, tripCacheKey, settingsKey, recentSearchesKey,
            ratingsKey, amenitiesKey, priceTiersKey, activityKey, profileKey
        ] + legacyKeys
    }

    // MARK: - Persistence

    private func loadPersistedState() {
        let decoder = JSONDecoder()

        if let data = UserDefaults.standard.data(forKey: savedKey),
           let stored = try? decoder.decode([Shop].self, from: data) {
            savedShops = stored
        }
        if let data = UserDefaults.standard.data(forKey: visitsKey),
           let stored = try? decoder.decode([Visit].self, from: data) {
            visits = stored
        }
        if let data = UserDefaults.standard.data(forKey: customKey),
           let stored = try? decoder.decode([Shop].self, from: data) {
            customShops = stored
        }
        if let data = UserDefaults.standard.data(forKey: tagsKey),
           let stored = try? decoder.decode([String: [String]].self, from: data) {
            shopTags = stored
        }
        if let data = UserDefaults.standard.data(forKey: taggedKey),
           let stored = try? decoder.decode([Shop].self, from: data) {
            taggedShops = stored
        }
        if let data = UserDefaults.standard.data(forKey: notesKey),
           let stored = try? decoder.decode([String: String].self, from: data) {
            shopNotes = stored
        }
        if let data = UserDefaults.standard.data(forKey: tripKey),
           let stored = try? decoder.decode([String].self, from: data) {
            tripShopIDs = stored
        }
        if let data = UserDefaults.standard.data(forKey: tripCacheKey),
           let stored = try? decoder.decode([Shop].self, from: data) {
            tripShopCache = stored
        }
        if let data = UserDefaults.standard.data(forKey: recentSearchesKey),
           let stored = try? decoder.decode([String].self, from: data) {
            recentSearches = stored
        }
        if let data = UserDefaults.standard.data(forKey: ratingsKey),
           let stored = try? decoder.decode([String: Int].self, from: data) {
            shopRatings = stored
        }
        if let data = UserDefaults.standard.data(forKey: amenitiesKey),
           let stored = try? decoder.decode([String: [String]].self, from: data) {
            shopAmenities = stored
        }
        if let data = UserDefaults.standard.data(forKey: priceTiersKey),
           let stored = try? decoder.decode([String: ShopPriceTier].self, from: data) {
            shopPriceTiers = stored
        }
        if let data = UserDefaults.standard.data(forKey: activityKey),
           let stored = try? decoder.decode([ActivityItem].self, from: data) {
            activity = stored
        }
        if let data = UserDefaults.standard.data(forKey: profileKey),
           let stored = try? decoder.decode(String.self, from: data) {
            displayName = stored
        }
        if let data = UserDefaults.standard.data(forKey: settingsKey),
           let stored = try? decoder.decode(StoredSettings.self, from: data) {
            searchRadiusKm = min(max(stored.searchRadiusKm, 1), 200)
            filterMaxDistanceKm = max(0, stored.filterMaxDistanceKm)
            filterRequirePhone = stored.filterRequirePhone
            filterRequireWebsite = stored.filterRequireWebsite
            filterOnlyCustom = stored.filterOnlyCustom
            filterOnlySaved = stored.filterOnlySaved
            filterOnlyVisited = stored.filterOnlyVisited
            filterOnlyTrip = stored.filterOnlyTrip
            filterOpenNow = stored.filterOpenNow ?? false
            sortOption = stored.sortOption
            filterMinRating = min(max(stored.filterMinRating ?? 0, 0), 5)
            filterPriceTier = stored.filterPriceTier
            filterAmenities = stored.filterAmenities ?? []
            selectedTagID = stored.selectedTagID
            if let latitude = stored.searchCenterLatitude,
               let longitude = stored.searchCenterLongitude {
                searchCenter = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
                searchCenterLabel = stored.searchCenterLabel
            }
        }

    }

    private func persistAll() {
        persistSavedShops()
        persistVisits()
        persistCustomShops()
        persistShopTags()
        persistTaggedShops()
        persistNotes()
        persistTrip()
        persistTripCache()
        persistRatings()
        persistAmenities()
        persistPriceTiers()
        persistActivity()
        persistProfile()
        persistSettings()
    }

    private func persistSavedShops() {
        guard let data = try? JSONEncoder().encode(savedShops) else { return }
        UserDefaults.standard.set(data, forKey: savedKey)
    }

    private func persistVisits() {
        guard let data = try? JSONEncoder().encode(visits) else { return }
        UserDefaults.standard.set(data, forKey: visitsKey)
    }

    private func persistCustomShops() {
        guard let data = try? JSONEncoder().encode(customShops) else { return }
        UserDefaults.standard.set(data, forKey: customKey)
    }

    private func persistShopTags() {
        guard let data = try? JSONEncoder().encode(shopTags) else { return }
        UserDefaults.standard.set(data, forKey: tagsKey)
    }

    private func persistTaggedShops() {
        guard let data = try? JSONEncoder().encode(taggedShops) else { return }
        UserDefaults.standard.set(data, forKey: taggedKey)
    }

    private func persistNotes() {
        guard let data = try? JSONEncoder().encode(shopNotes) else { return }
        UserDefaults.standard.set(data, forKey: notesKey)
    }

    private func persistTrip() {
        guard let data = try? JSONEncoder().encode(tripShopIDs) else { return }
        UserDefaults.standard.set(data, forKey: tripKey)
    }

    private func persistTripCache() {
        guard let data = try? JSONEncoder().encode(tripShopCache) else { return }
        UserDefaults.standard.set(data, forKey: tripCacheKey)
    }

    private func persistRecentSearches() {
        guard let data = try? JSONEncoder().encode(recentSearches) else { return }
        UserDefaults.standard.set(data, forKey: recentSearchesKey)
    }

    private func persistRatings() {
        guard let data = try? JSONEncoder().encode(shopRatings) else { return }
        UserDefaults.standard.set(data, forKey: ratingsKey)
    }

    private func persistAmenities() {
        guard let data = try? JSONEncoder().encode(shopAmenities) else { return }
        UserDefaults.standard.set(data, forKey: amenitiesKey)
    }

    private func persistPriceTiers() {
        guard let data = try? JSONEncoder().encode(shopPriceTiers) else { return }
        UserDefaults.standard.set(data, forKey: priceTiersKey)
    }

    private func persistActivity() {
        guard let data = try? JSONEncoder().encode(activity) else { return }
        UserDefaults.standard.set(data, forKey: activityKey)
    }

    private func persistProfile() {
        guard let data = try? JSONEncoder().encode(displayName) else { return }
        UserDefaults.standard.set(data, forKey: profileKey)
    }

    private func persistSettings() {
        var settings = StoredSettings()
        settings.searchRadiusKm = searchRadiusKm
        settings.filterMaxDistanceKm = filterMaxDistanceKm
        settings.filterRequirePhone = filterRequirePhone
        settings.filterRequireWebsite = filterRequireWebsite
        settings.filterOnlyCustom = filterOnlyCustom
        settings.filterOnlySaved = filterOnlySaved
        settings.filterOnlyVisited = filterOnlyVisited
        settings.filterOnlyTrip = filterOnlyTrip
        settings.filterOpenNow = filterOpenNow
        settings.sortOption = sortOption
        settings.filterMinRating = filterMinRating
        settings.filterPriceTier = filterPriceTier
        settings.filterAmenities = filterAmenities
        settings.selectedTagID = selectedTagID
        settings.searchCenterLatitude = searchCenter?.latitude
        settings.searchCenterLongitude = searchCenter?.longitude
        settings.searchCenterLabel = searchCenterLabel
        guard let data = try? JSONEncoder().encode(settings) else { return }
        UserDefaults.standard.set(data, forKey: settingsKey)
    }
}

extension ShopStore: CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationStatus = manager.authorizationStatus
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        default:
            break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        userLocation = location
        locationVersion += 1
        if searchCenter == nil {
            searchNearby()
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        if userLocation == nil && searchCenter == nil {
            errorMessage = error.localizedDescription
        }
    }
}
