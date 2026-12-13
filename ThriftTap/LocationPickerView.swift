import SwiftUI
import MapKit
import CoreLocation

struct LocationPickerView: View {
    @Binding var coordinate: CLLocationCoordinate2D?
    @Binding var address: String
    var initialCoordinate: CLLocationCoordinate2D?
    var onSelect: ((CLLocationCoordinate2D, String) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss

    @StateObject private var search = PlaceSearchService()
    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var centerCoordinate: CLLocationCoordinate2D?
    @State private var isGeocoding = false
    @State private var isSearching = false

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
                        search.setRegion(context.region)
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

                VStack {
                    searchOverlay
                    Spacer()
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
                search.setRegion(
                    MKCoordinateRegion(center: start,
                                       latitudinalMeters: 40_000,
                                       longitudinalMeters: 40_000)
                )
            }
        }
    }

    private var searchOverlay: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.brown)

                TextField("Search for an address or place", text: Binding(
                    get: { search.query },
                    set: { search.updateQuery($0) }
                ))
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()

                if isSearching {
                    ProgressView()
                        .scaleEffect(0.8)
                }

                if !search.query.isEmpty {
                    Button {
                        search.clearResults()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(TTTheme.stroke, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.14), radius: 12, x: 0, y: 5)

            if !search.results.isEmpty {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(search.results.prefix(6)), id: \.self) { result in
                            Button {
                                select(result)
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "mappin.circle.fill")
                                        .foregroundStyle(.brown)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(result.title)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(TTTheme.ink)
                                            .lineLimit(1)
                                        Text(result.subtitle)
                                            .font(.caption)
                                            .foregroundStyle(TTTheme.subtleInk)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                            }
                            .buttonStyle(TTPressableStyle(scale: 0.98))

                            Divider()
                                .padding(.leading, 40)
                        }
                    }
                }
                .frame(maxHeight: 220)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(TTTheme.stroke, lineWidth: 1)
                )
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private func select(_ completion: MKLocalSearchCompletion) {
        search.clearResults()
        isSearching = true

        let request = MKLocalSearch.Request(completion: completion)
        MKLocalSearch(request: request).start { response, _ in
            DispatchQueue.main.async {
                isSearching = false
                guard let item = response?.mapItems.first else { return }

                let newCoordinate = item.placemark.coordinate
                coordinate = newCoordinate
                centerCoordinate = newCoordinate

                let label = formattedAddress(from: item.placemark)
                if !label.isEmpty {
                    address = label
                }

                withAnimation(.easeInOut) {
                    cameraPosition = .region(
                        MKCoordinateRegion(center: newCoordinate,
                                           latitudinalMeters: 900,
                                           longitudinalMeters: 900)
                    )
                }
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
