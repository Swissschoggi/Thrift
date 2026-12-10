import Foundation

final class TripStore: ObservableObject, @unchecked Sendable {
    @Published internal(set) var tripShopIDs: [String] = []
    @Published internal(set) var tripShopCache: [Shop] = []

    func contains(_ shopID: String) -> Bool {
        tripShopIDs.contains(shopID)
    }
}
