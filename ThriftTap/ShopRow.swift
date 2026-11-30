import SwiftUI

struct ShopRow: View {
    @EnvironmentObject var store: ShopStore
    let shop: Shop

    private var distanceText: String {
        store.distanceText(for: shop)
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
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(.separator.opacity(0.4))
        )
    }
}
