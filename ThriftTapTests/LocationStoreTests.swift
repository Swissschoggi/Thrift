import XCTest
import CoreLocation
@testable import Thrift

final class LocationStoreTests: XCTestCase {
    func testSetSearchCenterStoresCoordinateLabelAndBumpsVersion() {
        let store = LocationStore()
        let initialVersion = store.searchCenterVersion
        let coordinate = CLLocationCoordinate2D(latitude: 52.52, longitude: 13.405)

        store.setSearchCenter(coordinate, label: "Berlin")

        XCTAssertEqual(store.searchCenter?.latitude, coordinate.latitude)
        XCTAssertEqual(store.searchCenter?.longitude, coordinate.longitude)
        XCTAssertEqual(store.searchCenterLabel, "Berlin")
        XCTAssertEqual(store.searchCenterVersion, initialVersion + 1)
    }

    func testClearingSearchCenterRemovesLabelAndBumpsVersion() {
        let store = LocationStore()
        store.setSearchCenter(CLLocationCoordinate2D(latitude: 52.52, longitude: 13.405),
                              label: "Berlin")
        let versionAfterSelection = store.searchCenterVersion

        store.setSearchCenter(nil, label: "Ignored")

        XCTAssertNil(store.searchCenter)
        XCTAssertNil(store.searchCenterLabel)
        XCTAssertEqual(store.searchCenterVersion, versionAfterSelection + 1)
    }
}
