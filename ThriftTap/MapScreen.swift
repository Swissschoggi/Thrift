import SwiftUI
import MapKit
import CoreLocation

struct MapScreen: View {
    @EnvironmentObject var store: ShopStore
    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var selectedShop: Shop?
    @State private var showingAddShop = false
    @State private var showingFilters = false
    @State private var showingTrip = false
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
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.horizontal)
                .padding(.top, 8)
            }
            .overlay(alignment: .bottomTrailing) {
                Button {
                    showingAddShop = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 54, height: 54)
                        .background(.brown, in: Circle())
                        .shadow(radius: 6, y: 2)
                }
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
                            .background(.ultraThinMaterial, in: Capsule())
                            .overlay(
                                Capsule().strokeBorder(.separator.opacity(0.4))
                            )
                    }
                    .padding(.bottom, 24)
                }
            }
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
