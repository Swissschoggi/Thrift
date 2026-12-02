import Foundation
import CoreLocation

extension ShopStore {
    // MARK: - Trip

    var tripShops: [Shop] {
        tripShopIDs.compactMap { id in
            tripShopCache.first { $0.id == id } ?? shop(withID: id)
        }
    }

    func isInTrip(_ shop: Shop) -> Bool {
        tripShopIDs.contains(shop.id)
    }

    func cacheTripShop(_ shop: Shop) {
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
}
