import SwiftUI

struct DiscoverView: View {
    @EnvironmentObject var store: ShopStore
    @State private var presentedShop: Shop?

    var body: some View {
        NavigationStack {
            ScrollView {
                CategoryChipRow(selected: $store.selectedCategory)
                    .padding(.horizontal)
                    .padding(.top, 4)

                LazyVStack(spacing: 12) {
                    ForEach(store.filteredShops) { shop in
                        ShopRow(shop: shop)
                            .onTapGesture { presentedShop = shop }
                    }
                }
                .padding()
            }
            .navigationTitle("ThriftTap")
            .searchable(text: $store.searchText, prompt: "Search vintage, thrift, consignment…")
            .sheet(item: $presentedShop) { shop in
                ShopDetailView(shop: shop)
            }
            .overlay {
                if store.filteredShops.isEmpty {
                    ContentUnavailableView("No shops match",
                                            systemImage: "magnifyingglass",
                                            description: Text("Try a different search or category."))
                }
            }
        }
    }
}

struct CategoryChipRow: View {
    @Binding var selected: ShopCategory

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ShopCategory.allCases) { category in
                    let isActive = category == selected
                    Text(category.rawValue)
                        .font(.subheadline.weight(isActive ? .semibold : .regular))
                        .padding(.horizontal, 13)
                        .padding(.vertical, 6)
                        .background(isActive ? Color.brown : Color.brown.opacity(0.12),
                                    in: Capsule())
                        .foregroundStyle(isActive ? .white : .primary)
                        .onTapGesture {
                            withAnimation(.snappy) { selected = category }
                        }
                }
            }
        }
    }
}
