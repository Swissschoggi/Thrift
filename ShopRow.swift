import SwiftUI

struct ShopRow: View {
    @EnvironmentObject var store: ShopStore
    let shop: Shop

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                Text(shop.name)
                    .font(.headline)
                Spacer()
                Button {
                    withAnimation(.snappy) { store.toggleSaved(shop) }
                } label: {
                    Image(systemName: store.isSaved(shop) ? "heart.fill" : "heart")
                        .foregroundStyle(.brown)
                }
                .buttonStyle(.plain)
            }

            Text("\(shop.category.rawValue) · \(shop.priceString) · \(shop.distanceText) · Rating \(shop.rating, specifier: "%.1f")")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(shop.tags, id: \.self) { tag in
                        Text(tag)
                            .font(.caption2)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(.brown.opacity(0.12), in: Capsule())
                            .foregroundStyle(.secondary)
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
    }
}
