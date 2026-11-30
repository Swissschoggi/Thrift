import SwiftUI
import MapKit

struct MapScreen: View {
    @EnvironmentObject var store: ShopStore
    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var selectedShop: Shop?
    @State private var showingAddShop = false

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
                .ignoresSafeArea(edges: .bottom)

                VStack(spacing: 6) {
                    CategoryChipRow(selected: $store.selectedCategory)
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
            .navigationTitle("Map")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $selectedShop) { shop in
                ShopDetailView(shop: shop)
                    .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showingAddShop) {
                AddShopView(onSaved: { shop in
                    store.searchText = ""
                    withAnimation(.easeInOut) {
                        cameraPosition = .region(
                            MKCoordinateRegion(center: shop.coordinate,
                                               latitudinalMeters: 800,
                                               longitudinalMeters: 800)
                        )
                    }
                })
            }
            .task { store.start() }
            .onChange(of: store.locationVersion) { _, _ in
                guard let location = store.userLocation else { return }
                withAnimation(.easeInOut) {
                    cameraPosition = .region(
                        MKCoordinateRegion(center: location.coordinate,
                                           latitudinalMeters: 12_000,
                                           longitudinalMeters: 12_000)
                    )
                }
            }
        }
    }
}
