import SwiftUI
import MapKit
import CoreLocation

struct MapScreen: View {
    @EnvironmentObject var store: ShopStore
    @EnvironmentObject var session: UserSession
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
                    MapUserLocationButton()
                    MapCompass()
                }
                .onMapCameraChange(frequency: .onEnd) { context in
                    visibleRegion = context.region
                }
                .ignoresSafeArea(edges: .bottom)

                VStack(spacing: 6) {
                    CustomCategoryChipRow(onOpenFilters: { showingFilters = true })
                    if store.authorizationStatus == .denied || store.authorizationStatus == .restricted {
                        Text("Enable location access in Settings to find nearby shops.")
                            .font(.caption)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(.thinMaterial, in: Capsule())
                    }
                }
                .padding(8)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(TTTheme.stroke, lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.12), radius: 16, y: 8)
                .padding(.horizontal)
                // Leave room for MapKit's top-trailing locate/compass controls.
                .padding(.top, 56)
            }
            .overlay(alignment: .bottomTrailing) {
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
                        .scaleEffect(1)
                }
                .buttonStyle(TTPressableStyle(scale: 0.9))
                .padding(20)
                .accessibilityLabel("Add shop")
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
                guard store.searchCenter == nil, let location = store.userLocation else { return }
                centerCamera(on: location.coordinate, meters: 12_000)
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
