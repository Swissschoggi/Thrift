import XCTest
import CoreLocation
@testable import Thrift

final class TripStoreTests: XCTestCase {
    func testContainsMatchesTripIDs() {
        let store = TripStore()
        store.tripShopIDs = ["a", "b"]

        XCTAssertTrue(store.contains("a"))
        XCTAssertFalse(store.contains("c"))
    }

    func testShopStoreForwardsTripStateToTripStore() {
        let store = TestSupport.makeStore()
        let shop = TestSupport.makeShop(id: "tripped", name: "Tripped Thrift")

        store.tripShopIDs = [shop.id]
        store.tripShopCache = [shop]

        XCTAssertEqual(store.trips.tripShopIDs, [shop.id])
        XCTAssertEqual(store.trips.tripShopCache.map(\.id), [shop.id])
    }
    func testRouteOptimizerOrdersStopsAlongShortestPath() {
        let origin = CLLocationCoordinate2D(latitude: 0, longitude: 0)
        let far = TestSupport.makeShop(id: "far", name: "Far Thrift", latitude: 0, longitude: 0.03)
        let near = TestSupport.makeShop(id: "near", name: "Near Thrift", latitude: 0, longitude: 0.01)
        let mid = TestSupport.makeShop(id: "mid", name: "Mid Thrift", latitude: 0, longitude: 0.02)
        let input = [far, near, mid]

        let ordered = TripRouteOptimizer.optimize(input, startingAt: origin)

        XCTAssertEqual(ordered.map(\.id), ["near", "mid", "far"])
        XCTAssertLessThan(TripRouteOptimizer.distance(ordered, startingAt: origin),
                          TripRouteOptimizer.distance(input, startingAt: origin))
    }

    func testOptimizeTripOrderReordersStopsFromSearchOrigin() {
        let store = TestSupport.makeStore()
        let far = TestSupport.makeShop(id: "far", name: "Far Thrift", latitude: 0, longitude: 0.03)
        let near = TestSupport.makeShop(id: "near", name: "Near Thrift", latitude: 0, longitude: 0.01)
        let mid = TestSupport.makeShop(id: "mid", name: "Mid Thrift", latitude: 0, longitude: 0.02)
        store.customShops = [far, near, mid]
        store.tripShopIDs = [far.id, near.id, mid.id]
        store.tripShopCache = [far, near, mid]
        store.searchCenter = CLLocationCoordinate2D(latitude: 0, longitude: 0)

        let changed = store.optimizeTripOrder()

        XCTAssertTrue(changed)
        XCTAssertEqual(store.tripShopIDs, ["near", "mid", "far"])
    }

}
