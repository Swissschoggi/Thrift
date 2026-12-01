import SwiftUI

struct ShopRow: View {
    @EnvironmentObject var store: ShopStore
    let shop: Shop

    private var distanceText: String {
        store.distanceText(for: shop)
    }

    private var tags: [ShopTag] {
        store.categories(for: shop)
    }

    private var shareText: String {
        let query = shop.name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? shop.name
        let maps = "https://maps.apple.com/?ll=\(shop.latitude),\(shop.longitude)&q=\(query)"
        return "\(shop.name)\n\(shop.address)\n\(maps)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(shop.name)
                        .font(.headline)
                    if !shop.address.isEmpty {
                        Text(shop.address)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 8)
                Button {
                    withAnimation(.snappy) { store.toggleSaved(shop) }
                } label: {
                    Image(systemName: store.isSaved(shop) ? "heart.fill" : "heart")
                        .font(.title3)
                        .foregroundStyle(.brown)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(store.isSaved(shop) ? "Remove from saved" : "Save shop")
            }

            HStack(spacing: 14) {
                if !distanceText.isEmpty {
                    Label(distanceText, systemImage: "location")
                }
                if let rating = store.rating(for: shop) {
                    Label("\(rating)/5", systemImage: "star.fill")
                        .foregroundStyle(.brown)
                }
                if let tier = store.priceTier(for: shop) {
                    Text(tier.symbol)
                        .fontWeight(.semibold)
                }
                if shop.phoneNumber != nil {
                    Label("Phone", systemImage: "phone")
                }
                if shop.websiteURLString != nil {
                    Label("Website", systemImage: "globe")
                }
                if store.isCheckedIn(shop) {
                    Label("Checked in", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.brown)
                }
                if store.isCustomShop(shop) {
                    Label("Added by you", systemImage: "person.crop.circle")
                        .foregroundStyle(.brown)
                }
                if store.isCommunityShop(shop) && !store.isCustomShop(shop) {
                    Label("Community", systemImage: "cloud")
                        .foregroundStyle(.brown)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            if !tags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(tags) { tag in
                            Text(tag.name)
                                .font(.caption2)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3)
                                .background(Color.brown.opacity(0.12), in: Capsule())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(.separator.opacity(0.4))
        )
        .contextMenu {
            Button {
                store.toggleSaved(shop)
            } label: {
                Label(store.isSaved(shop) ? "Remove from Saved" : "Save",
                      systemImage: store.isSaved(shop) ? "heart.fill" : "heart")
            }

            Button {
                store.toggleTrip(shop)
            } label: {
                Label(store.isInTrip(shop) ? "Remove from Trip" : "Add to Trip",
                      systemImage: "map")
            }

            ShareLink(item: shareText) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
        }
    }
}
