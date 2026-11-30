import Foundation
import CoreLocation
import MapKit

enum ShopCategory: String, CaseIterable, Identifiable {
    case all = "All"
    case clothing = "Clothing"
    case furniture = "Furniture"
    case records = "Records"
    case books = "Books"
    case flea = "Flea Markets"

    var id: String { rawValue }

    var searchQueries: [String] {
        switch self {
        case .all:
            return [
                "thrift store",
                "second hand store",
                "consignment shop",
                "vintage clothing store",
                "charity shop",
                "flea market"
            ]
        case .clothing:
            return ["thrift clothing store", "vintage clothing store", "consignment shop"]
        case .furniture:
            return ["used furniture store", "thrift furniture", "consignment furniture"]
        case .records:
            return ["used record store", "vinyl record shop"]
        case .books:
            return ["used bookstore", "second hand books"]
        case .flea:
            return ["flea market", "swap meet"]
        }
    }
}

struct Shop: Identifiable, Codable, Hashable {
    let id: String
    let name: String
    let latitude: Double
    let longitude: Double
    let address: String
    let phoneNumber: String?
    let websiteURLString: String?

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    func distance(from location: CLLocation) -> CLLocationDistance {
        CLLocation(latitude: latitude, longitude: longitude).distance(from: location)
    }
}

extension Shop {
    init?(mapItem: MKMapItem) {
        guard let name = mapItem.name?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty else { return nil }

        let coordinate = mapItem.placemark.coordinate
        guard CLLocationCoordinate2DIsValid(coordinate),
              coordinate.latitude != 0 || coordinate.longitude != 0 else { return nil }

        let placemark = mapItem.placemark
        let title = placemark.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let fallbackAddress = [
            placemark.thoroughfare,
            placemark.locality,
            placemark.administrativeArea,
            placemark.postalCode
        ]
        .compactMap { $0 }
        .joined(separator: ", ")

        self.init(
            id: Shop.makeID(name: name, coordinate: coordinate),
            name: name,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            address: title.isEmpty ? fallbackAddress : title,
            phoneNumber: mapItem.phoneNumber,
            websiteURLString: mapItem.url?.absoluteString
        )
    }

    static func makeID(name: String, coordinate: CLLocationCoordinate2D) -> String {
        let latitude = (coordinate.latitude * 10000).rounded() / 10000
        let longitude = (coordinate.longitude * 10000).rounded() / 10000
        return "\(name.lowercased())|\(latitude)|\(longitude)"
    }
}
