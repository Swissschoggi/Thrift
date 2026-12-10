import Foundation
@testable import Thrift

enum TestSupport {
    static func makeStore() -> ShopStore {
        let defaults = UserDefaults.standard
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("thrifttap.") {
            defaults.removeObject(forKey: key)
        }
        return ShopStore()
    }

    static func makeShop(id: String = UUID().uuidString,
                         name: String,
                         latitude: Double = 52.52,
                         longitude: Double = 13.405,
                         address: String = "Test Street 1",
                         schedule: ShopSchedule? = nil) -> Shop {
        Shop(id: id,
             name: name,
             latitude: latitude,
             longitude: longitude,
             address: address,
             schedule: schedule)
    }

    static func alwaysClosedSchedule() -> ShopSchedule {
        ShopSchedule(
            weekly: (1...7).map {
                WeekdayHours(weekday: $0, isClosed: true, intervals: [])
            },
            seasons: [],
            specials: [],
            notes: nil
        )
    }
}
