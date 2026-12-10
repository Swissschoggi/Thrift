import Foundation
import CoreLocation

final class LocationStore: NSObject, ObservableObject, @unchecked Sendable {
    @Published internal(set) var userLocation: CLLocation?
    @Published internal(set) var locationVersion = 0
    @Published internal(set) var authorizationStatus: CLAuthorizationStatus = .notDetermined
    @Published internal(set) var searchCenter: CLLocationCoordinate2D?
    @Published internal(set) var searchCenterLabel: String?
    @Published internal(set) var searchCenterVersion = 0

    let manager = CLLocationManager()

    var onFirstLocation: ((CLLocation) -> Void)?
    var onLocationError: ((any Error) -> Void)?

    override init() {
        super.init()
        authorizationStatus = manager.authorizationStatus
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func start() {
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        default:
            break
        }
    }

    func setSearchCenter(_ coordinate: CLLocationCoordinate2D?, label: String?) {
        searchCenter = coordinate
        searchCenterLabel = coordinate == nil ? nil : label
        searchCenterVersion += 1
    }
}

extension LocationStore: CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationStatus = manager.authorizationStatus
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        default:
            break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        userLocation = location
        locationVersion += 1
        if searchCenter == nil {
            onFirstLocation?(location)
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        guard userLocation == nil && searchCenter == nil else { return }
        onLocationError?(error)
    }
}
