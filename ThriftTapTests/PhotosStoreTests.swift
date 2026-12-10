import XCTest
@testable import Thrift

final class PhotosStoreTests: XCTestCase {
    func testResetClearsAllPhotoState() {
        let store = PhotosStore()
        store.photosByShop = ["shop": []]
        store.photoFeed = []
        store.photoError = "boom"
        store.isLoadingPhotos = true
        store.photoLikeCounts = ["photo": 1]
        store.likedPhotoIDs = ["photo"]
        store.photoComments = ["photo": []]
        store.photoReports = []
        store.moderationPhotos = [:]
        store.isModerating = true

        store.reset()

        XCTAssertTrue(store.photosByShop.isEmpty)
        XCTAssertTrue(store.photoFeed.isEmpty)
        XCTAssertNil(store.photoError)
        XCTAssertFalse(store.isLoadingPhotos)
        XCTAssertTrue(store.photoLikeCounts.isEmpty)
        XCTAssertTrue(store.likedPhotoIDs.isEmpty)
        XCTAssertTrue(store.photoComments.isEmpty)
        XCTAssertTrue(store.photoReports.isEmpty)
        XCTAssertTrue(store.moderationPhotos.isEmpty)
        XCTAssertFalse(store.isModerating)
    }

    func testPhotoFailureMessageMapsAuthErrors() {
        let store = PhotosStore()

        let jwt = NSError(domain: "test",
                          code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "JWT expired"])
        XCTAssertEqual(store.photoFailureMessage(jwt),
                       "Your session expired. Sign in again and try once more.")

        let tooLarge = NSError(domain: "test",
                               code: 2,
                               userInfo: [NSLocalizedDescriptionKey: "Payload too large"])
        XCTAssertEqual(store.photoFailureMessage(tooLarge),
                       "That photo is too large.")
    }
}
