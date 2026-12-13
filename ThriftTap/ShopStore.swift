import Foundation
import CoreLocation
import MapKit
import Combine
import UIKit

final class ShopStore: NSObject, ObservableObject, @unchecked Sendable {
    @Published var searchText = ""
    @Published var selectedTagID: String?

    @Published internal(set) var shops: [Shop] = []

    @Published internal(set) var savedShops: [Shop] = []
    @Published internal(set) var visits: [Visit] = []
    @Published internal(set) var customShops: [Shop] = []
    @Published internal(set) var taggedShops: [Shop] = []
    @Published internal(set) var shopTags: [String: [String]] = [:]
    @Published internal(set) var shopNotes: [String: String] = [:]

    @Published internal(set) var communityShops: [Shop] = []
    @Published internal(set) var externalShops: [Shop] = []
    @Published internal(set) var externalShopTags: [String: [String]] = [:]
    @Published internal(set) var isLoadingExternal = false
    @Published internal(set) var isSyncing = false
    @Published internal(set) var syncError: String?
    @Published internal(set) var lastSyncedAt: Date?

    @Published internal(set) var communityReportsByShop: [String: [ShopReport]] = [:]
    @Published internal(set) var isLoadingReports = false
    @Published internal(set) var reportSyncError: String?
    @Published internal(set) var issueReportError: String?

    @Published internal(set) var boards: [Board] = []
    @Published internal(set) var boardPhotos: [String: [ShopPhoto]] = [:]
    @Published internal(set) var pinterestConnected = false
    @Published internal(set) var boardsError: String?
    @Published internal(set) var isWorkingOnBoard = false

    @Published internal(set) var editSuggestions: [ShopEditSuggestion] = []
    @Published internal(set) var isLoadingEditSuggestions = false
    @Published internal(set) var editSuggestionError: String?

    @Published internal(set) var issueReports: [ShopIssueReport] = []
    @Published internal(set) var isLoadingIssueReports = false
    @Published internal(set) var issueReportsError: String?

    @Published internal(set) var events: [ShopEvent] = []
    @Published internal(set) var isLoadingEvents = false
    @Published internal(set) var eventsError: String?
    @Published internal(set) var lastEventsSyncedAt: Date?

    @Published internal(set) var wishlist: [WishlistItem] = []
    @Published internal(set) var wishlistMatches: [String: [WishlistItem]] = [:]
    @Published internal(set) var shoppingList: [ShoppingListItem] = []
    @Published internal(set) var priceEntries: [PriceEntry] = []
    @Published internal(set) var listsError: String?
    @Published internal(set) var isLoadingLists = false

    @Published internal(set) var filterMaxDistanceKm = 0
    @Published internal(set) var filterRequirePhone = false
    @Published internal(set) var filterRequireWebsite = false
    @Published internal(set) var filterOnlyCustom = false
    @Published internal(set) var filterOnlySaved = false
    @Published internal(set) var filterOnlyVisited = false
    @Published internal(set) var filterOnlyTrip = false
    @Published internal(set) var filterOpenNow = false
    @Published internal(set) var filterMinRating = 0
    @Published internal(set) var filterPriceTier: ShopPriceTier?
    @Published internal(set) var filterAmenities: [String] = []
    @Published internal(set) var sortOption: ShopSort = .distance
    @Published internal(set) var searchRadiusKm = 25
    @Published internal(set) var recentSearches: [String] = []
    @Published internal(set) var shopRatings: [String: Int] = [:]
    @Published internal(set) var shopAmenities: [String: [String]] = [:]
    @Published internal(set) var shopPriceTiers: [String: ShopPriceTier] = [:]
    @Published internal(set) var activity: [ActivityItem] = []
    @Published internal(set) var displayName: String = ""

    @Published internal(set) var isLoading = false
    @Published internal(set) var hasSearched = false
    @Published internal(set) var errorMessage: String?

