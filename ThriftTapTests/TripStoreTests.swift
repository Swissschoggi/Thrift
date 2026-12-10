import XCTest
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
}
