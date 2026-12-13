import SwiftUI
import MapKit
import CoreLocation
import UIKit

struct MapScreen: View {
    private enum MapSelection: Identifiable, Hashable {
        case shop(Shop)
        case event(ShopEvent)

        var id: String {
            switch self {
            case .shop(let shop): return "shop-\(shop.id)"
            case .event(let event): return "event-\(event.id)"
            }
        }
    }

    @EnvironmentObject var store: ShopStore
    @EnvironmentObject var location: LocationStore
    @EnvironmentObject var session: UserSession
    @Environment(\.openURL) private var openURL
    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var selection: MapSelection?
    @State private var showingAddShop = false
    @State private var showingAddEvent = false
    @State private var showingEvents = false
    @State private var showingAddChooser = false
    @State private var pendingAdd: AddTarget?
    @State private var showingFilters = false
    @State private var showingTrip = false
    @State private var showingTripGenerator = false
    @State private var showingPhotoFeed = false
    @State private var showingBoards = false
    @State private var showingLists = false
    @State private var showingAccount = false
    @State private var showingQuickFilters = false
    @State private var pendingLocate = false
    @State private var visibleRegion: MKCoordinateRegion?

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                Map(position: $cameraPosition, selection: $selection) {
                    ForEach(store.visibleShops) { shop in
                        Marker(shop.name, systemImage: "bag", coordinate: shop.coordinate)
                            .tint(.brown)
                            .tag(MapSelection.shop(shop))
                    }
                    ForEach(store.activeEvents) { event in
                        Marker(event.title, systemImage: event.kind.icon, coordinate: event.coordinate)
                            .tint(event.isLive ? TTTheme.accent : .orange)
                            .tag(MapSelection.event(event))
                    }
                    UserAnnotation()
                }
                .mapControls {
                    MapCompass()
                }
                .onMapCameraChange(frequency: .onEnd) { context in
                    visibleRegion = context.region
                }
                .ignoresSafeArea(edges: .bottom)

