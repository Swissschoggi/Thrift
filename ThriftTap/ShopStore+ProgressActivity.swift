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


struct MonthlyVisitPoint: Identifiable, Equatable, Sendable {
    let month: Date
    let count: Int

    var id: Date { month }
}

struct VisitInsights: Equatable, Sendable {
    let totalVisits: Int
    let uniqueShops: Int
    let visitsThisMonth: Int
    let visitsLastMonth: Int
    let monthly: [MonthlyVisitPoint]
    let topShopName: String?
    let topShopVisits: Int

    var monthOverMonthChange: Int {
        visitsThisMonth - visitsLastMonth
    }

    var averagePerMonth: Double {
        guard !monthly.isEmpty else { return 0 }
        let total = monthly.reduce(0) { $0 + $1.count }
        return Double(total) / Double(monthly.count)
    }
}

enum VisitInsightsBuilder {
    static func build(from visits: [Visit],
                      now: Date = Date(),
                      calendar: Calendar = .current,
                      months: Int = 6) -> VisitInsights {
        let monthCount = max(months, 1)
        let currentMonth = startOfMonth(for: now, calendar: calendar)
        let monthStarts: [Date] = (0..<monthCount).reversed().compactMap { offset in
            calendar.date(byAdding: .month, value: -offset, to: currentMonth)
        }
        let monthSet = Set(monthStarts)

        var countsByMonth: [Date: Int] = [:]
        var shopCounts: [String: (name: String, count: Int)] = [:]
        var uniqueShopIDs = Set<String>()

        for visit in visits {
            uniqueShopIDs.insert(visit.shop.id)

            let month = startOfMonth(for: visit.date, calendar: calendar)
            if monthSet.contains(month) {
                countsByMonth[month, default: 0] += 1
            }

            var entry = shopCounts[visit.shop.id] ?? (visit.shop.name, 0)
            entry.name = visit.shop.name
            entry.count += 1
            shopCounts[visit.shop.id] = entry
        }

        let monthly = monthStarts.map {
            MonthlyVisitPoint(month: $0, count: countsByMonth[$0, default: 0])
        }

        let topShop = shopCounts.values.max { lhs, rhs in
            if lhs.count == rhs.count {
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedDescending
            }
            return lhs.count < rhs.count
        }

        let thisMonth = countsByMonth[currentMonth, default: 0]
        let lastMonth = monthStarts.count >= 2
            ? countsByMonth[monthStarts[monthStarts.count - 2], default: 0]
            : 0

        return VisitInsights(totalVisits: visits.count,
                             uniqueShops: uniqueShopIDs.count,
                             visitsThisMonth: thisMonth,
                             visitsLastMonth: lastMonth,
                             monthly: monthly,
                             topShopName: topShop?.name,
                             topShopVisits: topShop?.count ?? 0)
    }

    private static func startOfMonth(for date: Date, calendar: Calendar) -> Date {
        let components = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: components) ?? date
    }
}
