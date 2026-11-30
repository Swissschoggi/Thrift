import SwiftUI

struct SavedView: View {
    @EnvironmentObject var store: ShopStore
    @State private var presentedShop: Shop?

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(store.savedShops) { shop in
                        ShopRow(shop: shop)
                            .onTapGesture { presentedShop = shop }
                    }
                }
                .padding()
            }
            .navigationTitle("Saved")
            .sheet(item: $presentedShop) { shop in ShopDetailView(shop: shop) }
            .overlay {
                if store.savedShops.isEmpty {
                    ContentUnavailableView("No saved shops yet",
                                            systemImage: "heart",
                                            description: Text("Tap the heart on a shop to save it here."))
                }
            }
        }
    }
}

struct CheckInsView: View {
    @EnvironmentObject var store: ShopStore
    @State private var presentedShop: Shop?

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(store.checkedInShops) { shop in
                        ShopRow(shop: shop)
                            .onTapGesture { presentedShop = shop }
                    }
                }
                .padding()
            }
            .navigationTitle("Check-ins")
            .sheet(item: $presentedShop) { shop in ShopDetailView(shop: shop) }
            .overlay {
                if store.checkedInShops.isEmpty {
                    ContentUnavailableView("No check-ins yet",
                                            systemImage: "mappin.circle",
                                            description: Text("Visit a shop and check in to log it here."))
                }
            }
        }
    }
}
