import SwiftUI

struct SavedView: View {
    @EnvironmentObject var store: ShopStore
    @State private var presentedShop: Shop?

    var body: some View {
        NavigationStack {
            Group {
                if store.savedShops.isEmpty {
                    ContentUnavailableView("No saved shops yet",
                                            systemImage: "heart",
                                            description: Text("Tap the heart on a shop to keep it here for later."))
                } else {
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(store.savedShops) { shop in
                                ShopRow(shop: shop)
                                    .onTapGesture { presentedShop = shop }
                            }
                        }
                        .padding()
                    }
                }
            }
            .navigationTitle("Saved")
            .sheet(item: $presentedShop) { shop in ShopDetailView(shop: shop) }
        }
    }
}

struct CheckInsView: View {
    @EnvironmentObject var store: ShopStore
    @State private var presentedShop: Shop?

    var body: some View {
        NavigationStack {
            Group {
                if store.checkedInShops.isEmpty {
                    ContentUnavailableView("No check-ins yet",
                                            systemImage: "mappin.circle",
                                            description: Text("Visit a shop and check in to log it here."))
                } else {
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(store.checkedInShops) { shop in
                                ShopRow(shop: shop)
                                    .onTapGesture { presentedShop = shop }
                                    .contextMenu {
                                        Button(role: .destructive) {
                                            store.removeCheckIn(shop)
                                        } label: {
                                            Label("Remove Check-in", systemImage: "trash")
                                        }
                                    }
                            }
                        }
                        .padding()
                    }
                }
            }
            .navigationTitle("Check-ins")
            .sheet(item: $presentedShop) { shop in ShopDetailView(shop: shop) }
        }
    }
}