                if location.authorizationStatus == .denied || location.authorizationStatus == .restricted {
                    Text("Enable location access in Settings to find nearby shops.")
                        .font(.caption)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.thinMaterial, in: Capsule())
                        .overlay(Capsule(style: .continuous).strokeBorder(TTTheme.stroke, lineWidth: 1))
                        .padding(.top, 8)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if showingQuickFilters {
                    quickFiltersPanel
                        .padding(.horizontal, 18)
                        .padding(.bottom, 136)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .overlay(alignment: .bottomLeading) {
                filterButton
                    .padding(.leading, 18)
                    .padding(.bottom, 18)
            }
            .overlay(alignment: .bottomTrailing) {
                mapActionButtons
            }
            .overlay(alignment: .bottom) {
                if let region = visibleRegion {
                    Button {
                        if store.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            store.runSearch("thrift")
                        }
                        store.search(around: region.center, label: "this area")
                        Haptics.tap()
                    } label: {
                        Label("Search This Area", systemImage: "magnifyingglass")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .foregroundStyle(TTTheme.ink)
                            .background(.regularMaterial, in: Capsule(style: .continuous))
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(TTTheme.stroke, lineWidth: 1)
                            )
                            .shadow(color: .black.opacity(0.15), radius: 14, y: 6)
                    }
                    .buttonStyle(TTPressableStyle(scale: 0.95))
                    .padding(.bottom, 24)
                }
            }
            .background(TTBackground())
            .toolbarBackground(.hidden, for: .navigationBar)
            .navigationTitle("Map")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $selection) { selection in
                switch selection {
                case .shop(let shop):
                    ShopDetailView(shop: shop)
                        .presentationDetents([.medium, .large])
                case .event(let event):
                    EventDetailView(event: event)
                }
            }
            .sheet(isPresented: $showingAddShop) {
                AddShopView(onSaved: { shop in
                    store.searchText = ""
                    centerCamera(on: shop.coordinate, meters: 800)
                })
            }
            .sheet(isPresented: $showingAddEvent) {
                AddEventView()
            }
            .sheet(isPresented: $showingEvents) {
                EventsView()
            }
            .sheet(isPresented: $showingFilters) {
                FiltersView()
            }
            .sheet(isPresented: $showingTrip) {
                TripView()
            }
            .sheet(isPresented: $showingTripGenerator) {
                TripGeneratorView()
            }
            .sheet(isPresented: $showingPhotoFeed) {
                PhotoFeedView()
            }
            .sheet(isPresented: $showingBoards) {
                BoardsView()
            }
            .sheet(isPresented: $showingLists) {
                ListsView()
            }
            .sheet(isPresented: $showingAccount) {
                if session.isLoggedIn {
                    AccountView()
                } else {
                    LoginView()
                }
            }
            .sheet(isPresented: $showingAddChooser, onDismiss: presentPendingAdd) {
                AddChooserView { pendingAdd = $0 }
            }
            .task {
                store.start()
                store.syncCommunity()
            }
            .onAppear {
                if let center = location.searchCenter {
                    centerCamera(on: center, meters: 12_000)
                } else if let userLocation = location.userLocation {
                    centerCamera(on: userLocation.coordinate, meters: 12_000)
                }
            }
            .onChange(of: location.locationVersion) { _, _ in
                guard let userLocation = location.userLocation else { return }

                if pendingLocate {
                    pendingLocate = false
                    centerCamera(on: userLocation.coordinate, meters: 12_000)
                } else if location.searchCenter == nil {
                    centerCamera(on: userLocation.coordinate, meters: 12_000)
                }
            }
            .onChange(of: location.searchCenterVersion) { _, _ in
                if let center = location.searchCenter {
                    centerCamera(on: center, meters: 12_000)
                } else if let userLocation = location.userLocation {
                    centerCamera(on: userLocation.coordinate, meters: 12_000)
                }
            }
        }
    }

    private var quickFiltersPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Quick filters")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(TTTheme.subtleInk)

                Spacer(minLength: 12)

                Button("All filters") {
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.8)) {
                        showingQuickFilters = false
                    }
                    showingFilters = true
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(TTTheme.accent)
            }
            .padding(.horizontal, 14)

            CustomCategoryChipRow(onOpenFilters: {
                withAnimation(.spring(response: 0.38, dampingFraction: 0.8)) {
                    showingQuickFilters = false
                }
                showingFilters = true
            })
        }
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(TTTheme.stroke, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.14), radius: 18, y: 8)
    }

    private var filterButton: some View {
        Button {
            Haptics.tap()
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                showingQuickFilters.toggle()
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: showingQuickFilters ? "xmark" : "line.3.horizontal.decrease")
                    .font(.caption.weight(.bold))

                if store.activeFilterCount > 0 {
                    Text("\(store.activeFilterCount)")
                        .font(.caption.weight(.bold))
                }
            }
            .foregroundStyle(TTTheme.ink)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(.regularMaterial, in: Capsule(style: .continuous))
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(TTTheme.stroke, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.15), radius: 14, y: 6)
        }
        .buttonStyle(TTPressableStyle(scale: 0.94))
        .accessibilityLabel("Filters")
    }

    private var mapActionButtons: some View {
        VStack(spacing: 10) {
            Button {
                Haptics.tap()
                showingAddChooser = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 54, height: 54)
                    .background(
                        LinearGradient(colors: [TTTheme.accent, TTTheme.accentDeep],
                                       startPoint: .topLeading,
                                       endPoint: .bottomTrailing),
                        in: Circle()
                    )
                    .overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 1))
                    .shadow(color: TTTheme.accent.opacity(0.35), radius: 12, y: 6)
            }
            .buttonStyle(TTPressableStyle(scale: 0.9))
            .accessibilityLabel("Add a shop or pop-up")

            Button {
                Haptics.tap()
                showingEvents = true
            } label: {
                Image(systemName: "calendar")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(TTTheme.accent)
                    .frame(width: 48, height: 48)
                    .background(.regularMaterial, in: Circle())
                    .overlay(Circle().strokeBorder(TTTheme.stroke, lineWidth: 1))
                    .shadow(color: .black.opacity(0.18), radius: 12, y: 5)
            }
            .buttonStyle(TTPressableStyle(scale: 0.9))
            .accessibilityLabel("Browse pop-ups and events")

            Button {
                locateMe()
            } label: {
                Image(systemName: "location.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(TTTheme.accent)
                    .frame(width: 48, height: 48)
                    .background(.regularMaterial, in: Circle())
                    .overlay(Circle().strokeBorder(TTTheme.stroke, lineWidth: 1))
                    .shadow(color: .black.opacity(0.18), radius: 12, y: 5)
            }
            .buttonStyle(TTPressableStyle(scale: 0.9))
            .accessibilityLabel("Locate me")
        }
        .padding(.trailing, 18)
        .padding(.bottom, 18)
    }

    private func presentPendingAdd() {
        guard let target = pendingAdd else { return }
        pendingAdd = nil
        startAdding(target)
    }

    private func startAdding(_ target: AddTarget) {
        Haptics.tap()
        if target == .shop {
            showingAddShop = true
        } else {
            showingAddEvent = true
        }
    }

    private func locateMe() {
        Haptics.tap()

        switch location.authorizationStatus {
        case .denied, .restricted:
            if let url = URL(string: UIApplication.openSettingsURLString) {
                openURL(url)
            }
        case .notDetermined:
            pendingLocate = true
            store.start()
        case .authorizedWhenInUse, .authorizedAlways:
            pendingLocate = true
            store.start()

            if let userLocation = location.userLocation {
                pendingLocate = false
                centerCamera(on: userLocation.coordinate, meters: 12_000)
            }
        @unknown default:
            break
        }
    }

    private func centerCamera(on coordinate: CLLocationCoordinate2D, meters: CLLocationDistance) {
        withAnimation(.easeInOut) {
            cameraPosition = .region(
                MKCoordinateRegion(center: coordinate,
                                   latitudinalMeters: meters,
                                   longitudinalMeters: meters)
            )
        }
    }
}
