import SwiftUI
import MapKit
import CoreLocation
import UIKit

struct MapScreen: View {
    @EnvironmentObject var store: ShopStore
    @EnvironmentObject var session: UserSession
    @Environment(\.openURL) private var openURL
    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var selectedShop: Shop?
    @State private var showingAddShop = false
    @State private var showingFilters = false
    @State private var showingTrip = false
    @State private var showingTripGenerator = false
    @State private var showingPhotoFeed = false
    @State private var showingBoards = false
    @State private var showingLists = false
    @State private var showingLogin = false
    @State private var showingAccount = false
    @State private var showingQuickFilters = false
    @State private var pendingLocate = false
    @State private var visibleRegion: MKCoordinateRegion?

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                Map(position: $cameraPosition, selection: $selectedShop) {
                    ForEach(store.visibleShops) { shop in
                        Marker(shop.name, systemImage: "bag", coordinate: shop.coordinate)
                            .tint(.brown)
                            .tag(shop)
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

                if store.authorizationStatus == .denied || store.authorizationStatus == .restricted {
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
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            showingFilters = true
                        } label: {
                            Label(store.activeFilterCount > 0 ? "Filters (\(store.activeFilterCount))" : "Filters",
                                  systemImage: "line.3.horizontal.decrease.circle")
                        }
                        Button {
                            showingTrip = true
                        } label: {
                            Label(store.tripShopIDs.isEmpty ? "My Trip" : "My Trip (\(store.tripShopIDs.count))",
                                  systemImage: "map")
                        }
                        Button {
                            showingTripGenerator = true
                        } label: {
                            Label("Generate a Trip", systemImage: "wand.and.stars")
                        }
                        Button {
                            showingPhotoFeed = true
                        } label: {
                            Label("Photo Feed", systemImage: "photo.on.rectangle.angled")
                        }
                        Button {
                            showingBoards = true
                        } label: {
                            Label("Boards", systemImage: "rectangle.stack")
                        }
                        Button {
                            showingLists = true
                        } label: {
                            Label("Wishlist & Lists", systemImage: "checklist")
                        }
                        Button {
                            showingAccount = true
                        } label: {
                            Label(session.isLoggedIn ? "Account" : "Sign In",
                                  systemImage: "person.crop.circle")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .sheet(item: $selectedShop) { shop in
                ShopDetailView(shop: shop)
                    .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showingAddShop) {
                AddShopView(onSaved: { shop in
                    store.searchText = ""
                    centerCamera(on: shop.coordinate, meters: 800)
                })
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
            .sheet(isPresented: $showingLogin) {
                LoginView()
            }
            .sheet(isPresented: $showingAccount) {
                if session.isLoggedIn {
                    AccountView()
                } else {
                    LoginView()
                }
            }
            .task {
                store.start()
                store.syncCommunity()
            }
            .onAppear {
                if let center = store.searchCenter {
                    centerCamera(on: center, meters: 12_000)
                } else if let location = store.userLocation {
                    centerCamera(on: location.coordinate, meters: 12_000)
                }
            }
            .onChange(of: store.locationVersion) { _, _ in
                guard let location = store.userLocation else { return }

                if pendingLocate {
                    pendingLocate = false
                    centerCamera(on: location.coordinate, meters: 12_000)
                } else if store.searchCenter == nil {
                    centerCamera(on: location.coordinate, meters: 12_000)
                }
            }
            .onChange(of: store.searchCenterVersion) { _, _ in
                if let center = store.searchCenter {
                    centerCamera(on: center, meters: 12_000)
                } else if let location = store.userLocation {
                    centerCamera(on: location.coordinate, meters: 12_000)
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
                if session.isLoggedIn {
                    showingAddShop = true
                } else {
                    showingLogin = true
                }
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
            .accessibilityLabel("Add shop")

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

    private func locateMe() {
        Haptics.tap()

        switch store.authorizationStatus {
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

            if let location = store.userLocation {
                pendingLocate = false
                centerCamera(on: location.coordinate, meters: 12_000)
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
