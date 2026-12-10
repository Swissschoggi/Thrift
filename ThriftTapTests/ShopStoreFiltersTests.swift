import XCTest
import CoreLocation
@testable import Thrift

final class ShopStoreFiltersTests: XCTestCase {
    private let center = CLLocationCoordinate2D(latitude: 52.52, longitude: 13.405)

    func testActiveFilterCountAndReset() {
        let store = TestSupport.makeStore()
        XCTAssertEqual(store.activeFilterCount, 0)
        XCTAssertFalse(store.hasActiveFilters)

        store.applyFilters(maxDistanceKm: 5,
                           requirePhone: true,
                           requireWebsite: false,
                           onlyCustom: false,
                           onlySaved: false,
                           onlyVisited: false,
                           onlyTrip: false,
                           openNow: false,
                           sort: .name,
                           minRating: 4,
                           priceTier: .budget,
                           amenities: ["parking"])

        XCTAssertEqual(store.activeFilterCount, 6)
        XCTAssertTrue(store.hasActiveFilters)

        store.resetFilters()

        XCTAssertEqual(store.activeFilterCount, 0)
        XCTAssertFalse(store.hasActiveFilters)
    }

    func testApplyFiltersClampsInvalidValues() {
        let store = TestSupport.makeStore()

        store.applyFilters(maxDistanceKm: -10,
                           requirePhone: false,
                           requireWebsite: false,
                           onlyCustom: false,
                           onlySaved: false,
                           onlyVisited: false,
                           onlyTrip: false,
                           sort: .distance,
                           minRating: 99)

        XCTAssertEqual(store.filterMaxDistanceKm, 0)
        XCTAssertEqual(store.filterMinRating, 5)
    }

    func testNoShopsMatchOnlySavedFilter() {
        let store = TestSupport.makeStore()
        store.customShops = [
            TestSupport.makeShop(id: "a", name: "Alpha Thrift"),
            TestSupport.makeShop(id: "b", name: "Beta Thrift")
        ]
        store.applyFilters(maxDistanceKm: 0,
                           requirePhone: false,
                           requireWebsite: false,
                           onlyCustom: false,
                           onlySaved: true,
                           onlyVisited: false,
                           onlyTrip: false,
                           sort: .distance)

        XCTAssertTrue(store.visibleShops.isEmpty)
    }

    func testSortByName() {
        let store = TestSupport.makeStore()
        store.customShops = [
            TestSupport.makeShop(id: "b", name: "Beta Thrift"),
            TestSupport.makeShop(id: "a", name: "Alpha Thrift")
        ]
        store.applyFilters(maxDistanceKm: 0,
                           requirePhone: false,
                           requireWebsite: false,
                           onlyCustom: false,
                           onlySaved: false,
                           onlyVisited: false,
                           onlyTrip: false,
                           sort: .name)

        XCTAssertEqual(store.visibleShops.map(\.id), ["a", "b"])
    }

    func testDistanceFilterExcludesFarShop() {
        let store = TestSupport.makeStore()
        store.searchCenter = center
        store.customShops = [
            TestSupport.makeShop(id: "near",
                                 name: "Near Thrift",
                                 latitude: center.latitude,
                                 longitude: center.longitude),
            TestSupport.makeShop(id: "far",
                                 name: "Far Thrift",
                                 latitude: center.latitude + 0.1,
                                 longitude: center.longitude)
        ]
        store.applyFilters(maxDistanceKm: 1,
                           requirePhone: false,
                           requireWebsite: false,
                           onlyCustom: false,
                           onlySaved: false,
                           onlyVisited: false,
                           onlyTrip: false,
                           sort: .distance)

        XCTAssertEqual(store.visibleShops.map(\.id), ["near"])
    }

    func testSelectedTagWithNoMatchingShopsReturnsEmpty() {
        let store = TestSupport.makeStore()
        store.customShops = [TestSupport.makeShop(id: "a", name: "Alpha Thrift")]
        store.selectTag("records")

        XCTAssertTrue(store.visibleShops.isEmpty)
    }
}
