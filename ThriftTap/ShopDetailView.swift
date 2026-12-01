import SwiftUI
import MapKit
import UIKit

struct ShopDetailView: View {
    @EnvironmentObject var store: ShopStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let shop: Shop

    @State private var showingEdit = false
    @State private var showingDeleteConfirmation = false
    @State private var showingCheckIn = false
    @State private var checkInNote = ""

    private var current: Shop {
        store.shop(withID: shop.id) ?? shop
    }

    private var shopVisits: [Visit] {
        store.visits(for: current)
    }

    private var distanceText: String {
        store.distanceText(for: current)
    }

    private var phoneURL: URL? {
        guard let phone = current.phoneNumber else { return nil }
        let digits = phone.filter { $0.isNumber || $0 == "+" }
        guard !digits.isEmpty else { return nil }
        return URL(string: "tel://\(digits)")
    }

    private var websiteURL: URL? {
        guard let raw = current.websiteURLString else { return nil }
        return URL(string: raw)
    }

    private var websiteHost: String? {
        guard let url = websiteURL, let host = url.host else { return nil }
        return host.replacingOccurrences(of: "www.", with: "")
    }

    private var noteBinding: Binding<String> {
        Binding(
            get: { store.note(for: current) },
            set: { store.setNote($0, for: current) }
        )
    }

