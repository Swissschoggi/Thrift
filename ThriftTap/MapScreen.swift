import SwiftUI
import MapKit

// Requires iOS 17+ for the modern Map(position:) API.
// For iOS 16 support, wrap MKMapView in a UIViewRepresentable instead.
struct MapScreen: View {
    @EnvironmentObject var store: ShopStore
    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var selectedShop: Shop?

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                Map(position: $cameraPosition, selection: $selectedShop) {
                    ForEach(store.filteredShops) { shop in
                        Marker(shop.name, systemImage: iconName(for: shop.category),
                               coordinate: shop.coordinate.clLocation)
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

                CategoryChipRow(selected: $store.selectedCategory)
                    .padding(.horizontal)
                    .padding(.top, 8)
                    .background(.ultraThinMaterial)
            }
            .navigationTitle("Map")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $selectedShop) { shop in
                ShopDetailView(shop: shop)
                    .presentationDetents([.medium, .large])
            }
            .onAppear {
                if let first = store.shops.first {
                    cameraPosition = .region(
                        MKCoordinateRegion(center: first.coordinate.clLocation,
                                           span: MKCoordinateSpan(latitudeDelta: 0.03, longitudeDelta: 0.03))
                    )
                }
            }
        }
    }

    private func iconName(for category: ShopCategory) -> String {
        switch category {
        case .clothing: return "tshirt"
        case .furniture: return "lamp.table"
        case .records: return "opticaldisc"
        case .books: return "book"
        case .mixedFlea: return "shippingbox"
        case .all: return "bag"
        }
    }
}
