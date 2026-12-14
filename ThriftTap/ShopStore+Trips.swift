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

    /// Reorders the current trip with nearest-neighbour construction followed
    /// by 2-opt refinement. Returns true when the stop order changed.
    @discardableResult
    func optimizeTripOrder() -> Bool {
        let stops = tripShops
        guard stops.count > 1 else { return false }

        let origin = searchOrigin?.coordinate
        let ordered = TripRouteOptimizer.optimize(stops, startingAt: origin)
        guard ordered.map(\.id) != stops.map(\.id) else { return false }

        tripShopIDs = ordered.map(\.id)
        persistTrip()
        Haptics.success()
        return true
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


enum TripRouteOptimizer {
    static func optimize(_ shops: [Shop], startingAt origin: CLLocationCoordinate2D? = nil) -> [Shop] {
        guard shops.count > 1 else { return shops }

        let originLocation = origin.map { location(latitude: $0.latitude, longitude: $0.longitude) }
        var ordered: [Shop] = []
        var remaining = shops

        if originLocation == nil {
            ordered.append(shops[0])
            remaining = Array(shops.dropFirst())
        }

        var current = originLocation ?? location(for: shops[0])
        while !remaining.isEmpty {
            let nextIndex = remaining.indices.min { lhs, rhs in
                distance(location(for: remaining[lhs]), current)
                    < distance(location(for: remaining[rhs]), current)
            } ?? remaining.startIndex
            let next = remaining.remove(at: nextIndex)
            ordered.append(next)
            current = location(for: next)
        }

        return twoOpt(ordered,
                      origin: originLocation,
                      lockedPrefix: originLocation == nil ? 1 : 0)
    }

    static func distance(_ shops: [Shop], startingAt origin: CLLocationCoordinate2D? = nil) -> CLLocationDistance {
        guard !shops.isEmpty else { return 0 }

        let originLocation = origin.map { location(latitude: $0.latitude, longitude: $0.longitude) }
        var total: CLLocationDistance = 0
        var previous = originLocation ?? location(for: shops[0])
        let startIndex = originLocation == nil ? 1 : 0

        for shop in shops[startIndex...] {
            let next = location(for: shop)
            total += distance(previous, next)
            previous = next
        }
        return total
    }

    private static func twoOpt(_ initial: [Shop],
                               origin: CLLocation?,
                               lockedPrefix: Int) -> [Shop] {
        guard initial.count > 2 else { return initial }
        var best = initial
        var bestDistance = distance(best, startingAt: origin?.coordinate)
        var improved = true

        while improved {
            improved = false
            let firstMovableIndex = min(max(lockedPrefix, 0), best.count - 2)
            for i in firstMovableIndex..<(best.count - 1) {
                for j in (i + 1)..<best.count {
                    var candidate = best
                    let reversed = Array(candidate[i...j].reversed())
                    candidate.replaceSubrange(i...j, with: reversed)
                    let candidateDistance = distance(candidate, startingAt: origin?.coordinate)
                    if candidateDistance + 0.5 < bestDistance {
                        best = candidate
                        bestDistance = candidateDistance
                        improved = true
                    }
                }
            }
        }

        return best
    }

    private static func location(for shop: Shop) -> CLLocation {
        location(latitude: shop.latitude, longitude: shop.longitude)
    }

    private static func location(latitude: Double, longitude: Double) -> CLLocation {
        CLLocation(latitude: latitude, longitude: longitude)
    }

    private static func distance(_ lhs: CLLocation, _ rhs: CLLocation) -> CLLocationDistance {
        lhs.distance(from: rhs)
    }
}
