import SwiftUI

struct WishlistMatchesView: View {
    @EnvironmentObject var store: ShopStore
    @Environment(\.dismiss) private var dismiss

    @State private var selectedShop: Shop?

    private var matchedShops: [Shop] {
        let shops = store.allKnownShops.filter { store.wishlistMatches[$0.id] != nil }

        if let origin = store.searchOrigin {
            return shops.sorted { $0.distance(from: origin) < $1.distance(from: origin) }
        }
        return shops.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                TTBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if matchedShops.isEmpty {
                            TTEmptyState(icon: "sparkles",
                                         title: "No matches yet",
                                         message: "Add categories or specific shops to your wishlist and matching shops will show up here.")
                                .padding(.top, 20)
                        } else {
                            Text("Shops that match something on your wishlist.")
                                .font(.subheadline)
                                .foregroundStyle(TTTheme.subtleInk)

                            ForEach(matchedShops) { shop in
                                Button {
                                    Haptics.tap()
                                    selectedShop = shop
                                } label: {
                                    matchRow(shop)
                                }
                                .buttonStyle(TTPressableStyle(scale: 0.98))
                            }
                        }
                    }
                    .padding(18)
                }
            }
            .navigationTitle("Wishlist Matches")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(item: $selectedShop) { shop in
                ShopDetailView(shop: shop)
            }
        }
    }

    private func matchRow(_ shop: Shop) -> some View {
        TTCard(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "bag.fill")
                        .foregroundStyle(TTTheme.accent)
                        .frame(width: 22)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(shop.name)
                            .font(.headline)
                            .foregroundStyle(TTTheme.ink)
                        if !shop.address.isEmpty {
                            Text(shop.address)
                                .font(.caption)
                                .foregroundStyle(TTTheme.subtleInk)
                                .lineLimit(1)
                        }
                    }

                    Spacer()

                    if !store.distanceText(for: shop).isEmpty {
                        Text(store.distanceText(for: shop))
                            .font(.caption2)
                            .foregroundStyle(TTTheme.subtleInk)
                    }

                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(TTTheme.subtleInk)
                }

                TTFlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(store.wishlistMatchItems(for: shop).prefix(4)) { item in
                        Text(item.title)
                            .font(.caption2)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(TTTheme.accentSoft, in: Capsule(style: .continuous))
                            .foregroundStyle(TTTheme.subtleInk)
                    }
                }
            }
        }
    }
}