    let location = LocationStore()
    let trips = TripStore()
    let photos = PhotosStore()
    var cancellables = Set<AnyCancellable>()
    var currentSearchID = UUID()

    var externalCacheKey: String?
    var externalCacheDate: Date?
    var externalFetchInFlightKey: String?
    var externalRequestToken = UUID()

    var reportsLoadedIDs: Set<String> = []
    var reportsFetchToken = UUID()
    var pendingReportWorkItems: [String: DispatchWorkItem] = [:]
    let deviceIDKey = "thrifttap.v5.deviceID"

    lazy var deviceID: String = {
        if let existing = UserDefaults.standard.string(forKey: deviceIDKey), !existing.isEmpty {
            return existing
        }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: deviceIDKey)
        return id
    }()

    let savedKey = "thrifttap.v4.saved"
    let visitsKey = "thrifttap.v4.visits"
    let customKey = "thrifttap.v4.customShops"
    let tagsKey = "thrifttap.v4.shopTags"
    let taggedKey = "thrifttap.v4.taggedShops"
    let notesKey = "thrifttap.v4.shopNotes"
    let tripKey = "thrifttap.v4.trip"
    let tripCacheKey = "thrifttap.v4.tripCache"
    let settingsKey = "thrifttap.v4.settings"
    let recentSearchesKey = "thrifttap.v4.recentSearches"
    let ratingsKey = "thrifttap.v4.ratings"
    let amenitiesKey = "thrifttap.v4.amenities"
    let priceTiersKey = "thrifttap.v4.priceTiers"
    let activityKey = "thrifttap.v4.activity"
    let profileKey = "thrifttap.v4.profile"
    let eventsKey = "thrifttap.v5.events"

    let legacyKeys = [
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

    let distanceFormatter: MKDistanceFormatter = {
        let formatter = MKDistanceFormatter()
        formatter.unitStyle = .abbreviated
        return formatter
    }()

    override init() {
        super.init()
        legacyKeys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
        loadPersistedState()

        location.onFirstLocation = { [weak self] _ in
            self?.searchNearby()
        }
        location.onLocationError = { [weak self] error in
            guard let self,
                  self.userLocation == nil,
                  self.searchCenter == nil else { return }
            self.errorMessage = error.localizedDescription
        }

        photos.displayNameProvider = { [weak self] in self?.displayName ?? "" }

        // Temporary bridge: keep ShopStore observers correct while views
        // migrate to observing the extracted stores directly. ShopStore's
        // computed properties (searchOrigin, visibleShops, tripShops) depend
        // on these stores, so they still need to trigger updates here.
        location.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        trips.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        photos.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        $searchText
            .dropFirst()
            .debounce(for: .milliseconds(400), scheduler: RunLoop.main)
            .removeDuplicates()
            .sink { [weak self] _ in self?.searchNearby() }
            .store(in: &cancellables)
    }
}

extension ShopStore {
    // Compatibility accessors while views migrate to observing LocationStore.
    // Change notifications are forwarded through the objectWillChange bridge
    // installed in init, so observers of ShopStore stay up to date too.
    var userLocation: CLLocation? { location.userLocation }
    var locationVersion: Int {
        get { location.locationVersion }
        set { location.locationVersion = newValue }
    }
    var authorizationStatus: CLAuthorizationStatus { location.authorizationStatus }
    var searchCenter: CLLocationCoordinate2D? {
        get { location.searchCenter }
        set { location.searchCenter = newValue }
    }
    var searchCenterLabel: String? {
        get { location.searchCenterLabel }
        set { location.searchCenterLabel = newValue }
    }
    var searchCenterVersion: Int {
        get { location.searchCenterVersion }
        set { location.searchCenterVersion = newValue }
    }
    var locationManager: CLLocationManager { location.manager }

    var tripShopIDs: [String] {
        get { trips.tripShopIDs }
        set { trips.tripShopIDs = newValue }
    }
    var tripShopCache: [Shop] {
        get { trips.tripShopCache }
        set { trips.tripShopCache = newValue }
    }
}
