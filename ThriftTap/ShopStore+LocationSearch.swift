import Foundation
import CoreLocation
import MapKit

private final class ShopSearchCollector: @unchecked Sendable {
    let lock = NSLock()
    var items: [Shop] = []
    var errors: [any Error] = []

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

extension ShopStore {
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

    var externalCacheKey: String?
    var externalCacheDate: Date?
    var externalFetchInFlightKey: String?
    var externalRequestToken = UUID()

    func fetchExternalShops(around coordinate: CLLocationCoordinate2D,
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
}
