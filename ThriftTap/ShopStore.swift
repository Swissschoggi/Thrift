import Foundation
import CoreLocation
import MapKit
import Combine

private struct StoredSettings: Codable {
    var searchRadiusKm = 25
    var filterMaxDistanceKm = 0
    var filterRequirePhone = false
    var filterRequireWebsite = false
    var filterOnlyCustom = false
    var filterOnlySaved = false
    var filterOnlyVisited = false
    var filterOnlyTrip = false
    var sortOption: ShopSort = .distance
    var searchCenterLatitude: Double?
    var searchCenterLongitude: Double?
    var searchCenterLabel: String?
}

final class ShopStore: NSObject, ObservableObject, @unchecked Sendable {
    @Published var searchText = ""
    @Published var selectedTagID: String?

    @Published private(set) var shops: [Shop] = []

    @Published private(set) var savedShops: [Shop] = []
    @Published private(set) var visits: [Visit] = []
    @Published private(set) var customShops: [Shop] = []
    @Published private(set) var taggedShops: [Shop] = []
    @Published private(set) var customCategories: [ShopTag] = []
    @Published private(set) var shopTags: [String: [String]] = [:]
    @Published private(set) var shopNotes: [String: String] = [:]
    @Published private(set) var tripShopIDs: [String] = []

    @Published private(set) var communityShops: [Shop] = []
    @Published private(set) var isSyncing = false
    @Published private(set) var syncError: String?
    @Published private(set) var lastSyncedAt: Date?

    @Published private(set) var filterMaxDistanceKm = 0
    @Published private(set) var filterRequirePhone = false
    @Published private(set) var filterRequireWebsite = false
    @Published private(set) var filterOnlyCustom = false
    @Published private(set) var filterOnlySaved = false
    @Published private(set) var filterOnlyVisited = false
    @Published private(set) var filterOnlyTrip = false
    @Published private(set) var sortOption: ShopSort = .distance
    @Published private(set) var searchRadiusKm = 25
    @Published private(set) var recentSearches: [String] = []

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

