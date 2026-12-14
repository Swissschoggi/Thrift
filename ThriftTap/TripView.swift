import SwiftUI
import MapKit
import CoreLocation
import Foundation

struct TripView: View {
    @EnvironmentObject var store: ShopStore
    @EnvironmentObject var trips: TripStore
    @Environment(\.dismiss) private var dismiss

    var isTab = false

    private enum TravelMode: String, CaseIterable, Identifiable {
        case walking = "Walk"
        case driving = "Drive"
        case transit = "Transit"

        var id: String { rawValue }

        var mapsMode: String {
            switch self {
            case .walking: return MKLaunchOptionsDirectionsModeWalking
            case .driving: return MKLaunchOptionsDirectionsModeDriving
            case .transit: return MKLaunchOptionsDirectionsModeTransit
            }
        }

        var metersPerSecond: Double {
            switch self {
            case .walking: return 1.35
            case .driving: return 8.0
            case .transit: return 5.0
            }
        }

        var directionsTransportType: MKDirectionsTransportType {
            switch self {
            case .walking: return .walking
            case .driving: return .automobile
            case .transit: return .transit
            }
        }
    }

    private enum TripRouteError: LocalizedError {
        case noRoute

        var errorDescription: String? {
            "No route found for this trip."
        }
    }

    @State private var showingMapError = false
    @State private var showingGenerator = false
    @State private var travelMode: TravelMode = .driving
    @State private var routeDistance: CLLocationDistance?
    @State private var routeTravelTime: TimeInterval?
    @State private var isEstimatingRoute = false
    @State private var routeEstimateError: String?
    @State private var showingClearConfirmation = false
    @State private var showingAddStop = false
    @State private var optimizationNotice: String?
    @State private var selectedShop: Shop?
    @State private var mapPosition: MapCameraPosition = .automatic

    init(isTab: Bool = false) {
        self.isTab = isTab
    }

