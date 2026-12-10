import XCTest
@testable import Thrift

final class ThriftTapTests: XCTestCase {
    func testShopClassifierRecognizesThriftSignal() {
        XCTAssertTrue(ShopClassifier.hasThriftSignal("Downtown Thrift Store"))
        XCTAssertFalse(ShopClassifier.hasThriftSignal("Coffee Bar"))
    }
}
