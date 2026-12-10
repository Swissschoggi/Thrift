import XCTest
@testable import Thrift

final class TripPlannerTests: XCTestCase {
    private let center = (latitude: 52.52, longitude: 13.405)

    private func preferences(categoryIDs: Set<String> = [],
                             keyword: String = "",
                             radiusKm: Int = 10,
                             maxStops: Int = 5,
                             day: Date = Date()) -> TripPreferences {
        TripPreferences(areaLabel: "Berlin",
                        latitude: center.latitude,
                        longitude: center.longitude,
                        radiusKm: radiusKm,
                        categoryIDs: categoryIDs,
                        keyword: keyword,
                        priceTier: nil,
                        amenityIDs: [],
                        maxStops: maxStops,
                        startAtUserLocation: false,
                        day: day)
    }

    @MainActor
    func testGenerateReturnsNearbyKnownShop() async {
        let store = TestSupport.makeStore()
        let shop = TestSupport.makeShop(id: "near",
                                        name: "Downtown Thrift",
                                        latitude: center.latitude,
                                        longitude: center.longitude)
        store.customShops = [shop]

        let result = await TripPlanner.generate(preferences: preferences(),
                                                store: store,
                                                userLocation: nil,
                                                includeRemoteResults: false)

        XCTAssertEqual(result.map(\.id), [shop.id])
    }

    @MainActor
    func testGenerateRespectsMaxStopsAndPrefersNearerShop() async {
        let store = TestSupport.makeStore()
        let near = TestSupport.makeShop(id: "near",
                                        name: "Near Thrift",
                                        latitude: center.latitude,
                                        longitude: center.longitude)
        let mid = TestSupport.makeShop(id: "mid",
                                       name: "Mid Thrift",
                                       latitude: center.latitude + 0.01,
                                       longitude: center.longitude)
        store.customShops = [mid, near]

        let result = await TripPlanner.generate(preferences: preferences(maxStops: 1),
                                                store: store,
                                                userLocation: nil,
                                                includeRemoteResults: false)

        XCTAssertEqual(result.map(\.id), [near.id])
    }

    @MainActor
    func testGenerateWithNoKnownShopsReturnsEmpty() async {
        let store = TestSupport.makeStore()

        let result = await TripPlanner.generate(preferences: preferences(),
                                                store: store,
                                                userLocation: nil,
                                                includeRemoteResults: false)

        XCTAssertTrue(result.isEmpty)
    }

    @MainActor
    func testGenerateExcludesShopClosedOnTripDay() async {
        let store = TestSupport.makeStore()
        let shop = TestSupport.makeShop(id: "closed",
                                        name: "Closed Thrift",
                                        latitude: center.latitude,
                                        longitude: center.longitude,
                                        schedule: TestSupport.alwaysClosedSchedule())
        store.customShops = [shop]

        let result = await TripPlanner.generate(preferences: preferences(),
                                                store: store,
                                                userLocation: nil,
                                                includeRemoteResults: false)

        XCTAssertTrue(result.isEmpty)
    }

    @MainActor
    func testGenerateExcludesShopOutsideRadius() async {
        let store = TestSupport.makeStore()
        let farShop = TestSupport.makeShop(id: "far",
                                           name: "Far Away Thrift",
                                           latitude: center.latitude + 1.0,
                                           longitude: center.longitude)
        store.customShops = [farShop]

        let result = await TripPlanner.generate(preferences: preferences(radiusKm: 5),
                                                store: store,
                                                userLocation: nil,
                                                includeRemoteResults: false)

        XCTAssertTrue(result.isEmpty)
    }

    func testInferredCategoriesUsesNameAndAddress() {
        let shop = TestSupport.makeShop(name: "Vintage Records",
                                        address: "12 Book Lane")

        let categories = TripPlanner.inferredCategories(for: shop)

        XCTAssertTrue(categories.contains("vintage"))
        XCTAssertTrue(categories.contains("records"))
        XCTAssertTrue(categories.contains("books"))
    }

    func testInferredCategoriesReturnsEmptyForGenericShop() {
        let shop = TestSupport.makeShop(name: "Corner Shop", address: "Main Street")

        XCTAssertTrue(TripPlanner.inferredCategories(for: shop).isEmpty)
    }
}