    var body: some View {
        NavigationStack {
            Group {
                if store.tripShops.isEmpty {
                    TTEmptyState(icon: "map",
                                 title: "No stops yet",
                                 message: "Add shops from any shop's detail screen, or let Thrift build a route for what you want to shop.") {
                        VStack(spacing: 8) {
                            Button {
                                showingGenerator = true
                            } label: {
                                Label("Generate a Trip", systemImage: "wand.and.stars")
                            }
                            .buttonStyle(TTPrimaryButtonStyle())

                            if !store.savedShops.isEmpty {
                                Button {
                                    store.addSavedShopsToTrip()
                                } label: {
                                    Label("Add Saved Shops", systemImage: "heart")
                                }
                                .buttonStyle(TTSecondaryButtonStyle())
                            }
                        }
                        .padding(.top, 4)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(spacing: 0) {
                        tripSummary
                        tripMap
                        List {
                            ForEach(store.tripShops) { shop in
                                Button {
                                    selectedShop = shop
                                } label: {
                                    tripStopRow(shop)
                                }
                                .buttonStyle(.plain)
                                .listRowBackground(TTTheme.paper)
                            }
                            .onMove(perform: store.moveTrip)
                            .onDelete(perform: delete)
                        }
                        .scrollContentBackground(.hidden)
                    }
                }
            }
            .background(TTBackground())
            .toolbarBackground(.hidden, for: .navigationBar)
            .navigationTitle(isTab ? "Trips" : "My Trip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !isTab {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { dismiss() }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    EditButton()
                        .disabled(store.tripShops.isEmpty)
                }
            }
            .alert("Couldn't open Maps", isPresented: $showingMapError) {
                Button("OK", role: .cancel) { }
            }
            .sheet(isPresented: $showingGenerator) {
                TripGeneratorView()
            }
            .sheet(isPresented: $showingAddStop) {
                AddTripStopView()
                    .environmentObject(store)
            }
            .sheet(item: $selectedShop) { shop in
                ShopDetailView(shop: shop)
            }
            .task(id: routeKey) {
                await estimateRoute()
            }
            .confirmationDialog("Clear this trip?",
                                isPresented: $showingClearConfirmation,
                                titleVisibility: .visible) {
                Button("Clear Trip", role: .destructive) {
                    store.clearTrip()
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("This removes every stop from the current trip.")
            }
        }
    }

    private var routeKey: String {
        "\(trips.tripShopIDs.joined(separator: "|"))|\(travelMode.rawValue)"
    }

    @MainActor
    private func estimateRoute() async {
        let stops = store.tripShops
        guard !stops.isEmpty else {
            routeDistance = nil
            routeTravelTime = nil
            routeEstimateError = nil
            isEstimatingRoute = false
            return
        }

        isEstimatingRoute = true
        defer { isEstimatingRoute = false }

        var totalDistance: CLLocationDistance = 0
        var totalTime: TimeInterval = 0
        var previous = store.searchOrigin
            ?? CLLocation(latitude: stops[0].latitude, longitude: stops[0].longitude)

        do {
            for shop in stops {
                let response = try await directions(from: previous.coordinate,
                                                    to: shop.coordinate)
                guard let route = response.routes.first else {
                    throw TripRouteError.noRoute
                }
                totalDistance += route.distance
                totalTime += route.expectedTravelTime
                previous = CLLocation(latitude: shop.latitude, longitude: shop.longitude)
            }

            routeDistance = totalDistance
            routeTravelTime = totalTime
            routeEstimateError = nil
        } catch {
            routeDistance = nil
            routeTravelTime = nil
            routeEstimateError = error.localizedDescription
        }
    }

    private func directions(from source: CLLocationCoordinate2D,
                            to destination: CLLocationCoordinate2D) async throws -> MKDirections.Response {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: source))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: destination))
        request.transportType = travelMode.directionsTransportType

        return try await withCheckedThrowingContinuation { continuation in
            MKDirections(request: request).calculate { response, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let response {
                    continuation.resume(returning: response)
                } else {
                    continuation.resume(throwing: TripRouteError.noRoute)
                }
            }
        }
    }

    private var tripSummary: some View {
        let stops = store.tripShops
        let distance = routeDistance ?? totalDistance
        let formatter = MKDistanceFormatter()
        formatter.unitStyle = .abbreviated
        let distanceText = formatter.string(fromDistance: distance)
        let minutes = routeTravelTime.map { max(1, Int($0 / 60)) }
            ?? max(1, Int((distance / travelMode.metersPerSecond) / 60))

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(stops.count) stop\(stops.count == 1 ? "" : "s")")
                        .font(.headline)
                        .foregroundStyle(TTTheme.ink)
                    Text(isEstimatingRoute
                         ? "Calculating route…"
                         : "\(distanceText) · about \(minutes) min by \(travelMode.rawValue.lowercased())")
                        .font(.caption)
                        .foregroundStyle(TTTheme.subtleInk)

                    if let routeEstimateError, !isEstimatingRoute {
                        Text("Using an estimate: \(routeEstimateError)")
                            .font(.caption2)
                            .foregroundStyle(TTTheme.subtleInk)
                    }

                    if let optimizationNotice {
                        Text(optimizationNotice)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(TTTheme.accent)
                    }
                }
                Spacer()
                Button {
                    showingAddStop = true
                } label: {
                    Image(systemName: "plus.circle")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(TTTheme.accent)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add stop")

                Button {
                    optimizeRoute()
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(TTTheme.accent)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Optimize stop order")
            }

            TTSegmentedControl(items: TravelMode.allCases,
                               selection: $travelMode,
                               title: { $0.rawValue })

            HStack(spacing: 8) {
                Button {
                    showingGenerator = true
                } label: {
                    Label("Generate", systemImage: "wand.and.stars")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(TTSecondaryButtonStyle())

                ShareLink(item: shareText) {
                    Label("Share", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(TTSecondaryButtonStyle())

                Button {
                    openInMaps()
                } label: {
                    Label("Maps", systemImage: "map")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(TTSecondaryButtonStyle())
            }

            HStack(spacing: 8) {
                Button {
                    store.addSavedShopsToTrip()
                } label: {
                    Label("Add Saved", systemImage: "heart")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(TTSecondaryButtonStyle())
                .disabled(store.savedShops.isEmpty)

                Button(role: .destructive) {
                    showingClearConfirmation = true
                } label: {
                    Label("Clear", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(TTSecondaryButtonStyle())
                .foregroundStyle(.red)
            }
        }
        .padding(16)
        .background(TTTheme.paper)
        .overlay(alignment: .bottom) {
            Rectangle().fill(TTTheme.stroke).frame(height: 1)
        }
    }

    private var tripMap: some View {
        Map(position: $mapPosition) {
            if tripCoordinates.count > 1 {
                MapPolyline(coordinates: tripCoordinates)
                    .stroke(TTTheme.accent.opacity(0.8),
                            style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            }

            ForEach(Array(store.tripShops.enumerated()), id: \.element.id) { index, shop in
                Annotation(shop.name, coordinate: shop.coordinate, anchor: .bottom) {
                    ZStack {
                        Circle()
                            .fill(TTTheme.accent)
                            .frame(width: 30, height: 30)
                            .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
                        Text("\(index + 1)")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                    }
                }
            }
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
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .onAppear(perform: updateMapCamera)
        .onChange(of: trips.tripShopIDs) { _, _ in
            updateMapCamera()
        }
    }

    private var tripCoordinates: [CLLocationCoordinate2D] {
        store.tripShops.map(\.coordinate)
    }

    private func updateMapCamera() {
        let coordinates = tripCoordinates
        guard !coordinates.isEmpty else {
            mapPosition = .automatic
            return
        }

        var rect = MKMapRect.null
        for coordinate in coordinates {
            let point = MKMapPoint(coordinate)
            rect = rect.union(MKMapRect(x: point.x, y: point.y, width: 0, height: 0))
        }

        let padding = max(rect.width, rect.height) * 0.25 + 1_000
        mapPosition = .rect(rect.insetBy(dx: -padding, dy: -padding))
    }

    private func tripStopRow(_ shop: Shop) -> some View {
        let status = openStatus(for: shop)
        let category = store.categories(for: shop).first?.name

        return HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(shop.name)
                    .font(.headline)
                    .foregroundStyle(TTTheme.ink)
                if !shop.address.isEmpty {
                    Text(shop.address)
                        .font(.subheadline)
                        .foregroundStyle(TTTheme.subtleInk)
                        .lineLimit(2)
                }
                HStack(spacing: 8) {
                    Text(store.distanceText(for: shop))
                    Text("·")
                    Text(status.text)
                        .foregroundStyle(status.color)
                    if let category {
                        Text("·")
                        Text(category)
                    }
                }
                .font(.caption)
                .foregroundStyle(TTTheme.subtleInk)
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(TTTheme.subtleInk)
                .padding(.top, 3)
        }
        .contentShape(Rectangle())
    }

    private func openStatus(for shop: Shop) -> (text: String, color: Color) {
        guard let schedule = shop.schedule, schedule.hasContent else {
            return ("Hours unknown", TTTheme.subtleInk)
        }
        return schedule.isOpen()
            ? ("Open now", .green)
            : ("Closed now", .red)
    }

    private func optimizeRoute() {
        let origin = store.searchOrigin?.coordinate
        let before = TripRouteOptimizer.distance(store.tripShops, startingAt: origin)
        let changed = store.optimizeTripOrder()
        let after = TripRouteOptimizer.distance(store.tripShops, startingAt: origin)

        guard changed else {
            Haptics.tap()
            optimizationNotice = "Stops are already in the shortest order."
            return
        }

        let saved = max(0, before - after)
        if saved >= 1 {
            let formatter = MKDistanceFormatter()
            formatter.unitStyle = .abbreviated
            optimizationNotice = "Route optimized — saved \(formatter.string(fromDistance: saved))."
        } else {
            optimizationNotice = "Route optimized."
        }
    }

    private var totalDistance: CLLocationDistance {
        let stops = store.tripShops
        guard let first = stops.first else { return 0 }

        var total: CLLocationDistance = 0
        var previous = store.searchOrigin
            ?? CLLocation(latitude: first.latitude, longitude: first.longitude)

        for shop in stops {
            let current = CLLocation(latitude: shop.latitude, longitude: shop.longitude)
            total += previous.distance(from: current)
            previous = current
        }

        return total
    }

    private var shareText: String {
        let lines = store.tripShops.enumerated().map { index, shop in
            "\(index + 1). \(shop.name) — \(shop.address)"
        }
        return "Thrift trip:\n" + lines.joined(separator: "\n")
    }

    private func delete(at offsets: IndexSet) {
        let shops = store.tripShops
        for index in offsets {
            guard shops.indices.contains(index) else { continue }
            store.removeFromTrip(shops[index])
        }
    }

    private func openInMaps() {
        let items = store.tripShops.map { shop -> MKMapItem in
            let item = MKMapItem(placemark: MKPlacemark(coordinate: shop.coordinate))
            item.name = shop.name
            return item
        }
        guard !items.isEmpty else { return }
        let opened = MKMapItem.openMaps(with: items, launchOptions: [
            MKLaunchOptionsDirectionsModeKey: travelMode.mapsMode
        ])
        if !opened {
            showingMapError = true
        }
    }
}


private struct AddTripStopView: View {
    @EnvironmentObject private var store: ShopStore
    @EnvironmentObject private var trips: TripStore
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""

    private var suggestions: [Shop] {
        let existing = Set(trips.tripShopIDs)
        let origin = store.tripShops.first?.coordinate ?? store.searchOrigin?.coordinate
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)

        return store.selectableShops
            .filter { shop in
                guard !existing.contains(shop.id) else { return false }
                guard !trimmed.isEmpty else { return true }
                return shop.name.localizedCaseInsensitiveContains(trimmed)
                    || shop.address.localizedCaseInsensitiveContains(trimmed)
            }
            .sorted { lhs, rhs in
                guard let origin else {
                    return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
                }
                return lhs.distance(from: CLLocation(latitude: origin.latitude,
                                                     longitude: origin.longitude))
                    < rhs.distance(from: CLLocation(latitude: origin.latitude,
                                                    longitude: origin.longitude))
            }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    TTSearchField(placeholder: "Search shops", text: $query)
                        .padding(.bottom, 4)

                    if suggestions.isEmpty {
                        TTEmptyState(icon: "mappin.slash",
                                     title: "No other shops nearby",
                                     message: "Search for more shops on the map first, then add them here.")
                            .padding(.top, 12)
                    } else {
                        ForEach(suggestions) { shop in
                            TTCard {
                                HStack(alignment: .top, spacing: 12) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(shop.name)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(TTTheme.ink)
                                        if !shop.address.isEmpty {
                                            Text(shop.address)
                                                .font(.caption)
                                                .foregroundStyle(TTTheme.subtleInk)
                                                .lineLimit(2)
                                        }
                                        Text(store.distanceText(for: shop))
                                            .font(.caption2)
                                            .foregroundStyle(TTTheme.subtleInk)
                                    }

                                    Spacer()

                                    TTPill("Add", systemImage: "plus") {
                                        store.toggleTrip(shop)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(18)
            }
            .background(TTBackground())
            .navigationTitle("Add a Stop")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
