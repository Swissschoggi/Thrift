import SwiftUI
import MapKit
import CoreLocation
import UIKit

struct EventsView: View {
    @EnvironmentObject var store: ShopStore
    @EnvironmentObject var session: UserSession
    @Environment(\.dismiss) private var dismiss

    @State private var showingAddEvent = false
    @State private var showingLogin = false
    @State private var selectedEvent: ShopEvent?

    var body: some View {
        NavigationStack {
            ZStack {
                TTBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if !session.isLoggedIn {
                            signInBanner
                        }

                        content
                    }
                    .padding(18)
                    .padding(.bottom, 24)
                }
                .refreshable {
                    store.syncEvents(force: true)
                }
            }
            .navigationTitle("Pop-ups & Events")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        addTapped()
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add event")
                }
            }
            .task {
                store.syncEvents()
                store.pruneExpiredEvents()
            }
            .sheet(isPresented: $showingAddEvent) {
                AddEventView()
            }
            .sheet(isPresented: $showingLogin) {
                LoginView()
            }
            .sheet(item: $selectedEvent) { event in
                EventDetailView(event: event)
            }
        }
    }

    private var signInBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "person.crop.circle.badge.plus")
                .font(.title3)
                .foregroundStyle(TTTheme.accent)

            VStack(alignment: .leading, spacing: 2) {
                Text("Add your own pop-ups")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(TTTheme.ink)
                Text("Sign in to post fleas, sales and one-day events.")
                    .font(.caption)
                    .foregroundStyle(TTTheme.subtleInk)
            }

            Spacer(minLength: 8)

            Button("Sign In") {
                Haptics.tap()
                showingLogin = true
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(TTTheme.accent)
        }
        .padding(12)
        .background(TTTheme.paper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(TTTheme.stroke, lineWidth: 1)
        )
    }

    @ViewBuilder
    private var content: some View {
        if store.isLoadingEvents && store.activeEvents.isEmpty {
            TTLoadingView(message: "Finding pop-ups near you…")
                .frame(height: 260)
        } else if store.activeEvents.isEmpty {
            VStack(spacing: 12) {
                TTEmptyState(icon: "calendar.badge.plus",
                             title: "No pop-ups right now",
                             message: "Know about a flea market, sample sale or one-day pop-up? Add it so other thrifters can find it.") {
                    Button {
                        addTapped()
                    } label: {
                        Label("Add an Event", systemImage: "plus")
                    }
                    .buttonStyle(TTPrimaryButtonStyle())
                }

                if let error = store.eventsError {
                    errorBanner(error)
                }
            }
        } else {
            if let error = store.eventsError {
                errorBanner(error)
            }

            if !store.liveEvents.isEmpty {
                eventSection(title: "Happening now", events: store.liveEvents)
            }
            if !store.upcomingEvents.isEmpty {
                eventSection(title: "Coming up", events: store.upcomingEvents)
            }
        }
    }

    private func eventSection(title: String, events: [ShopEvent]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            TTSectionHeader(title: title,
                            subtitle: "\(events.count) event\(events.count == 1 ? "" : "s")")

            ForEach(events) { event in
                Button {
                    Haptics.tap()
                    selectedEvent = event
                } label: {
                    EventRow(event: event)
                }
                .buttonStyle(TTPressableStyle(scale: 0.98))
                .contextMenu {
                    if event.isOwnedByCurrentUser {
                        Button(role: .destructive) {
                            Task { _ = await store.deleteEvent(event) }
                        } label: {
                            Label("Delete Event", systemImage: "trash")
                        }
                    }
                }
            }
        }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(.footnote)
                .foregroundStyle(TTTheme.ink)
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(Color.orange.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func addTapped() {
        Haptics.tap()
        if session.isLoggedIn {
            showingAddEvent = true
        } else {
            showingLogin = true
        }
    }
}

private struct EventRow: View {
    @EnvironmentObject var store: ShopStore
    let event: ShopEvent

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(TTTheme.accentSoft)
                    .frame(width: 44, height: 44)
                Image(systemName: event.kind.icon)
                    .font(.headline)
                    .foregroundStyle(TTTheme.accent)
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(event.title)
                        .font(.headline)
                        .foregroundStyle(TTTheme.ink)
                        .lineLimit(1)

