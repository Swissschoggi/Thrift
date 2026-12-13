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
                                         message: "Add a category, shop, or title keyword to your wishlist and matching shops will show up here.")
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
                                .accessibilityHint("Opens shop details")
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
                    .presentationDetents([.medium, .large])
            }
        }
    }

    private func matchRow(_ shop: Shop) -> some View {
        let matchedItems = store.wishlistMatchItems(for: shop)
        let distance = store.distanceText(for: shop)

        return TTCard(padding: 14) {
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

                    if !distance.isEmpty {
                        Text(distance)
                            .font(.caption2)
                            .foregroundStyle(TTTheme.subtleInk)
                    }

                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(TTTheme.subtleInk)
                }

                TTFlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(matchedItems.prefix(4)) { item in
                        Text(item.title)
                            .font(.caption2)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(TTTheme.accentSoft, in: Capsule(style: .continuous))
                            .foregroundStyle(TTTheme.subtleInk)
                    }

                    if matchedItems.count > 4 {
                        Text("+\(matchedItems.count - 4)")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(TTTheme.accentSoft, in: Capsule(style: .continuous))
                            .foregroundStyle(TTTheme.accent)
                    }
                }
            }
        }
    }
}
