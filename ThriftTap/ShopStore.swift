import Foundation
import CoreLocation
import MapKit
import Combine

final class ShopStore: NSObject, ObservableObject {
    @Published var searchText = ""
    @Published var selectedCategory: ShopCategory = .all

    @Published private(set) var shops: [Shop] = []
    @Published private(set) var savedShops: [Shop] = []
    @Published private(set) var checkedInShops: [Shop] = []
    @Published private(set) var customShops: [Shop] = []

    @Published private(set) var userLocation: CLLocation?
    @Published private(set) var locationVersion = 0
    @Published private(set) var authorizationStatus: CLAuthorizationStatus = .notDetermined
    @Published private(set) var isLoading = false
    @Published private(set) var hasSearched = false
    @Published private(set) var errorMessage: String?

    private let locationManager = CLLocationManager()
    private var cancellables = Set<AnyCancellable>()
    private var currentSearchID = UUID()
    private let searchRadius: CLLocationDistance = 24_000

    private let savedKey = "thrifttap.saved.shops.v2"
    private let checkinsKey = "thrifttap.checkins.shops.v2"
    private let customKey = "thrifttap.custom.shops.v1"

    private let distanceFormatter: MKDistanceFormatter = {
        let formatter = MKDistanceFormatter()
        formatter.unitStyle = .abbreviated
        return formatter
    }()

    override init() {
        super.init()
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

        $selectedCategory
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] _ in self?.searchNearby() }
            .store(in: &cancellables)
    }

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

    func searchNearby() {
        guard let location = userLocation else { return }

        let queries = resolvedQueries
        guard !queries.isEmpty else { return }

        let searchID = UUID()
        currentSearchID = searchID
        isLoading = true
        errorMessage = nil

        let region = MKCoordinateRegion(center: location.coordinate,
                                        latitudinalMeters: searchRadius * 2,
                                        longitudinalMeters: searchRadius * 2)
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
            let sorted = unique.sorted { $0.distance(from: location) < $1.distance(from: location) }
            self.shops = sorted

            if sorted.isEmpty {
                self.errorMessage = failures.isEmpty
                    ? "No thrift shops matched nearby."
                    : "Couldn't reach the maps service. Check your connection and try again."
            }
        }
    }

    var resolvedQueries: [String] {
        let text = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.count >= 2 ? [text] : selectedCategory.searchQueries
    }

    func distanceText(for shop: Shop) -> String {
        guard let location = userLocation else { return "" }
        return distanceFormatter.string(fromDistance: shop.distance(from: location))
    }

    var visibleShops: [Shop] {
        let text = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let matchingCustom = customShops.filter { shop in
            text.isEmpty
                || shop.name.localizedCaseInsensitiveContains(text)
                || shop.address.localizedCaseInsensitiveContains(text)
        }

        var seen = Set<String>()
        let merged = (matchingCustom + shops).filter { seen.insert($0.id).inserted }
        guard let location = userLocation else { return merged }
        return merged.sorted { $0.distance(from: location) < $1.distance(from: location) }
    }

    func shop(withID id: String) -> Shop? {
        if let shop = customShops.first(where: { $0.id == id }) { return shop }
        if let shop = shops.first(where: { $0.id == id }) { return shop }
        if let shop = savedShops.first(where: { $0.id == id }) { return shop }
        return checkedInShops.first(where: { $0.id == id })
    }

    func nearbyShop(near coordinate: CLLocationCoordinate2D,
                    excludingID: String? = nil,
                    radius: CLLocationDistance = 120) -> Shop? {
        let target = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        return (customShops + shops).first { shop in
            shop.id != excludingID
                && CLLocation(latitude: shop.latitude, longitude: shop.longitude)
                    .distance(from: target) <= radius
        }
    }

    func isCustomShop(_ shop: Shop) -> Bool {
        customShops.contains { $0.id == shop.id }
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
        return updated
    }

    func deleteCustomShop(_ shop: Shop) {
        customShops.removeAll { $0.id == shop.id }
        savedShops.removeAll { $0.id == shop.id }
        checkedInShops.removeAll { $0.id == shop.id }
        persistCustomShops()
        persistSavedShops()
        persistCheckedInShops()
    }

    private func replaceShopReferences(id: String, with shop: Shop) {
        if let index = savedShops.firstIndex(where: { $0.id == id }) {
            savedShops[index] = shop
            persistSavedShops()
        }
        if let index = checkedInShops.firstIndex(where: { $0.id == id }) {
            checkedInShops[index] = shop
            persistCheckedInShops()
        }
    }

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
    }

    func isCheckedIn(_ shop: Shop) -> Bool {
        checkedInShops.contains { $0.id == shop.id }
    }

    func checkIn(_ shop: Shop) {
        guard !isCheckedIn(shop) else { return }
        checkedInShops.insert(shop, at: 0)
        persistCheckedInShops()
    }

    func removeCheckIn(_ shop: Shop) {
        checkedInShops.removeAll { $0.id == shop.id }
        persistCheckedInShops()
    }

    private func loadPersistedState() {
        let decoder = JSONDecoder()
        if let data = UserDefaults.standard.data(forKey: savedKey),
           let stored = try? decoder.decode([Shop].self, from: data) {
            savedShops = stored
        }
        if let data = UserDefaults.standard.data(forKey: checkinsKey),
           let stored = try? decoder.decode([Shop].self, from: data) {
            checkedInShops = stored
        }
        if let data = UserDefaults.standard.data(forKey: customKey),
           let stored = try? decoder.decode([Shop].self, from: data) {
            customShops = stored
        }
    }

    private func persistSavedShops() {
        guard let data = try? JSONEncoder().encode(savedShops) else { return }
        UserDefaults.standard.set(data, forKey: savedKey)
    }

    private func persistCheckedInShops() {
        guard let data = try? JSONEncoder().encode(checkedInShops) else { return }
        UserDefaults.standard.set(data, forKey: checkinsKey)
    }

    private func persistCustomShops() {
        guard let data = try? JSONEncoder().encode(customShops) else { return }
        UserDefaults.standard.set(data, forKey: customKey)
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
        searchNearby()
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if userLocation == nil {
            errorMessage = error.localizedDescription
        }
    }
}
