import Foundation
import CoreLocation

extension ShopStore {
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

    func publishCustomShop(_ shop: Shop) {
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

    func replaceShopReferences(id: String, with shop: Shop) {
        if let index = shops.firstIndex(where: { $0.id == id }) {
            shops[index] = shop
        }
        if let index = externalShops.firstIndex(where: { $0.id == id }) {
            externalShops[index] = shop
        }
        if let index = communityShops.firstIndex(where: { $0.id == id }) {
            communityShops[index] = shop
        }
        if let index = customShops.firstIndex(where: { $0.id == id }) {
            customShops[index] = shop
            persistCustomShops()
        }
        if let index = tripShopCache.firstIndex(where: { $0.id == id }) {
            tripShopCache[index] = shop
            persistTripCache()
        }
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
}
