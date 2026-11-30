import SwiftUI

struct ShopDetailView: View {
    @EnvironmentObject var store: ShopStore
    @Environment(\.dismiss) private var dismiss
    let shop: Shop

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(shop.name)
                        .font(.title2.bold())

                    Text("\(shop.category.rawValue) · \(shop.priceString) · Rating \(shop.rating, specifier: "%.1f")")
                        .foregroundStyle(.secondary)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(shop.tags, id: \.self) { tag in
                                Text(tag)
                                    .font(.caption)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(.brown.opacity(0.12), in: Capsule())
                            }
                        }
                    }

                    Divider()

                    Label("\(shop.address) (\(shop.distanceText) away)", systemImage: "mappin.and.ellipse")
                    Label(shop.hours, systemImage: "clock")

                    HStack(spacing: 10) {
                        Button {
                            store.checkIn(shop)
                        } label: {
                            Label(store.isCheckedIn(shop) ? "Checked in" : "Check In",
                                  systemImage: store.isCheckedIn(shop) ? "checkmark.circle.fill" : "mappin.circle")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.brown)
                        .disabled(store.isCheckedIn(shop))

                        Button {
                            store.toggleSaved(shop)
                        } label: {
                            Label(store.isSaved(shop) ? "Saved" : "Save",
                                  systemImage: store.isSaved(shop) ? "heart.fill" : "heart")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(.top, 4)

                    Text(shop.note)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.top, 6)
                }
                .padding()
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
