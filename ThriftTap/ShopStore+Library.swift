import Foundation

extension ShopStore {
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

    var allKnownShops: [Shop] {
        var seen = Set<String>()
        return (customShops + communityShops + externalShops + shops + taggedShops + savedShops + visits.map(\.shop))
            .filter { seen.insert($0.id).inserted }
    }

    func effectiveTagIDs(forShopID id: String) -> Set<String> {
        Set(shopTags[id] ?? []).union(externalShopTags[id] ?? [])
    }

    func effectiveTagIDs(for shop: Shop) -> [String] {
        Array(effectiveTagIDs(forShopID: shop.id))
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
}