    private let savedKey = "thrifttap.v4.saved"
    private let visitsKey = "thrifttap.v4.visits"
    private let customKey = "thrifttap.v4.customShops"
    private let categoriesKey = "thrifttap.v4.categories"
    private let tagsKey = "thrifttap.v4.shopTags"
    private let taggedKey = "thrifttap.v4.taggedShops"
    private let notesKey = "thrifttap.v4.shopNotes"
    private let tripKey = "thrifttap.v4.trip"
    private let settingsKey = "thrifttap.v4.settings"
    private let recentSearchesKey = "thrifttap.v4.recentSearches"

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
        "thrifttap.v3.checkins"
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
            hasSearched = false
            errorMessage = nil
            isLoading = false
            return
        }

        let searchID = UUID()
        currentSearchID = searchID
        isLoading = true
        errorMessage = nil

        let region = MKCoordinateRegion(center: origin.coordinate,
                                        latitudinalMeters: searchRadiusMeters * 2,
                                        longitudinalMeters: searchRadiusMeters * 2)
        let group = DispatchGroup()
        let lock = NSLock()
        var collected: [Shop] = []
        var failures: [Error] = []

        for query in queries {
            group.enter()
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = query
            request.region = region
            request.resultTypes = .pointOfInterest
            let search = MKLocalSearch(request: request)
            search.start { response, error in
                defer { group.leave() }
                lock.lock()
                defer { lock.unlock() }
                if let error {
                    failures.append(error)
                    return
                }
                guard let items = response?.mapItems else { return }
                collected.append(contentsOf: items.compactMap(Shop.init(mapItem:)))
            }
        }

        group.notify(queue: .main) { [weak self] in
            guard let self, self.currentSearchID == searchID else { return }
            self.isLoading = false
            self.hasSearched = true

            var seen = Set<String>()
            let unique = collected.filter { seen.insert($0.id).inserted }
            self.shops = unique.sorted { $0.distance(from: origin) < $1.distance(from: origin) }

            if unique.isEmpty {
                self.errorMessage = failures.isEmpty
                    ? "No thrift shops matched nearby."
                    : "Couldn't reach the maps service. Check your connection and try again."
            }
        }
    }

    var resolvedQueries: [String] {
        let text = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.count >= 1 ? [text] : []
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
                      sort: ShopSort) {
        filterMaxDistanceKm = max(0, maxDistanceKm)
        filterRequirePhone = requirePhone
        filterRequireWebsite = requireWebsite
        filterOnlyCustom = onlyCustom
        filterOnlySaved = onlySaved
        filterOnlyVisited = onlyVisited
        filterOnlyTrip = onlyTrip
        sortOption = sort
        persistSettings()
    }

    func resetFilters() {
        applyFilters(maxDistanceKm: 0,
                     requirePhone: false,
                     requireWebsite: false,
                     onlyCustom: false,
                     onlySaved: false,
                     onlyVisited: false,
                     onlyTrip: false,
                     sort: .distance)
    }

    // MARK: - Visible results

    var visibleShops: [Shop] {
        let text = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let matchingCustom = customShops.filter { shop in
            text.isEmpty
                || shop.name.localizedCaseInsensitiveContains(text)
                || shop.address.localizedCaseInsensitiveContains(text)
        }

        let pool = selectedTagID == nil
            ? matchingCustom + communityShops + shops
            : matchingCustom + communityShops + shops + taggedShops

        var seen = Set<String>()
        var merged = pool.filter { seen.insert($0.id).inserted }

        if let selectedTagID,
           customCategories.contains(where: { $0.id == selectedTagID }) {
            merged = merged.filter { (shopTags[$0.id] ?? []).contains(selectedTagID) }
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
        if let shop = shops.first(where: { $0.id == id }) { return shop }
        if let shop = taggedShops.first(where: { $0.id == id }) { return shop }
        if let shop = savedShops.first(where: { $0.id == id }) { return shop }
        return visits.first(where: { $0.shop.id == id })?.shop
    }

    func nearbyShop(near coordinate: CLLocationCoordinate2D,
                    excludingID: String? = nil,
                    radius: CLLocationDistance = 120) -> Shop? {
        let target = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        let candidates = customShops + communityShops + shops + taggedShops + savedShops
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

    func syncCommunity() {
        guard SupabaseService.shared.isConfigured else { return }
        guard !isSyncing else { return }

        isSyncing = true
        syncError = nil

        Task { [weak self] in
            do {
                async let remoteCategories = SupabaseService.shared.fetchCategories()
                async let remoteShops = SupabaseService.shared.fetchShops()
                let (categories, shops) = try await (remoteCategories, remoteShops)

                await MainActor.run {
                    guard let self else { return }
                    self.applyCommunity(categories: categories, shops: shops)
                    self.isSyncing = false
                    self.lastSyncedAt = Date()
                }
            } catch {
                await MainActor.run {
                    guard let self else { return }
                    self.isSyncing = false
                    self.syncError = error.localizedDescription
                }
            }
        }
    }

    private func applyCommunity(categories: [RemoteCategory], shops: [RemoteShop]) {
        communityShops = shops.map { Shop(remote: $0) }

        var changed = false
        for remote in categories {
            let exists = customCategories.contains {
                $0.id == remote.id || $0.name.caseInsensitiveCompare(remote.name) == .orderedSame
            }
            if !exists {
                customCategories.append(ShopTag(id: remote.id, name: remote.name))
                changed = true
            }
        }
        if changed {
            persistCategories()
        }
    }

    private func pushShopToCommunity(_ shop: Shop) {
        guard SupabaseService.shared.isConfigured else { return }
        Task {
            try? await SupabaseService.shared.upsertShop(shop)
        }
    }

    private func pushCategoryToCommunity(_ category: ShopTag) {
        guard SupabaseService.shared.isConfigured else { return }
        Task {
            try? await SupabaseService.shared.createCategory(category)
        }
    }

    @discardableResult
    func addCustomShop(name: String,
                       address: String,
                       coordinate: CLLocationCoordinate2D,
                       phoneNumber: String?,
                       websiteURLString: String?) -> Shop {
        let shop = Shop(
            id: Shop.makeID(name: name, coordinate: coordinate),
            name: name,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            address: address,
            phoneNumber: phoneNumber,
            websiteURLString: websiteURLString
        )
        customShops.removeAll { $0.id == shop.id }
        customShops.insert(shop, at: 0)
        persistCustomShops()
        pushShopToCommunity(shop)
        Haptics.success()
        return shop
    }

    @discardableResult
    func updateCustomShop(_ original: Shop,
                          name: String,
                          address: String,
                          coordinate: CLLocationCoordinate2D,
                          phoneNumber: String?,
                          websiteURLString: String?) -> Shop {
        let updated = Shop(
            id: original.id,
            name: name,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            address: address,
            phoneNumber: phoneNumber,
            websiteURLString: websiteURLString
        )
        if let index = customShops.firstIndex(where: { $0.id == original.id }) {
            customShops[index] = updated
        } else {
            customShops.insert(updated, at: 0)
        }
        replaceShopReferences(id: original.id, with: updated)
        persistCustomShops()
        pushShopToCommunity(updated)
        Haptics.success()
        return updated
    }

    func deleteCustomShop(_ shop: Shop) {
        customShops.removeAll { $0.id == shop.id }
        savedShops.removeAll { $0.id == shop.id }
        taggedShops.removeAll { $0.id == shop.id }
        visits.removeAll { $0.shop.id == shop.id }
        tripShopIDs.removeAll { $0 == shop.id }
        shopTags[shop.id] = nil
        shopNotes[shop.id] = nil
        persistCustomShops()
        persistSavedShops()
        persistTaggedShops()
        persistVisits()
        persistTrip()
        persistShopTags()
        persistNotes()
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

    // MARK: - Categories

    @discardableResult
    func addCategory(named name: String) -> ShopTag? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let existing = customCategories.first(where: {
            $0.name.caseInsensitiveCompare(trimmed) == .orderedSame
        }) {
            return existing
        }

        let category = ShopTag(id: UUID().uuidString, name: trimmed)
        customCategories.append(category)
        persistCategories()
        pushCategoryToCommunity(category)
        return category
    }

    func deleteCategory(_ category: ShopTag) {
        customCategories.removeAll { $0.id == category.id }

        for key in Array(shopTags.keys) {
            shopTags[key]?.removeAll { $0 == category.id }
            if shopTags[key]?.isEmpty == true {
                shopTags[key] = nil
            }
        }

        if selectedTagID == category.id {
            selectedTagID = nil
        }

        taggedShops.removeAll { (shopTags[$0.id] ?? []).isEmpty }

        persistCategories()
        persistShopTags()
        persistTaggedShops()
    }

    func categories(for shop: Shop) -> [ShopTag] {
        let ids = Set(shopTags[shop.id] ?? [])
        return customCategories.filter { ids.contains($0.id) }
    }

    func isTagged(_ shop: Shop, with category: ShopTag) -> Bool {
        shopTags[shop.id]?.contains(category.id) ?? false
    }

    func toggleTag(_ category: ShopTag, for shop: Shop) {
        var ids = shopTags[shop.id] ?? []
        if let index = ids.firstIndex(of: category.id) {
            ids.remove(at: index)
        } else {
            ids.append(category.id)
        }

        if ids.isEmpty {
            shopTags[shop.id] = nil
            taggedShops.removeAll { $0.id == shop.id }
        } else {
            shopTags[shop.id] = ids
            taggedShops.removeAll { $0.id == shop.id }
            taggedShops.insert(shop, at: 0)
        }

        persistShopTags()
        persistTaggedShops()
        Haptics.tap()
    }

    func shopCount(for category: ShopTag) -> Int {
        shopTags.values.filter { $0.contains(category.id) }.count
    }

    // MARK: - Saved

    func isSaved(_ shop: Shop) -> Bool {
        savedShops.contains { $0.id == shop.id }
    }

    func toggleSaved(_ shop: Shop) {
        if let index = savedShops.firstIndex(where: { $0.id == shop.id }) {
            savedShops.remove(at: index)
        } else {
            savedShops.insert(shop, at: 0)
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
        tripShopIDs.compactMap { shop(withID: $0) }
    }

    func isInTrip(_ shop: Shop) -> Bool {
        tripShopIDs.contains(shop.id)
    }

    func toggleTrip(_ shop: Shop) {
        if let index = tripShopIDs.firstIndex(of: shop.id) {
            tripShopIDs.remove(at: index)
        } else {
            tripShopIDs.append(shop.id)
        }
        persistTrip()
        Haptics.tap()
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
        backup.customCategories = customCategories
        backup.shopTags = shopTags
        backup.shopNotes = shopNotes
        backup.tripShopIDs = tripShopIDs
        backup.searchRadiusKm = searchRadiusKm
        backup.filterMaxDistanceKm = filterMaxDistanceKm
        backup.filterRequirePhone = filterRequirePhone
        backup.filterRequireWebsite = filterRequireWebsite
        backup.filterOnlyCustom = filterOnlyCustom
        backup.filterOnlySaved = filterOnlySaved
        backup.filterOnlyVisited = filterOnlyVisited
        backup.filterOnlyTrip = filterOnlyTrip
        backup.sortOption = sortOption
        backup.recentSearches = recentSearches
        backup.searchCenterLatitude = searchCenter?.latitude
        backup.searchCenterLongitude = searchCenter?.longitude
        backup.searchCenterLabel = searchCenterLabel
        return backup
    }

    func exportBackupFileURL() -> URL? {
        do {
            let data = try JSONEncoder().encode(makeBackup())
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("ThriftTap-Backup.json")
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
        customCategories = backup.customCategories
        shopTags = backup.shopTags
        shopNotes = backup.shopNotes
        tripShopIDs = backup.tripShopIDs
        searchRadiusKm = min(max(backup.searchRadiusKm, 1), 200)
        filterMaxDistanceKm = max(0, backup.filterMaxDistanceKm)
        filterRequirePhone = backup.filterRequirePhone
        filterRequireWebsite = backup.filterRequireWebsite
        filterOnlyCustom = backup.filterOnlyCustom
        filterOnlySaved = backup.filterOnlySaved
        filterOnlyVisited = backup.filterOnlyVisited
        filterOnlyTrip = backup.filterOnlyTrip
        sortOption = backup.sortOption
        recentSearches = backup.recentSearches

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
        customCategories = []
        shopTags = [:]
        shopNotes = [:]
        tripShopIDs = []
        communityShops = []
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
        sortOption = .distance
        recentSearches = []

        allKeys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
        searchNearby()
    }

    private var allKeys: [String] {
        [
            savedKey, visitsKey, customKey, categoriesKey, tagsKey, taggedKey,
            notesKey, tripKey, settingsKey, recentSearchesKey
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
        if let data = UserDefaults.standard.data(forKey: categoriesKey),
           let stored = try? decoder.decode([ShopTag].self, from: data) {
            customCategories = stored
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
        if let data = UserDefaults.standard.data(forKey: recentSearchesKey),
           let stored = try? decoder.decode([String].self, from: data) {
            recentSearches = stored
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
            sortOption = stored.sortOption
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
        persistCategories()
        persistShopTags()
        persistTaggedShops()
        persistNotes()
        persistTrip()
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

    private func persistCategories() {
        guard let data = try? JSONEncoder().encode(customCategories) else { return }
        UserDefaults.standard.set(data, forKey: categoriesKey)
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

    private func persistRecentSearches() {
        guard let data = try? JSONEncoder().encode(recentSearches) else { return }
        UserDefaults.standard.set(data, forKey: recentSearchesKey)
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
        settings.sortOption = sortOption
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

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if userLocation == nil && searchCenter == nil {
            errorMessage = error.localizedDescription
        }
    }
}
