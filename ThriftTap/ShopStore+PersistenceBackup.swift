import Foundation
import CoreLocation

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

extension ShopStore {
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
        photos.reset()
        boards = []
        boardPhotos = [:]
        pinterestConnected = false
        boardsError = nil
        editSuggestions = []
        editSuggestionError = nil
        issueReports = []
        issueReportsError = nil
        events = []
        eventsError = nil
        isLoadingEvents = false
        lastEventsSyncedAt = nil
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

    var allKeys: [String] {
        [
            savedKey, visitsKey, customKey, tagsKey, taggedKey,
            notesKey, tripKey, tripCacheKey, settingsKey, recentSearchesKey,
            ratingsKey, amenitiesKey, priceTiersKey, activityKey, profileKey,
            eventsKey
        ] + legacyKeys
    }

    // MARK: - Persistence

    func loadPersistedState() {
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
        if let data = UserDefaults.standard.data(forKey: eventsKey),
           let stored = try? decoder.decode([ShopEvent].self, from: data) {
            events = stored.filter { !$0.hasEnded }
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

    func persistAll() {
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
        persistEvents()
    }

    func persistSavedShops() {
        guard let data = try? JSONEncoder().encode(savedShops) else { return }
        UserDefaults.standard.set(data, forKey: savedKey)
    }

    func persistVisits() {
        guard let data = try? JSONEncoder().encode(visits) else { return }
        UserDefaults.standard.set(data, forKey: visitsKey)
    }

    func persistCustomShops() {
        guard let data = try? JSONEncoder().encode(customShops) else { return }
        UserDefaults.standard.set(data, forKey: customKey)
    }

    func persistShopTags() {
        guard let data = try? JSONEncoder().encode(shopTags) else { return }
        UserDefaults.standard.set(data, forKey: tagsKey)
    }

    func persistTaggedShops() {
        guard let data = try? JSONEncoder().encode(taggedShops) else { return }
        UserDefaults.standard.set(data, forKey: taggedKey)
    }

    func persistNotes() {
        guard let data = try? JSONEncoder().encode(shopNotes) else { return }
        UserDefaults.standard.set(data, forKey: notesKey)
    }

    func persistTrip() {
        guard let data = try? JSONEncoder().encode(tripShopIDs) else { return }
        UserDefaults.standard.set(data, forKey: tripKey)
    }

    func persistTripCache() {
        guard let data = try? JSONEncoder().encode(tripShopCache) else { return }
        UserDefaults.standard.set(data, forKey: tripCacheKey)
    }

    func persistRecentSearches() {
        guard let data = try? JSONEncoder().encode(recentSearches) else { return }
        UserDefaults.standard.set(data, forKey: recentSearchesKey)
    }

    func persistRatings() {
        guard let data = try? JSONEncoder().encode(shopRatings) else { return }
        UserDefaults.standard.set(data, forKey: ratingsKey)
    }

    func persistAmenities() {
        guard let data = try? JSONEncoder().encode(shopAmenities) else { return }
        UserDefaults.standard.set(data, forKey: amenitiesKey)
    }

    func persistPriceTiers() {
        guard let data = try? JSONEncoder().encode(shopPriceTiers) else { return }
        UserDefaults.standard.set(data, forKey: priceTiersKey)
    }

    func persistActivity() {
        guard let data = try? JSONEncoder().encode(activity) else { return }
        UserDefaults.standard.set(data, forKey: activityKey)
    }

    func persistProfile() {
        guard let data = try? JSONEncoder().encode(displayName) else { return }
        UserDefaults.standard.set(data, forKey: profileKey)
    }

    func persistEvents() {
        guard let data = try? JSONEncoder().encode(events) else { return }
        UserDefaults.standard.set(data, forKey: eventsKey)
    }

    func persistSettings() {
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
