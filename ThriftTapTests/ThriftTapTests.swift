import XCTest
@testable import Thrift

final class ThriftTapTests: XCTestCase {
    func testShopClassifierRecognizesThriftSignal() {
        XCTAssertTrue(ShopClassifier.hasThriftSignal("Downtown Thrift Store"))
        XCTAssertFalse(ShopClassifier.hasThriftSignal("Coffee Bar"))
    }
    private func testCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }

    private func testDate(_ year: Int,
                          _ month: Int,
                          _ day: Int,
                          calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? Date()
    }

    private func makeItem(id: String = UUID().uuidString,
                          currency: String = "USD",
                          actualPrice: Double?,
                          spentAt: Date?,
                          shopName: String?,
                          createdAt: Date,
                          calendar: Calendar) -> ShoppingListItem {
        ShoppingListItem(id: id,
                         userID: "user",
                         title: "Item",
                         quantity: 1,
                         categoryID: nil,
                         estimatedPrice: nil,
                         currency: currency,
                         isChecked: true,
                         actualPrice: actualPrice,
                         spentAt: spentAt,
                         shopName: shopName,
                         purchaseNote: nil,
                         createdAt: createdAt,
                         updatedAt: createdAt)
    }

    func testSpendAnalyticsBuildsMonthlyTrendAndTopShops() {
        let calendar = testCalendar()
        let now = testDate(2026, 6, 15, calendar: calendar)
        let items = [
            makeItem(id: "june", actualPrice: 30, spentAt: testDate(2026, 6, 2, calendar: calendar),
                     shopName: "Alpha Thrift", createdAt: now, calendar: calendar),
            makeItem(id: "may", actualPrice: 50, spentAt: testDate(2026, 5, 2, calendar: calendar),
                     shopName: "Alpha Thrift", createdAt: now, calendar: calendar),
            makeItem(id: "eur", currency: "EUR", actualPrice: 99,
                     spentAt: testDate(2026, 5, 2, calendar: calendar),
                     shopName: "Euro Thrift", createdAt: now, calendar: calendar),
            makeItem(id: "old", actualPrice: 10, spentAt: testDate(2025, 11, 2, calendar: calendar),
                     shopName: "Old Thrift", createdAt: now, calendar: calendar)
        ]

        let trend = SpendAnalytics.trend(for: items,
                                         currency: "USD",
                                         now: now,
                                         calendar: calendar,
                                         months: 6)
        let topShops = SpendAnalytics.topShops(for: items, currency: "USD")

        XCTAssertEqual(trend.monthly.count, 6)
        XCTAssertEqual(trend.thisMonth, 30, accuracy: 0.001)
        XCTAssertEqual(trend.lastMonth, 50, accuracy: 0.001)
        XCTAssertEqual(trend.monthOverMonthDelta, -20, accuracy: 0.001)
        XCTAssertEqual(trend.averagePerMonth, 80.0 / 6.0, accuracy: 0.001)
        XCTAssertEqual(trend.monthly.last?.month, calendar.date(from: DateComponents(year: 2026, month: 6, day: 1)))
        XCTAssertEqual(topShops.first?.name, "Alpha Thrift")
        XCTAssertEqual(topShops.first?.total ?? 0, 80, accuracy: 0.001)
        XCTAssertEqual(topShops.first?.count, 2)
    }

    func testVisitInsightsBuildsHistoryAndTrend() {
        let calendar = testCalendar()
        let now = testDate(2026, 6, 15, calendar: calendar)
        let shopA = TestSupport.makeShop(id: "a", name: "Alpha Thrift")
        let shopB = TestSupport.makeShop(id: "b", name: "Beta Thrift")
        let shopC = TestSupport.makeShop(id: "c", name: "Gamma Thrift")
        let shopD = TestSupport.makeShop(id: "d", name: "Delta Thrift")

        let visits = [
            Visit(id: "1", shop: shopA, date: testDate(2026, 6, 1, calendar: calendar), note: nil),
            Visit(id: "2", shop: shopA, date: testDate(2026, 6, 10, calendar: calendar), note: nil),
            Visit(id: "3", shop: shopB, date: testDate(2026, 5, 5, calendar: calendar), note: nil),
            Visit(id: "4", shop: shopC, date: testDate(2026, 1, 3, calendar: calendar), note: nil),
            Visit(id: "5", shop: shopD, date: testDate(2025, 11, 3, calendar: calendar), note: nil)
        ]

        let insights = VisitInsightsBuilder.build(from: visits,
                                                  now: now,
                                                  calendar: calendar,
                                                  months: 6)

        XCTAssertEqual(insights.totalVisits, 5)
        XCTAssertEqual(insights.uniqueShops, 4)
        XCTAssertEqual(insights.visitsThisMonth, 2)
        XCTAssertEqual(insights.visitsLastMonth, 1)
        XCTAssertEqual(insights.monthOverMonthChange, 1)
        XCTAssertEqual(insights.monthly.count, 6)
        XCTAssertEqual(insights.monthly.last?.count, 2)
        XCTAssertEqual(insights.monthly[insights.monthly.count - 2].count, 1)
        XCTAssertEqual(insights.topShopName, "Alpha Thrift")
        XCTAssertEqual(insights.topShopVisits, 2)
        XCTAssertEqual(insights.averagePerMonth, 4.0 / 6.0, accuracy: 0.001)
    }

    func testSharedImportMatcherFindsNearbyAndNameMatches() {
        let knownShops = [
            SharedKnownShop(id: "near", name: "Alpha Vintage",
                            address: "Main Street 1", latitude: 52.52, longitude: 13.405),
            SharedKnownShop(id: "far", name: "Other Shop",
                            address: "Elsewhere", latitude: 40.7128, longitude: -74.0060)
        ]

        let nearby = SharedImportMatcher.matches(
            urlString: "https://www.google.com/maps/@52.5201,13.4051,17z",
            title: nil,
            text: nil,
            knownShops: knownShops
        )
        XCTAssertEqual(nearby.first?.shop.id, "near")
        XCTAssertEqual(nearby.first?.reason, .nearby)

        let byQuery = SharedImportMatcher.matches(
            urlString: "https://maps.google.com/?q=52.52,13.405",
            title: nil,
            text: nil,
            knownShops: knownShops
        )
        XCTAssertEqual(byQuery.first?.shop.id, "near")

        let byName = SharedImportMatcher.matches(
            urlString: "https://www.google.com/maps/search/Alpha%20Vintage",
            title: "Alpha Vintage",
            text: nil,
            knownShops: knownShops
        )
        XCTAssertEqual(byName.first?.shop.id, "near")
        XCTAssertEqual(byName.first?.reason, .name)

        let unknown = SharedImportMatcher.matches(
            urlString: "https://www.google.com/maps/@10.0,10.0,12z",
            title: "Somewhere Else",
            text: nil,
            knownShops: knownShops
        )
        XCTAssertTrue(unknown.isEmpty)
    }

}
