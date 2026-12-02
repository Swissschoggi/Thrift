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
    @Published internal(set) var tripShopIDs: [String] = []
    @Published internal(set) var tripShopCache: [Shop] = []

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

    @Published internal(set) var photosByShop: [String: [ShopPhoto]] = [:]
    @Published internal(set) var photoFeed: [ShopPhoto] = []
    @Published internal(set) var isLoadingPhotos = false
    @Published internal(set) var photoError: String?

    @Published internal(set) var photoLikeCounts: [String: Int] = [:]
    @Published internal(set) var likedPhotoIDs: Set<String> = []
    @Published internal(set) var photoComments: [String: [ShopPhotoComment]] = [:]
    @Published internal(set) var isLoadingComments = false
    @Published internal(set) var photoReports: [PhotoReport] = []
    @Published internal(set) var moderationPhotos: [String: ShopPhoto] = [:]
    @Published internal(set) var isModerating = false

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

    @Published internal(set) var userLocation: CLLocation?
    @Published internal(set) var locationVersion = 0
    @Published internal(set) var authorizationStatus: CLAuthorizationStatus = .notDetermined
    @Published internal(set) var searchCenter: CLLocationCoordinate2D?
    @Published internal(set) var searchCenterLabel: String?
    @Published internal(set) var searchCenterVersion = 0

    @Published internal(set) var isLoading = false
    @Published internal(set) var hasSearched = false
    @Published internal(set) var errorMessage: String?

    let locationManager = CLLocationManager()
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
