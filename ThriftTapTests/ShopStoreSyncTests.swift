import XCTest
@testable import Thrift

final class ShopStoreSyncTests: XCTestCase {
    func testGroupedReportsBucketsByShopAndPreservesOrder() {
        let first = RemoteShopReport(id: "r1",
                                     shopID: "shop-a",
                                     deviceID: "device",
                                     userID: nil,
                                     rating: 4,
                                     priceTier: "Budget",
                                     categories: ["vintage"],
                                     amenities: ["parking"])
        let second = RemoteShopReport(id: "r2",
                                      shopID: "shop-a",
                                      deviceID: "device",
                                      userID: "user",
                                      rating: 5,
                                      priceTier: nil,
                                      categories: [],
                                      amenities: [])
        let third = RemoteShopReport(id: "r3",
                                     shopID: "shop-b",
                                     deviceID: nil,
                                     userID: "user",
                                     rating: nil,
                                     priceTier: nil,
                                     categories: ["records"],
                                     amenities: [])

        let grouped = ShopStore.groupedReports(from: [first, second, third])

        XCTAssertEqual(grouped.count, 2)
        XCTAssertEqual(grouped["shop-a"]?.map(\.id), ["r1", "r2"])
        XCTAssertEqual(grouped["shop-a"]?.first?.rating, 4)
        XCTAssertEqual(grouped["shop-a"]?.first?.priceTier, .budget)
        XCTAssertEqual(grouped["shop-a"]?.first?.categories, ["vintage"])
        XCTAssertEqual(grouped["shop-b"]?.first?.categories, ["records"])
    }

    func testGroupedReportsWithEmptyInputReturnsEmpty() {
        XCTAssertTrue(ShopStore.groupedReports(from: []).isEmpty)
    }

    func testSyncCommunityDoesNothingWhileAlreadySyncing() {
        let store = TestSupport.makeStore()
        store.isSyncing = true

        store.syncCommunity()

        XCTAssertTrue(store.isSyncing)
        XCTAssertNil(store.lastSyncedAt)
        XCTAssertNil(store.syncError)
    }

    func testSyncReportsSkipsShopsWhoseReportsAreAlreadyLoaded() {
        let store = TestSupport.makeStore()
        let shop = TestSupport.makeShop(id: "loaded", name: "Loaded Thrift")
        store.reportsLoadedIDs = ["loaded"]

        store.syncReports(for: [shop])

        XCTAssertFalse(store.isLoadingReports)
        XCTAssertTrue(store.communityReportsByShop.isEmpty)
    }

    func testSyncReportsWithNoShopsReturnsImmediately() {
        let store = TestSupport.makeStore()

        store.syncReports(for: [])

        XCTAssertFalse(store.isLoadingReports)
        XCTAssertTrue(store.reportsLoadedIDs.isEmpty)
    }
}