                    if event.isLive {
                        Text("LIVE")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(0.5)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .foregroundStyle(.white)
                            .background(TTTheme.accent, in: Capsule(style: .continuous))
                    }
                }

                Label(event.dateRangeText, systemImage: "calendar")
                    .font(.caption)
                    .foregroundStyle(TTTheme.subtleInk)

                HStack(spacing: 4) {
                    Image(systemName: "mappin.and.ellipse")
                    Text(event.locationName)
                        .lineLimit(1)
                    if let distance = store.distanceText(for: event) {
                        Text("· \(distance)")
                    }
                }
                .font(.caption)
                .foregroundStyle(TTTheme.subtleInk)

                if let shopName = event.shopName, !shopName.isEmpty {
                    Label(shopName, systemImage: "bag")
                        .font(.caption2)
                        .foregroundStyle(TTTheme.subtleInk)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(TTTheme.paper, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(TTTheme.stroke, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.05), radius: 12, x: 0, y: 6)
    }
}

struct AddEventView: View {
    @EnvironmentObject var store: ShopStore
    @EnvironmentObject var location: LocationStore
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var details = ""
    @State private var kind: ShopEventKind = .popUp
    @State private var startDate = Date().addingTimeInterval(3600)
    @State private var endDate = Date().addingTimeInterval(3600 + 3 * 3600)
    @State private var coordinate: CLLocationCoordinate2D?
    @State private var locationName = ""
    @State private var address = ""
    @State private var linkedShopID: String?
    @State private var showingLocationPicker = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("What") {
                    TextField("Event name", text: $title)

                    Picker("Type", selection: $kind) {
                        ForEach(ShopEventKind.allCases) { kind in
                            Label(kind.title, systemImage: kind.icon).tag(kind)
                        }
                    }

                    TextField("Details (optional)", text: $details, axis: .vertical)
                        .lineLimit(3...6)
                }

                Section("When") {
                    DatePicker("Starts",
                               selection: $startDate,
                               displayedComponents: [.date, .hourAndMinute])

                    DatePicker("Ends",
                               selection: $endDate,
                               in: startDate...,
                               displayedComponents: [.date, .hourAndMinute])
                }

