import Foundation

extension ShopStore {
    // MARK: - Progress

    var stats: ShopStats {
        var result = ShopStats()
        result.distinctVisited = Set(visits.map(\.shop.id)).count
        result.totalVisits = visits.count
        result.saved = savedShops.count
        result.added = customShops.count
        result.rated = shopRatings.count
        result.tagged = shopTags.values.reduce(0) { $0 + $1.count }
        result.tripStops = tripShopIDs.count
        result.points = result.totalVisits * 10
            + result.saved * 5
            + result.added * 25
            + result.rated * 5
            + result.tagged * 3
            + result.tripStops * 5
        return result
    }

    var achievements: [Achievement] {
        let s = stats
        return [
            Achievement(id: "first_save", name: "First Save", detail: "Save your first shop", icon: "heart.fill", current: s.saved, target: 1),
            Achievement(id: "collector", name: "Collector", detail: "Save 10 shops", icon: "heart.circle.fill", current: s.saved, target: 10),
            Achievement(id: "first_visit", name: "First Visit", detail: "Check in at a shop", icon: "mappin.circle.fill", current: s.totalVisits, target: 1),
            Achievement(id: "regular", name: "Regular", detail: "Check in 10 times", icon: "clock.fill", current: s.totalVisits, target: 10),
            Achievement(id: "scout", name: "Scout", detail: "Add a shop", icon: "plus.circle.fill", current: s.added, target: 1),
            Achievement(id: "cartographer", name: "Cartographer", detail: "Add 5 shops", icon: "map.fill", current: s.added, target: 5),
            Achievement(id: "critic", name: "Critic", detail: "Rate a shop", icon: "star.fill", current: s.rated, target: 1),
            Achievement(id: "critic_pro", name: "Critic Pro", detail: "Rate 10 shops", icon: "star.circle.fill", current: s.rated, target: 10),
            Achievement(id: "organizer", name: "Organizer", detail: "Tag a shop", icon: "tag.fill", current: s.tagged, target: 1),
            Achievement(id: "planner", name: "Planner", detail: "Add a trip stop", icon: "map", current: s.tripStops, target: 1),
            Achievement(id: "explorer", name: "Explorer", detail: "Visit 25 shops", icon: "binoculars.fill", current: s.distinctVisited, target: 25)
        ]
    }

    func setDisplayName(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ContentFilter.message(for: [trimmed]) == nil else { return }
        displayName = trimmed
        persistProfile()
    }

    func recordActivity(_ kind: ActivityKind, shop: Shop, detail: String?) {
        let item = ActivityItem(id: UUID().uuidString,
                                kind: kind,
                                shopID: shop.id,
                                shopName: shop.name,
                                detail: detail,
                                date: Date())
        activity.insert(item, at: 0)
        if activity.count > 100 {
            activity = Array(activity.prefix(100))
        }
        persistActivity()
    }
}
