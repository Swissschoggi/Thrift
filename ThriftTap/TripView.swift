import SwiftUI
import MapKit
import Foundation

struct TripView: View {
    @EnvironmentObject var store: ShopStore
    @Environment(\.dismiss) private var dismiss

    var isTab = false

    @State private var showingMapError = false
    @State private var showingGenerator = false

    init(isTab: Bool = false) {
        self.isTab = isTab
    }

    var body: some View {
        NavigationStack {
            Group {
                if store.tripShops.isEmpty {
                    TTEmptyState(icon: "map",
                                 title: "No stops yet",
                                 message: "Add shops from any shop's detail screen, or let Thrift build a route for what you want to shop.") {
                        Button {
                            showingGenerator = true
                        } label: {
                            Label("Generate a Trip", systemImage: "wand.and.stars")
                        }
                        .buttonStyle(TTPrimaryButtonStyle())
                        .padding(.top, 4)
                    }
                } else {
                    List {
                        ForEach(store.tripShops) { shop in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(shop.name)
                                    .font(.headline)
                                    .foregroundStyle(TTTheme.ink)
                                if !shop.address.isEmpty {
                                    Text(shop.address)
                                        .font(.subheadline)
                                        .foregroundStyle(TTTheme.subtleInk)
                                }
                                Text(store.distanceText(for: shop))
                                    .font(.caption)
                                    .foregroundStyle(TTTheme.subtleInk)
                            }
                            .listRowBackground(TTTheme.paper)
                        }
                        .onMove(perform: store.moveTrip)
                        .onDelete(perform: delete)
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .background(TTBackground())
            .toolbarBackground(.hidden, for: .navigationBar)
            .navigationTitle(isTab ? "Trips" : "My Trip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !isTab {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { dismiss() }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    EditButton()
                        .disabled(store.tripShops.isEmpty)
                }
                ToolbarItem(placement: .bottomBar) {
                    if !store.tripShops.isEmpty {
                        HStack(spacing: 10) {
                            Button {
                                showingGenerator = true
                            } label: {
                                Label("Generate", systemImage: "wand.and.stars")
                            }
                            .buttonStyle(TTSecondaryButtonStyle())

                            ShareLink(item: shareText) {
                                Label("Share", systemImage: "square.and.arrow.up")
                            }
                            .buttonStyle(TTSecondaryButtonStyle())

                            Button {
                                openInMaps()
                            } label: {
                                Label("Maps", systemImage: "map")
                            }
                            .buttonStyle(TTSecondaryButtonStyle())
                        }
                    }
                }
            }
            .alert("Couldn't open Maps", isPresented: $showingMapError) {
                Button("OK", role: .cancel) { }
            }
            .sheet(isPresented: $showingGenerator) {
                TripGeneratorView()
            }
        }
    }

    private var shareText: String {
        let lines = store.tripShops.enumerated().map { index, shop in
            "\(index + 1). \(shop.name) — \(shop.address)"
        }
        return "Thrift trip:\n" + lines.joined(separator: "\n")
    }

    private func delete(at offsets: IndexSet) {
        let shops = store.tripShops
        for index in offsets {
            guard shops.indices.contains(index) else { continue }
            store.removeFromTrip(shops[index])
        }
    }

    private func openInMaps() {
        let items = store.tripShops.map { shop -> MKMapItem in
            let item = MKMapItem(placemark: MKPlacemark(coordinate: shop.coordinate))
            item.name = shop.name
            return item
        }
        guard !items.isEmpty else { return }
        let opened = MKMapItem.openMaps(with: items, launchOptions: [
            MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving
        ])
        if !opened {
            showingMapError = true
        }
    }
}