    private var shareText: String {
        let query = current.name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? current.name
        let maps = "https://maps.apple.com/?ll=\(current.latitude),\(current.longitude)&q=\(query)"
        var lines = [current.name]
        if !current.address.isEmpty {
            lines.append(current.address)
        }
        lines.append(maps)
        return lines.joined(separator: "\n")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    mapPreview
                    Divider()
                    info
                    Divider()
                    categories
                    Divider()
                    ratingSection
                    Divider()
                    amenitiesSection
                    Divider()
                    priceTierSection
                    Divider()
                    notes
                    Divider()
                    visitsSection
                    Divider()
                    actions
                }
                .padding()
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showingEdit) {
                AddShopView(shopToEdit: current)
            }
            .alert("Check In", isPresented: $showingCheckIn) {
                TextField("Note (optional)", text: $checkInNote)
                Button("Check In") {
                    store.checkIn(current, note: checkInNote)
                    checkInNote = ""
                }
                Button("Cancel", role: .cancel) { checkInNote = "" }
            } message: {
                Text("Log a visit to \(current.name).")
            }
            .confirmationDialog("Remove this shop?",
                                isPresented: $showingDeleteConfirmation,
                                titleVisibility: .visible) {
                Button("Remove Shop", role: .destructive) {
                    store.deleteCustomShop(current)
                    dismiss()
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("This removes \(current.name) from the shops you added.")
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(current.name)
                .font(.title2.bold())
            HStack(spacing: 10) {
                if !distanceText.isEmpty {
                    Text(distanceText)
                }
                if !shopVisits.isEmpty {
                    Label("\(shopVisits.count) visit\(shopVisits.count == 1 ? "" : "s")",
                          systemImage: "checkmark.seal")
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
    }

    private var mapPreview: some View {
        Map(initialPosition: .region(MKCoordinateRegion(
            center: current.coordinate,
            latitudinalMeters: 900,
            longitudinalMeters: 900
        ))) {
            Marker(current.name, coordinate: current.coordinate)
                .tint(.brown)
        }
        .frame(height: 150)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(alignment: .bottomTrailing) {
            Button {
                openDirections(mode: MKLaunchOptionsDirectionsModeDriving)
            } label: {
                Label("Directions", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.thinMaterial, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(8)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(.separator.opacity(0.4))
                .allowsHitTesting(false)
        )
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !current.address.isEmpty {
                Label(current.address, systemImage: "mappin.and.ellipse")
            }
            if let phone = current.phoneNumber, !phone.isEmpty {
                Label(phone, systemImage: "phone")
            }
            if let host = websiteHost {
                Label(host, systemImage: "globe")
            }
            if let last = shopVisits.first {
                Label("Last visit \(last.date.formatted(date: .abbreviated, time: .shortened))",
                      systemImage: "clock")
            }
            if store.isCustomShop(current) {
                Label("Added by you", systemImage: "person.crop.circle")
                    .foregroundStyle(.brown)
            }
            if store.isExternalShop(current) {
                Label("Indexed from OpenStreetMap", systemImage: "globe")
                    .foregroundStyle(.brown)
            }
        }
        .font(.subheadline)
    }

    private var categories: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Categories")
                .font(.headline)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(store.availableCategories) { category in
                        let selected = store.isTagged(current, with: category)
                        Button {
                            store.toggleTag(category, for: current)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                Text(category.name)
                            }
                            .font(.subheadline)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(selected ? Color.brown.opacity(0.18) : Color.secondary.opacity(0.1),
                                        in: Capsule())
                            .foregroundStyle(selected ? Color.brown : Color.primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var ratingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Your Rating")
                    .font(.headline)
                Spacer()
                if let rating = store.rating(for: current) {
                    Text("\(rating)/5")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 10) {
                ForEach(1...5, id: \.self) { value in
                    Button {
                        let currentRating = store.rating(for: current) ?? 0
                        store.setRating(currentRating == value ? 0 : value, for: current)
                    } label: {
                        Image(systemName: value <= (store.rating(for: current) ?? 0) ? "star.fill" : "star")
                            .font(.title2)
                            .foregroundStyle(.brown)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(value) star\(value == 1 ? "" : "s")")
                }
            }
        }
    }

    private var amenitiesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Amenities")
                .font(.headline)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ShopAmenity.presets) { amenity in
                        let selected = store.hasAmenity(amenity, for: current)
                        Button {
                            store.toggleAmenity(amenity, for: current)
                        } label: {
                            Label(amenity.name, systemImage: amenity.icon)
                                .font(.subheadline)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(selected ? Color.brown.opacity(0.18) : Color.secondary.opacity(0.1),
                                            in: Capsule())
                                .foregroundStyle(selected ? Color.brown : Color.primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var priceTierSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Price Range")
                .font(.headline)

            HStack(spacing: 8) {
                ForEach(ShopPriceTier.allCases) { tier in
                    let selected = store.priceTier(for: current) == tier
                    Button {
                        store.setPriceTier(selected ? nil : tier, for: current)
                    } label: {
                        HStack(spacing: 5) {
                            Text(tier.symbol)
                                .fontWeight(.bold)
                            Text(tier.rawValue)
                        }
                        .font(.subheadline)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(selected ? Color.brown.opacity(0.18) : Color.secondary.opacity(0.1),
                                    in: Capsule())
                        .foregroundStyle(selected ? Color.brown : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("My Notes")
                .font(.headline)

            ZStack(alignment: .topLeading) {
                TextEditor(text: noteBinding)
                    .frame(minHeight: 90)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .background(Color.secondary.opacity(0.08),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                if store.note(for: current).isEmpty {
                    Text("Add a note for your next visit…")
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 16)
                        .allowsHitTesting(false)
                }
            }
        }
    }

    private var visitsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Visits")
                    .font(.headline)
                Spacer()
                if !shopVisits.isEmpty {
                    Text("\(shopVisits.count)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            if shopVisits.isEmpty {
                Text("No visits yet. Check in when you stop by.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(shopVisits.prefix(3))) { visit in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "mappin.circle.fill")
                            .foregroundStyle(.brown)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(visit.date.formatted(date: .abbreviated, time: .shortened))
                                .font(.subheadline)
                            if let note = visit.note, !note.isEmpty {
                                Text(note)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                    }
                }
            }
        }
    }

    private var actions: some View {
        VStack(spacing: 12) {
            Menu {
                Button {
                    openDirections(mode: MKLaunchOptionsDirectionsModeWalking)
                } label: {
                    Label("Walking", systemImage: "figure.walk")
                }
                Button {
                    openDirections(mode: MKLaunchOptionsDirectionsModeDriving)
                } label: {
                    Label("Driving", systemImage: "car")
                }
                Button {
                    openDirections(mode: MKLaunchOptionsDirectionsModeTransit)
                } label: {
                    Label("Transit", systemImage: "bus")
                }
            } label: {
                Label("Directions", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.brown)

            HStack(spacing: 10) {
                Button {
                    store.toggleSaved(current)
                } label: {
                    Label(store.isSaved(current) ? "Saved" : "Save",
                          systemImage: store.isSaved(current) ? "heart.fill" : "heart")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                Button {
                    checkInNote = ""
                    showingCheckIn = true
                } label: {
                    Label(store.isCheckedIn(current) ? "Check In Again" : "Check In",
                          systemImage: "mappin.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }

            HStack(spacing: 10) {
                if let phoneURL {
                    Button {
                        openURL(phoneURL)
                    } label: {
                        Label("Call", systemImage: "phone.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }

                if let websiteURL {
                    Link(destination: websiteURL) {
                        Label("Website", systemImage: "safari")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }

                if !current.address.isEmpty {
                    Button {
                        UIPasteboard.general.string = current.address
                        Haptics.tap()
                    } label: {
                        Label("Copy", systemImage: "doc.on.doc")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }

            HStack(spacing: 10) {
                Button {
                    store.toggleTrip(current)
                } label: {
                    Label(store.isInTrip(current) ? "In Trip" : "Add to Trip",
                          systemImage: store.isInTrip(current) ? "checkmark.circle.fill" : "map")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                ShareLink(item: shareText) {
                    Label("Share", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }

            if store.isCustomShop(current) {
                HStack(spacing: 10) {
                    Button {
                        showingEdit = true
                    } label: {
                        Label("Edit", systemImage: "pencil")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button(role: .destructive) {
                        showingDeleteConfirmation = true
                    } label: {
                        Label("Remove", systemImage: "trash")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    private func openDirections(mode: String) {
        let placemark = MKPlacemark(coordinate: current.coordinate)
        let item = MKMapItem(placemark: placemark)
        item.name = current.name
        _ = item.openInMaps(launchOptions: [
            MKLaunchOptionsDirectionsModeKey: mode
        ])
    }
}
