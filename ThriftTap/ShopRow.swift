import SwiftUI
import MapKit
import UIKit

struct ShopRow: View {
    @EnvironmentObject var store: ShopStore
    @EnvironmentObject var trips: TripStore
    let shop: Shop

    private var distanceText: String {
        store.distanceText(for: shop)
    }

    private var tags: [ShopTag] {
        store.categories(for: shop)
    }

    private var consensus: ShopConsensus {
        store.consensus(for: shop)
    }

    private var hoursText: String? {
        guard let raw = shop.openingHours?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return nil }
        return raw.count > 28 ? String(raw.prefix(27)) + "…" : raw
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
                        .foregroundStyle(TTTheme.ink)
                        .lineLimit(1)
                    if !shop.address.isEmpty {
                        Text(shop.address)
                            .font(.subheadline)
                            .foregroundStyle(TTTheme.subtleInk)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                Menu {
                    Button {
                        openDirections(mode: MKLaunchOptionsDirectionsModeWalking)
                    } label: {
                        Label("Walking", systemImage: "figure.walk")
                    }
                    Button {
                        openDirections(mode: MKLaunchOptionsDirectionsModeDriving)
                    } label: {
                        Label("Driving", systemImage: "car")
                    }
                    Button {
                        openDirections(mode: MKLaunchOptionsDirectionsModeTransit)
                    } label: {
                        Label("Transit", systemImage: "bus")
                    }
                } label: {
                    Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
                        .font(.title3)
                        .foregroundStyle(TTTheme.accent)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Directions to \(shop.name)")

                Button {
                    withAnimation(.snappy) { store.toggleSaved(shop) }
                } label: {
                    Image(systemName: store.isSaved(shop) ? "heart.fill" : "heart")
                        .font(.title3)
                        .foregroundStyle(TTTheme.accent)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(store.isSaved(shop) ? "Remove from saved" : "Save shop")
            }

            TTFlowLayout(spacing: 12, lineSpacing: 6) {
                if !distanceText.isEmpty {
                    metaItem(icon: "location", text: distanceText)
                }
                if let rating = consensus.ratingAverage {
                    metaItem(icon: "star.fill",
                             text: String(format: "%.1f", rating),
                             tint: TTTheme.accent)
                }
                if let tier = consensus.dominantPriceTier {
                    metaItem(icon: nil, text: tier.symbol)
                }
                if let hoursText {
                    metaItem(icon: "clock", text: hoursText)
                }
                if store.isCheckedIn(shop) {
                    metaItem(icon: "checkmark.circle.fill", text: nil, tint: TTTheme.accent)
                }
            }
            .font(.caption)
            .foregroundStyle(TTTheme.subtleInk)

            if !tags.isEmpty {
                TTFlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(Array(tags.prefix(3))) { tag in
                        Text(tag.name)
                            .font(.caption2)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(TTTheme.accentSoft, in: Capsule(style: .continuous))
                            .foregroundStyle(TTTheme.subtleInk)
                    }
                    if tags.count > 3 {
                        Text("+\(tags.count - 3)")
                            .font(.caption2)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(TTTheme.accentSoft, in: Capsule(style: .continuous))
                            .foregroundStyle(TTTheme.subtleInk)
                    }
                }
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(TTTheme.paper, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 19, style: .continuous)
                .strokeBorder(TTTheme.stroke, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.06), radius: 14, x: 0, y: 8)
        .contextMenu {
            Button {
                openDirections(mode: MKLaunchOptionsDirectionsModeDriving)
            } label: {
                Label("Directions", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
            }

            Button {
                store.checkIn(shop)
            } label: {
                Label(store.isCheckedIn(shop) ? "Check In Again" : "Check In",
                      systemImage: "mappin.circle")
            }

            Button {
                store.toggleSaved(shop)
            } label: {
                Label(store.isSaved(shop) ? "Remove from Saved" : "Save",
                      systemImage: store.isSaved(shop) ? "heart.fill" : "heart")
            }

            Button {
                store.toggleTrip(shop)
            } label: {
                Label(trips.contains(shop.id) ? "Remove from Trip" : "Add to Trip",
                      systemImage: "map")
            }

            if !shop.address.isEmpty {
                Button {
                    UIPasteboard.general.string = shop.address
                    Haptics.tap()
                } label: {
                    Label("Copy Address", systemImage: "doc.on.doc")
                }
            }

            ShareLink(item: shareText) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
        }
    }

    private func metaItem(icon: String?, text: String?, tint: Color = TTTheme.subtleInk) -> some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
            }
            if let text {
                Text(text)
                    .lineLimit(1)
            }
        }
        .foregroundStyle(tint)
    }

    private func openDirections(mode: String) {
        let placemark = MKPlacemark(coordinate: shop.coordinate)
        let item = MKMapItem(placemark: placemark)
        item.name = shop.name
        _ = item.openInMaps(launchOptions: [
            MKLaunchOptionsDirectionsModeKey: mode
        ])
    }
}
