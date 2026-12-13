import SwiftUI
import MapKit
import CoreLocation
import UIKit

struct AddShopView: View {
    let shopToEdit: Shop?
    let onSaved: ((Shop) -> Void)?

    @EnvironmentObject var store: ShopStore
    @EnvironmentObject var location: LocationStore
    @EnvironmentObject var session: UserSession
    @Environment(\.dismiss) private var dismiss

    @StateObject private var searchService = PlaceSearchService()
    @State private var showingLogin = false

    @State private var name: String
    @State private var address: String
    @State private var phoneNumber: String
    @State private var website: String
    @State private var openingHours: String
    @State private var scheduleNotes: String
    @State private var publicNotes: String
    @State private var coordinate: CLLocationCoordinate2D?
    @State private var selectedTagIDs: Set<String> = []
    @State private var schedule: ShopSchedule?
    @State private var showingLocationPicker = false
    @State private var showingScheduleEditor = false
    @State private var showingGoogleMapsImport = false

    @State private var isResolving = false
    @State private var duplicate: Shop?
    @State private var showingDuplicateAlert = false
    @State private var errorMessage: String?
    @State private var didLoadInitialTags = false

    init(shopToEdit: Shop? = nil, onSaved: ((Shop) -> Void)? = nil) {
        self.shopToEdit = shopToEdit
        self.onSaved = onSaved
        _name = State(initialValue: shopToEdit?.name ?? "")
        _address = State(initialValue: shopToEdit?.address ?? "")
        _phoneNumber = State(initialValue: shopToEdit?.phoneNumber ?? "")
        _website = State(initialValue: shopToEdit?.websiteURLString ?? "")
        _openingHours = State(initialValue: shopToEdit?.openingHours ?? "")
        _scheduleNotes = State(initialValue: shopToEdit?.scheduleNotes ?? "")
        _publicNotes = State(initialValue: shopToEdit?.publicNotes ?? "")
        _schedule = State(initialValue: shopToEdit?.schedule)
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
                    TTLoadingView(message: "Looking up place…")
                        .padding()
                } else if !searchService.results.isEmpty {
                    resultsList
                } else if coordinate == nil {
                    choosePrompt
                } else {
                    selectedContent
                }
            }
            .background(TTBackground())
            .toolbarBackground(.hidden, for: .navigationBar)
            .navigationTitle(shopToEdit == nil ? "Add a Shop" : "Change Shop")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(shopToEdit == nil ? "Add" : "Save") { save() }
                        .disabled(!canSave)
                }
            }
            .sheet(isPresented: $showingLocationPicker) {
                LocationPickerView(
                    coordinate: $coordinate,
                    address: $address,
                    initialCoordinate: location.searchCenter ?? location.userLocation?.coordinate,
                    onSelect: { coordinate, label in
                        self.coordinate = coordinate
                        if address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            address = label
                        }
                    }
                )
            }
            .sheet(isPresented: $showingLogin) {
                LoginView()
            }
            .sheet(isPresented: $showingScheduleEditor) {
                ScheduleEditorView(schedule: Binding(
                    get: { schedule ?? ShopSchedule.makeDefault() },
                    set: { schedule = $0 }
                ))
            }
            .sheet(isPresented: $showingGoogleMapsImport) {
                GoogleMapsListImportView()
                    .environmentObject(store)
            }
            .alert("Shop may already exist", isPresented: $showingDuplicateAlert) {
                Button("Add Anyway") { }
                Button("Cancel", role: .cancel) { clearSelection() }
            } message: {
                Text(duplicateMessage)
            }
            .onAppear {
                if !didLoadInitialTags {
                    didLoadInitialTags = true
                    if let shopToEdit {
                        selectedTagIDs = Set(store.categories(for: shopToEdit).map(\.id))
                    }
                }

                if let userLocation = location.userLocation {
                    searchService.setRegion(
                        MKCoordinateRegion(center: userLocation.coordinate,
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
                .foregroundStyle(TTTheme.accent)

            TextField("Search for an existing place", text: Binding(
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
                        .foregroundStyle(TTTheme.subtleInk)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(TTTheme.paper, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .strokeBorder(TTTheme.stroke, lineWidth: 1)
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
                                .foregroundStyle(TTTheme.accent)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(result.title)
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Text(result.subtitle)
                                    .font(.subheadline)
                                    .foregroundStyle(TTTheme.subtleInk)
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

    private var choosePrompt: some View {
        VStack(spacing: 14) {
            Spacer()

            Image(systemName: "mappin.and.ellipse")
                .font(.system(size: 44))
                .foregroundStyle(TTTheme.accent)

            Text("Choose a shop")
                .font(.headline)

            Text("Search for an existing place, or pick a location on the map and add your own name, hours, and notes.")
                .font(.subheadline)
                .foregroundStyle(TTTheme.subtleInk)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            Button {
                Haptics.tap()
                showingLocationPicker = true
            } label: {
                Label("Pick a Location on the Map", systemImage: "mappin.and.ellipse")
            }
            .buttonStyle(TTPrimaryButtonStyle())
            .padding(.horizontal, 32)

            Button {
                Haptics.tap()
                showingGoogleMapsImport = true
            } label: {
                Label("Import from Google Maps", systemImage: "map")
            }
            .buttonStyle(TTSecondaryButtonStyle())
            .padding(.horizontal, 32)

            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }

            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private var selectedContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                TTCard {
                    VStack(alignment: .leading, spacing: 12) {
                        TTSectionHeader(title: shopToEdit == nil ? "Shop details" : "Edit shop",
                                        subtitle: "Name it, add hours, and share a public note")
                        field("Name", text: $name)
                        field("Address", text: $address)
                        field("Phone", text: $phoneNumber, keyboard: .phonePad)
                        field("Website", text: $website, keyboard: .URL)
                        field("Public note", text: $publicNotes, axis: .vertical)
                    }
                }

                TTCard {
                    VStack(alignment: .leading, spacing: 10) {
                        TTSectionHeader(title: "Hours & schedule",
                                        subtitle: "Regular, seasonal, and special dates")

                        if let schedule, schedule.hasContent {
                            ForEach(schedule.summaryLines, id: \.self) { line in
                                Text(line)
                                    .font(.caption)
                                    .foregroundStyle(TTTheme.subtleInk)
                            }
                            if !schedule.seasons.isEmpty {
                                Text("Plus \(schedule.seasons.count) seasonal override\(schedule.seasons.count == 1 ? "" : "s").")
                                    .font(.caption2)
                                    .foregroundStyle(TTTheme.subtleInk)
                            }
                            if !schedule.specials.isEmpty {
                                Text("\(schedule.specials.count) special date\(schedule.specials.count == 1 ? "" : "s").")
                                    .font(.caption2)
                                    .foregroundStyle(TTTheme.subtleInk)
                            }
                        } else {
                            Text("No hours set yet.")
                                .font(.caption)
                                .foregroundStyle(TTTheme.subtleInk)
                        }

                        Button {
                            Haptics.tap()
                            showingScheduleEditor = true
                        } label: {
                            Label(schedule == nil ? "Set Hours" : "Edit Hours",
                                  systemImage: "clock")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(TTSecondaryButtonStyle())
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        clearSelection()
                    } label: {
                        Label("Different Place", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .buttonStyle(TTSecondaryButtonStyle())

                    Button {
                        Haptics.tap()
                        showingLocationPicker = true
                    } label: {
                        Label("Map", systemImage: "mappin.and.ellipse")
                    }
                    .buttonStyle(TTSecondaryButtonStyle())
                }

                TTCard {
                    VStack(alignment: .leading, spacing: 12) {
                        TTSectionHeader(title: "Categories")
                        TTFlowLayout(spacing: 8, lineSpacing: 8) {
                            ForEach(store.availableCategories) { tag in
                                TTPill(tag.name, isSelected: selectedTagIDs.contains(tag.id)) {
                                    withAnimation(.spring(response: 0.32, dampingFraction: 0.75)) {
                                        if selectedTagIDs.contains(tag.id) {
                                            selectedTagIDs.remove(tag.id)
                                        } else {
                                            selectedTagIDs.insert(tag.id)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding()
        }
    }

    private func field(_ title: String,
                       text: Binding<String>,
                       axis: Axis = .horizontal,
                       keyboard: UIKeyboardType = .default) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(TTTheme.subtleInk)
            TextField(title, text: text, axis: axis)
                .keyboardType(keyboard)
                .textInputAutocapitalization(axis == .vertical ? .sentences : .words)
                .autocorrectionDisabled(axis == .horizontal)
                .foregroundStyle(TTTheme.ink)
                .padding(12)
                .background(TTTheme.canvas.opacity(0.65),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(TTTheme.stroke, lineWidth: 1)
                )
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
        guard session.isLoggedIn else {
            showingLogin = true
            return
        }

        guard let coordinate else { return }

        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }

        let trimmedAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPhone = phoneNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedWebsite = website.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPublicNotes = publicNotes.trimmingCharacters(in: .whitespacesAndNewlines)
        let legacyHours = schedule?.summaryText
        let scheduleNotesText = schedule?.notes

        var filterTexts: [String?] = [
            trimmedName, trimmedAddress, trimmedPublicNotes,
            scheduleNotesText, legacyHours
        ]
        if let schedule {
            filterTexts.append(contentsOf: schedule.seasons.flatMap { [$0.name, $0.note] })
            filterTexts.append(contentsOf: schedule.specials.map(\.note))
        }
        if let message = ContentFilter.message(for: filterTexts) {
            errorMessage = message
            return
        }

        let saved: Shop
        if let shopToEdit {
            saved = store.updateCustomShop(shopToEdit,
                                           name: trimmedName,
                                           address: trimmedAddress,
                                           coordinate: coordinate,
                                           phoneNumber: trimmedPhone.isEmpty ? nil : trimmedPhone,
                                           websiteURLString: trimmedWebsite.isEmpty ? nil : trimmedWebsite,
                                           openingHours: legacyHours,
                                           scheduleNotes: scheduleNotesText,
                                           publicNotes: trimmedPublicNotes.isEmpty ? nil : trimmedPublicNotes,
                                           schedule: schedule)
        } else {
            saved = store.addCustomShop(name: trimmedName,
                                        address: trimmedAddress,
                                        coordinate: coordinate,
                                        phoneNumber: trimmedPhone.isEmpty ? nil : trimmedPhone,
                                        websiteURLString: trimmedWebsite.isEmpty ? nil : trimmedWebsite,
                                        openingHours: legacyHours,
                                        scheduleNotes: scheduleNotesText,
                                        publicNotes: trimmedPublicNotes.isEmpty ? nil : trimmedPublicNotes,
                                        schedule: schedule)
        }

        for tag in store.availableCategories {
            let shouldTag = selectedTagIDs.contains(tag.id)
            let isTagged = store.isTagged(saved, with: tag)
            if shouldTag != isTagged {
                store.toggleTag(tag, for: saved)
            }
        }

        onSaved?(saved)
        dismiss()
    }

    private func clearSelection() {
        name = ""
        address = ""
        phoneNumber = ""
        website = ""
        openingHours = ""
        scheduleNotes = ""
        schedule = nil
        publicNotes = ""
        coordinate = nil
        duplicate = nil
        errorMessage = nil
        selectedTagIDs = []
        searchService.clearResults()
    }
}
