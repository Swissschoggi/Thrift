import Foundation
import CoreLocation

enum ShopCategory: String, CaseIterable, Identifiable, Codable {
    case all = "All"
    case clothing = "Clothing"
    case furniture = "Furniture"
    case records = "Records"
    case books = "Books"
    case mixedFlea = "Mixed/Flea"

    var id: String { rawValue }
}

struct Shop: Identifiable, Codable, Hashable {
    let id: Int
    let name: String
    let category: ShopCategory
    let priceTier: Int          // 1...3
    let distanceText: String
    let rating: Double
    let tags: [String]
    let hours: String
    let address: String
    let note: String
    let coordinate: Coordinate

    struct Coordinate: Codable, Hashable {
        let latitude: Double
        let longitude: Double
        var clLocation: CLLocationCoordinate2D {
            CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        }
    }

    var priceString: String { String(repeating: "$", count: priceTier) }
}

// Mock data — swap coordinates for your real shop locations.
// These sit around a single mock city center; replace with
// CLGeocoder results or your own backend when ready.
extension Shop {
    static let sample: [Shop] = [
        Shop(id: 1, name: "Rust & Ruffle", category: .clothing, priceTier: 2,
             distanceText: "0.4 mi", rating: 4.6,
             tags: ["denim", "90s", "leather jackets"],
             hours: "11am–7pm", address: "214 Elm St",
             note: "Deep rack of Levi's 501s in back corner. Ask the owner about the locked glass case — vintage band tees rotate weekly.",
             coordinate: .init(latitude: 37.7849, longitude: -122.4094)),

        Shop(id: 2, name: "Second Sun Furnishings", category: .furniture, priceTier: 3,
             distanceText: "1.1 mi", rating: 4.8,
             tags: ["mid-century", "teak", "lighting"],
             hours: "10am–6pm", address: "88 Harbor Ave",
             note: "Best mid-century lighting selection in the city. Prices are firm but fair — delivery available for large pieces.",
             coordinate: .init(latitude: 37.7899, longitude: -122.4014)),

        Shop(id: 3, name: "Groove Merchant", category: .records, priceTier: 2,
             distanceText: "0.7 mi", rating: 4.5,
             tags: ["vinyl", "jazz", "soul"],
             hours: "12pm–8pm", address: "19 Vinyl Row",
             note: "Deep soul and jazz crates. Dollar bin outside on weekends — worth a flip-through every visit.",
             coordinate: .init(latitude: 37.7819, longitude: -122.4054)),

        Shop(id: 4, name: "The Dusty Shelf", category: .books, priceTier: 1,
             distanceText: "0.3 mi", rating: 4.3,
             tags: ["paperbacks", "rare finds", "trade-in"],
             hours: "9am–6pm", address: "5 Library Ln",
             note: "Trade-in credit toward store purchases. First editions kept behind the counter — just ask.",
             coordinate: .init(latitude: 37.7869, longitude: -122.4124)),

        Shop(id: 5, name: "Magpie Market", category: .mixedFlea, priceTier: 1,
             distanceText: "2.0 mi", rating: 4.1,
             tags: ["eclectic", "jewelry", "bric-a-brac"],
             hours: "Sat–Sun 8am–3pm", address: "Lot behind 400 Mill Rd",
             note: "Weekend-only outdoor stalls, 40+ vendors. Arrive early — the good jewelry booths sell out by 10am.",
             coordinate: .init(latitude: 37.7779, longitude: -122.3984)),

        Shop(id: 6, name: "Heirloom & Hem", category: .clothing, priceTier: 3,
             distanceText: "1.4 mi", rating: 4.7,
             tags: ["designer", "silk", "curated"],
             hours: "11am–6pm", address: "302 Garden Ct",
             note: "Carefully curated designer consignment. Higher price point but condition is always excellent.",
             coordinate: .init(latitude: 37.7909, longitude: -122.4074)),

        Shop(id: 7, name: "Found Objects Co.", category: .mixedFlea, priceTier: 2,
             distanceText: "0.9 mi", rating: 4.4,
             tags: ["decor", "oddities", "plants"],
             hours: "11am–7pm", address: "77 Canal St",
             note: "Part plant shop, part curiosity cabinet. Great for one-of-a-kind gifts.",
             coordinate: .init(latitude: 37.7839, longitude: -122.4034)),

        Shop(id: 8, name: "Spin Again", category: .records, priceTier: 1,
             distanceText: "1.8 mi", rating: 4.2,
             tags: ["classic rock", "punk", "$1 bin"],
             hours: "12pm–7pm", address: "901 Factory Rd",
             note: "Huge $1 bin out front. Owner will haggle on anything over $20.",
             coordinate: .init(latitude: 37.7929, longitude: -122.3944)),
    ]
}
