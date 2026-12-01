import SwiftUI
import MapKit
import UIKit

struct ShopRow: View {
    @EnvironmentObject var store: ShopStore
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
                    if !shop.address.isEmpty {
                        Text(shop.address)
                            .font(.subheadline)
                            .foregroundStyle(TTTheme.subtleInk)
                            .lineLimit(2)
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

            HStack(spacing: 14) {
                if !distanceText.isEmpty {
                    Label(distanceText, systemImage: "location")
                }
                if let rating = consensus.ratingAverage {
                    Label(String(format: "%.1f", rating), systemImage: "star.fill")
                        .foregroundStyle(TTTheme.accent)
                }
                if let tier = consensus.dominantPriceTier {
                    Text(tier.symbol)
                        .fontWeight(.semibold)
                }
                if let hours = shop.openingHours, !hours.isEmpty {
                    Label(hours, systemImage: "clock")
                        .lineLimit(1)
                }
                if shop.phoneNumber != nil {
                    Label("Phone", systemImage: "phone")
                }
                if shop.websiteURLString != nil {
                    Label("Website", systemImage: "globe")
                }
                if store.isCheckedIn(shop) {
                    Label("Checked in", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(TTTheme.accent)
                }
                if store.isCustomShop(shop) {
                    Label("Added by you", systemImage: "person.crop.circle")
                        .foregroundStyle(TTTheme.accent)
                }
                if store.isExternalShop(shop) {
                    Label("OSM", systemImage: "globe")
                        .foregroundStyle(TTTheme.accent)
                }
            }
            .font(.caption)
            .foregroundStyle(TTTheme.subtleInk)

            if !tags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(tags) { tag in
                            Text(tag.name)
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
        .padding(15)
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
                Label(store.isInTrip(shop) ? "Remove from Trip" : "Add to Trip",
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

    private func openDirections(mode: String) {
        let placemark = MKPlacemark(coordinate: shop.coordinate)
        let item = MKMapItem(placemark: placemark)
        item.name = shop.name
        _ = item.openInMaps(launchOptions: [
            MKLaunchOptionsDirectionsModeKey: mode
        ])
    }
}
