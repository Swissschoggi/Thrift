import SwiftUI
import MapKit
import CoreLocation

struct AddShopView: View {
    let shopToEdit: Shop?
    let onSaved: ((Shop) -> Void)?

    @EnvironmentObject var store: ShopStore
    @Environment(\.dismiss) private var dismiss

    @StateObject private var searchService = PlaceSearchService()

    @State private var name: String
    @State private var address: String
    @State private var phoneNumber: String
    @State private var website: String
    @State private var coordinate: CLLocationCoordinate2D?

    @State private var showingLocationPicker = false
    @State private var isResolving = false
    @State private var duplicate: Shop?
    @State private var showingDuplicateAlert = false
    @State private var errorMessage: String?

    init(shopToEdit: Shop? = nil, onSaved: ((Shop) -> Void)? = nil) {
        self.shopToEdit = shopToEdit
        self.onSaved = onSaved
        _name = State(initialValue: shopToEdit?.name ?? "")
        _address = State(initialValue: shopToEdit?.address ?? "")
        _phoneNumber = State(initialValue: shopToEdit?.phoneNumber ?? "")
        _website = State(initialValue: shopToEdit?.websiteURLString ?? "")
        _coordinate = State(
            initialValue: shopToEdit.map {
                CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
            }
        )
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                searchBar

                if isResolving {
                    ProgressView("Looking up place…")
                        .frame(maxWidth: .infinity)
                        .padding()
                } else if !searchService.results.isEmpty {
                    resultsList
                } else if coordinate == nil {
                    emptyState
                } else {
                    form
                }
            }
            .navigationTitle(shopToEdit == nil ? "Add a Shop" : "Edit Shop")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!canSave)
                }
            }
            .sheet(isPresented: $showingLocationPicker) {
                LocationPickerView(
                    coordinate: $coordinate,
                    address: $address,
                    initialCoordinate: coordinate ?? store.userLocation?.coordinate
                )
            }
            .alert("Shop may already exist", isPresented: $showingDuplicateAlert) {
                Button("Add Anyway") { }
                Button("Cancel", role: .cancel) { clearSelection() }
            } message: {
                Text(duplicateMessage)
            }
            .onAppear {
                if let location = store.userLocation {
                    searchService.setRegion(
                        MKCoordinateRegion(center: location.coordinate,
                                           latitudinalMeters: 40_000,
                                           longitudinalMeters: 40_000)
                    )
                }
            }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.brown)

            TextField("Search for a shop or place", text: Binding(
                get: { searchService.query },
                set: { searchService.updateQuery($0) }
            ))
            .textInputAutocapitalization(.words)
            .autocorrectionDisabled()

            if !searchService.query.isEmpty {
                Button {
                    searchService.clearResults()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background(.background, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.separator.opacity(0.4))
        )
        .padding()
    }

    private var resultsList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(searchService.results, id: \.self) { result in
                    Button {
                        select(result)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "mappin.circle.fill")
                                .foregroundStyle(.brown)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(result.title)
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Text(result.subtitle)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            Spacer()
                        }
                        .padding(.horizontal)
                        .padding(.vertical, 12)
                    }
                    .buttonStyle(.plain)

                    Divider()
                        .padding(.leading, 48)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Spacer()

            Image(systemName: "building.2")
                .font(.system(size: 44))
                .foregroundStyle(.brown)

            Text("Find a shop")
                .font(.headline)

            Text("Search for a thrift shop, or add one manually at your current location.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }

            if let location = store.userLocation {
                Button {
                    coordinate = location.coordinate
                    address = ""
                    reverseGeocode(location.coordinate)
                } label: {
                    Label("Use my current location", systemImage: "location.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(.brown)
            }

            Button {
                showingLocationPicker = true
            } label: {
                Label("Pick location on map", systemImage: "mappin.and.ellipse")
            }
            .buttonStyle(.bordered)

            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private var form: some View {
        Form {
            Section("Shop") {
                TextField("Name", text: $name)
                    .textInputAutocapitalization(.words)
                TextField("Address", text: $address)
                    .textInputAutocapitalization(.words)
            }

            Section("Contact (optional)") {
                TextField("Phone", text: $phoneNumber)
                    .keyboardType(.phonePad)
                TextField("Website", text: $website)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            Section("Location") {
                Button {
                    showingLocationPicker = true
                } label: {
                    HStack {
                        Image(systemName: "mappin.and.ellipse")
                            .foregroundStyle(.brown)
                        Text(coordinate == nil ? "Pick location" : "Adjust location")
                        Spacer()
                        if coordinate != nil {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.brown)
                        }
                    }
                }
            }
        }
    }

    private var duplicateMessage: String {
        if let duplicate {
            return "\(duplicate.name) is already nearby. Please check before adding a duplicate."
        }
        return "A similar shop is already nearby. Please check before adding a duplicate."
    }

    private var canSave: Bool {
        coordinate != nil
            && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func select(_ completion: MKLocalSearchCompletion) {
        searchService.clearResults()
        errorMessage = nil
        isResolving = true

        let request = MKLocalSearch.Request(completion: completion)
        MKLocalSearch(request: request).start { response, error in
            DispatchQueue.main.async {
                isResolving = false
                guard error == nil, let item = response?.mapItems.first else {
                    errorMessage = "Could not find that place. Try another result."
                    return
                }
                apply(item: item, fallbackName: completion.title)
            }
        }
    }

    private func apply(item: MKMapItem, fallbackName: String) {
        name = item.name ?? fallbackName
        address = formattedAddress(from: item.placemark)
        phoneNumber = item.phoneNumber ?? ""
        website = item.url?.absoluteString ?? ""

        let newCoordinate = item.placemark.coordinate
        coordinate = newCoordinate
        checkDuplicate(for: newCoordinate)
    }

    private func reverseGeocode(_ coordinate: CLLocationCoordinate2D) {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        CLGeocoder().reverseGeocodeLocation(location) { placemarks, _ in
            guard let placemark = placemarks?.first else { return }
            DispatchQueue.main.async {
                let formatted = formattedAddress(from: placemark)
                if !formatted.isEmpty {
                    address = formatted
                }
                if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    name = placemark.name ?? ""
                }
                checkDuplicate(for: coordinate)
            }
        }
    }

    private func checkDuplicate(for coordinate: CLLocationCoordinate2D) {
        guard let existing = store.nearbyShop(near: coordinate, excludingID: shopToEdit?.id) else {
            return
        }
        duplicate = existing
        showingDuplicateAlert = true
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

    private func save() {
        guard let coordinate else { return }

        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }

        let trimmedAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPhone = phoneNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedWebsite = website.trimmingCharacters(in: .whitespacesAndNewlines)

        let saved: Shop
        if let shopToEdit {
            saved = store.updateCustomShop(shopToEdit,
                                           name: trimmedName,
                                           address: trimmedAddress,
                                           coordinate: coordinate,
                                           phoneNumber: trimmedPhone.isEmpty ? nil : trimmedPhone,
                                           websiteURLString: trimmedWebsite.isEmpty ? nil : trimmedWebsite)
        } else {
            saved = store.addCustomShop(name: trimmedName,
                                        address: trimmedAddress,
                                        coordinate: coordinate,
                                        phoneNumber: trimmedPhone.isEmpty ? nil : trimmedPhone,
                                        websiteURLString: trimmedWebsite.isEmpty ? nil : trimmedWebsite)
        }

        onSaved?(saved)
        dismiss()
    }

    private func clearSelection() {
        name = ""
        address = ""
        phoneNumber = ""
        website = ""
        coordinate = nil
        duplicate = nil
        errorMessage = nil
        searchService.clearResults()
    }
}
