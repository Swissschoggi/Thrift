import SwiftUI
import MapKit
import CoreLocation

struct LocationPickerView: View {
    @Binding var coordinate: CLLocationCoordinate2D?
    @Binding var address: String
    var initialCoordinate: CLLocationCoordinate2D?
    var onSelect: ((CLLocationCoordinate2D, String) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss

    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var centerCoordinate: CLLocationCoordinate2D?
    @State private var isGeocoding = false

    var body: some View {
        NavigationStack {
            ZStack {
                Map(position: $cameraPosition)
                    .mapControls {
                        MapCompass()
                        MapScaleView()
                    }
                    .onMapCameraChange(frequency: .continuous) { context in
                        centerCoordinate = context.region.center
                    }

                Image(systemName: "mappin.circle.fill")
                    .font(.system(size: 42))
                    .foregroundStyle(.brown)
                    .offset(y: -21)
                    .allowsHitTesting(false)

                VStack {
                    Spacer()
                    Button {
                        useLocation()
                    } label: {
                        HStack {
                            if isGeocoding {
                                ProgressView()
                                    .tint(.white)
                            } else {
                                Image(systemName: "checkmark")
                            }
                            Text("Use this location")
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(.brown, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .foregroundStyle(.white)
                    }
                    .disabled(isGeocoding)
                    .padding()
                }
            }
            .navigationTitle("Choose Location")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onAppear {
                let start = initialCoordinate
                    ?? coordinate
                    ?? CLLocationCoordinate2D(latitude: 37.7749, longitude: -122.4194)
                centerCoordinate = start
                cameraPosition = .region(
                    MKCoordinateRegion(center: start,
                                       latitudinalMeters: 900,
                                       longitudinalMeters: 900)
                )
            }
        }
    }

    private func useLocation() {
        guard let center = centerCoordinate else {
            dismiss()
            return
        }
        coordinate = center
        isGeocoding = true
        reverseGeocode(center)
    }

    private func reverseGeocode(_ coordinate: CLLocationCoordinate2D) {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        CLGeocoder().reverseGeocodeLocation(location) { placemarks, _ in
            DispatchQueue.main.async {
                isGeocoding = false
                var label = ""
                if let placemark = placemarks?.first {
                    label = formattedAddress(from: placemark)
                    if !label.isEmpty {
                        address = label
                    }
                }
                onSelect?(coordinate, label.isEmpty ? "Pinned location" : label)
                dismiss()
            }
        }
    }

    private func formattedAddress(from placemark: CLPlacemark) -> String {
        var parts: [String] = []

        if let street = placemark.thoroughfare {
            if let number = placemark.subThoroughfare {
                parts.append("\(number) \(street)")
            } else {
                parts.append(street)
            }
        } else if let name = placemark.name {
            parts.append(name)
        }

        if let city = placemark.locality {
            parts.append(city)
        }
        if let area = placemark.administrativeArea {
            parts.append(area)
        }
        if let postal = placemark.postalCode {
            parts.append(postal)
        }

        return parts.joined(separator: ", ")
    }
}
