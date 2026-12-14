import Foundation
import CoreLocation

extension ShopStore {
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
        let candidates = allKnownShops + tripShopCache
        return candidates.first { shop in
            shop.id != excludingID
                && CLLocation(latitude: shop.latitude, longitude: shop.longitude)
                    .distance(from: target) <= radius
        }
    }

    func matchExistingShop(name: String,
                           address: String? = nil,
                           near coordinate: CLLocationCoordinate2D) -> Shop? {
        if let nearby = nearbyShop(near: coordinate, radius: 200) {
            return nearby
        }

        let targetName = normalizedMatchText(name)
        guard targetName.count >= 4 else { return nil }

        return allKnownShops.first { shop in
            let candidate = normalizedMatchText(shop.name)
            guard candidate.count >= 4 else { return false }
            if candidate == targetName { return true }
            guard min(candidate.count, targetName.count) >= 6 else { return false }
            return candidate.contains(targetName) || targetName.contains(candidate)
        }
    }

    private func normalizedMatchText(_ text: String) -> String {
        text
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