                Section("Where") {
                    Button {
                        Haptics.tap()
                        showingLocationPicker = true
                    } label: {
                        HStack {
                            Label(coordinate == nil ? "Choose on map" : locationLabel,
                                  systemImage: "mappin.and.ellipse")
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if !address.trimmed.isEmpty {
                        Text(address)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Link a shop (optional)") {
                    Picker("Shop", selection: $linkedShopID) {
                        Text("None").tag(nil as String?)
                        ForEach(linkableShops) { shop in
                            Text(shop.name).tag(Optional(shop.id))
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(TTBackground())
            .navigationTitle("New Event")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Post") { save() }
                        .disabled(!canSave)
                }
            }
            .sheet(isPresented: $showingLocationPicker) {
                LocationPickerView(
                    coordinate: $coordinate,
                    address: $address,
                    initialCoordinate: coordinate ?? location.searchCenter ?? location.userLocation?.coordinate,
                    onSelect: { coordinate, label in
                        self.coordinate = coordinate
                        if locationName.trimmed.isEmpty {
                            locationName = label
                        }
                        if address.trimmed.isEmpty {
                            address = label
                        }
                    }
                )
            }
            .screenErrorAlert(message: $errorMessage)
            .onAppear {
                if coordinate == nil {
                    coordinate = location.searchCenter ?? location.userLocation?.coordinate
                }
                if locationName.trimmed.isEmpty {
                    locationName = location.searchCenterLabel ?? ""
                }
            }
            .onChange(of: startDate) { _, newValue in
                if endDate <= newValue {
                    endDate = newValue.addingTimeInterval(3600)
                }
            }
        }
    }

    private var locationLabel: String {
        let trimmed = locationName.trimmed
        return trimmed.isEmpty ? "Pinned location" : trimmed
    }

    private var linkableShops: [Shop] {
        let shops = store.allKnownShops
        let origin = coordinate.map {
            CLLocation(latitude: $0.latitude, longitude: $0.longitude)
        } ?? location.searchCenter.map {
            CLLocation(latitude: $0.latitude, longitude: $0.longitude)
        }

        if let origin {
            return shops
                .sorted { $0.distance(from: origin) < $1.distance(from: origin) }
                .prefix(50)
                .map { $0 }
        }

        return shops
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            .prefix(50)
            .map { $0 }
    }

    private var canSave: Bool {
        !title.trimmed.isEmpty
            && coordinate != nil
            && endDate > startDate
            && endDate > Date()
            && !isSaving
    }

    private func save() {
        guard let coordinate else {
            errorMessage = "Choose a location on the map first."
            return
        }

        let linkedShop = linkedShopID.flatMap { id in
            store.allKnownShops.first { $0.id == id }
        }

        isSaving = true

        Task {
            let saved = await store.addEvent(
                title: title,
                details: details,
                kind: kind,
                coordinate: coordinate,
                locationName: locationName,
                address: address,
                startDate: startDate,
                endDate: endDate,
                shop: linkedShop
            )

            await MainActor.run {
                isSaving = false
                if saved {
                    dismiss()
                } else {
                    errorMessage = store.eventsError ?? "Couldn't save that event."
                }
            }
        }
    }
}

struct EventDetailView: View {
    @EnvironmentObject var store: ShopStore
    @Environment(\.dismiss) private var dismiss

    let event: ShopEvent

    @State private var showingDeleteConfirmation = false
    @State private var showingLinkedShop = false
    @State private var errorMessage: String?

    private var linkedShop: Shop? {
        guard let shopID = event.shopID else { return nil }
        return store.allKnownShops.first { $0.id == shopID }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                TTBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        mapCard
                        header
                        detailsCard

                        if event.isOwnedByCurrentUser {
                            Button(role: .destructive) {
                                showingDeleteConfirmation = true
                            } label: {
                                Label("Delete Event", systemImage: "trash")
                            }
                            .buttonStyle(TTSecondaryButtonStyle())
                        }
                    }
                    .padding(18)
                    .padding(.bottom, 24)
                }
            }
            .navigationTitle("Event")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog("Delete this event?",
                                isPresented: $showingDeleteConfirmation,
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive) { delete() }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("It will disappear for everyone and can't be recovered.")
            }
            .sheet(isPresented: $showingLinkedShop) {
                if let linkedShop {
                    ShopDetailView(shop: linkedShop)
                }
            }
            .screenErrorAlert(message: $errorMessage)
            .onAppear {
                store.pruneExpiredEvents()
            }
        }
    }

    private var mapCard: some View {
        Map(initialPosition: .region(
            MKCoordinateRegion(center: event.coordinate,
                               latitudinalMeters: 900,
                               longitudinalMeters: 900)
        )) {
            Marker(event.title, systemImage: event.kind.icon, coordinate: event.coordinate)
                .tint(TTTheme.accent)
        }
        .mapControls {
            MapCompass()
        }
        .frame(height: 190)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(TTTheme.stroke, lineWidth: 1)
        )
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Label(event.kind.title, systemImage: event.kind.icon)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(TTTheme.accent)

                if event.isLive {
                    Text("LIVE")
                        .font(.system(size: 9, weight: .bold))
                        .tracking(0.5)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .foregroundStyle(.white)
                        .background(TTTheme.accent, in: Capsule(style: .continuous))
                }
            }

            Text(event.title)
                .font(.title2.bold())
                .foregroundStyle(TTTheme.ink)

            Label(event.dateRangeText, systemImage: "calendar")
                .font(.subheadline)
                .foregroundStyle(TTTheme.subtleInk)

            Label(event.locationName, systemImage: "mappin.and.ellipse")
                .font(.subheadline)
                .foregroundStyle(TTTheme.subtleInk)

            if let address = event.address, !address.isEmpty {
                Text(address)
                    .font(.footnote)
                    .foregroundStyle(TTTheme.subtleInk)
            }
        }
    }

    private var detailsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let details = event.details, !details.isEmpty {
                Text(details)
                    .font(.body)
                    .foregroundStyle(TTTheme.ink)
            }

            if let shop = linkedShop {
                Button {
                    Haptics.tap()
                    showingLinkedShop = true
                } label: {
                    Label("At \(shop.name)", systemImage: "bag")
                }
                .buttonStyle(TTSecondaryButtonStyle())
            }

            Button {
                openInMaps()
            } label: {
                Label("Open in Maps", systemImage: "map")
            }
            .buttonStyle(TTSecondaryButtonStyle())
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(TTTheme.paper, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(TTTheme.stroke, lineWidth: 1)
        )
    }

    private func openInMaps() {
        let placemark = MKPlacemark(coordinate: event.coordinate)
        let item = MKMapItem(placemark: placemark)
        item.name = event.title
        _ = item.openInMaps()
        Haptics.tap()
    }

    private func delete() {
        Task {
            let deleted = await store.deleteEvent(event)
            await MainActor.run {
                if deleted {
                    dismiss()
                } else {
                    errorMessage = store.eventsError ?? "Couldn't delete that event."
                }
            }
        }
    }
}

private extension View {
    func screenErrorAlert(message: Binding<String?>) -> some View {
        alert("Something went wrong",
              isPresented: Binding(
                get: { message.wrappedValue != nil },
                set: { if !$0 { message.wrappedValue = nil } }
              )) {
            Button("OK", role: .cancel) {
                message.wrappedValue = nil
            }
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}
