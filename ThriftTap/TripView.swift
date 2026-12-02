import SwiftUI
import MapKit
import CoreLocation
import Foundation

struct TripView: View {
    @EnvironmentObject var store: ShopStore
    @Environment(\.dismiss) private var dismiss

    var isTab = false

    private enum TravelMode: String, CaseIterable, Identifiable {
        case walking = "Walk"
        case driving = "Drive"
        case transit = "Transit"

        var id: String { rawValue }

        var mapsMode: String {
            switch self {
            case .walking: return MKLaunchOptionsDirectionsModeWalking
            case .driving: return MKLaunchOptionsDirectionsModeDriving
            case .transit: return MKLaunchOptionsDirectionsModeTransit
            }
        }

        var metersPerSecond: Double {
            switch self {
            case .walking: return 1.35
            case .driving: return 8.0
            case .transit: return 5.0
            }
        }
    }

    @State private var showingMapError = false
    @State private var showingGenerator = false
    @State private var travelMode: TravelMode = .driving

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
                        VStack(spacing: 8) {
                            Button {
                                showingGenerator = true
                            } label: {
                                Label("Generate a Trip", systemImage: "wand.and.stars")
                            }
                            .buttonStyle(TTPrimaryButtonStyle())

                            if !store.savedShops.isEmpty {
                                Button {
                                    store.addSavedShopsToTrip()
                                } label: {
                                    Label("Add Saved Shops", systemImage: "heart")
                                }
                                .buttonStyle(TTSecondaryButtonStyle())
                            }
                        }
                        .padding(.top, 4)
                    }
                } else {
                    VStack(spacing: 0) {
                        tripSummary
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

    private var tripSummary: some View {
        let stops = store.tripShops
        let distance = totalDistance
        let formatter = MKDistanceFormatter()
        formatter.unitStyle = .abbreviated
        let distanceText = formatter.string(fromDistance: distance)
        let minutes = max(1, Int((distance / travelMode.metersPerSecond) / 60))

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(stops.count) stop\(stops.count == 1 ? "" : "s")")
                        .font(.headline)
                        .foregroundStyle(TTTheme.ink)
                    Text("\(distanceText) · about \(minutes) min by \(travelMode.rawValue.lowercased())")
                        .font(.caption)
                        .foregroundStyle(TTTheme.subtleInk)
                }
                Spacer()
                Button {
                    store.optimizeTripOrder()
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(TTTheme.accent)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Optimize stop order")
            }

            TTSegmentedControl(items: TravelMode.allCases,
                               selection: $travelMode,
                               title: { $0.rawValue })

            HStack(spacing: 8) {
                Button {
                    store.addSavedShopsToTrip()
                } label: {
                    Label("Add Saved", systemImage: "heart")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(TTSecondaryButtonStyle())
                .disabled(store.savedShops.isEmpty)

                Button(role: .destructive) {
                    store.clearTrip()
                } label: {
                    Label("Clear", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(TTSecondaryButtonStyle())
                .foregroundStyle(.red)
            }
        }
        .padding(16)
        .background(TTTheme.paper)
        .overlay(alignment: .bottom) {
            Rectangle().fill(TTTheme.stroke).frame(height: 1)
        }
    }

    private var totalDistance: CLLocationDistance {
        let stops = store.tripShops
        guard let first = stops.first else { return 0 }

        var total: CLLocationDistance = 0
        var previous = store.searchOrigin
            ?? CLLocation(latitude: first.latitude, longitude: first.longitude)

        for shop in stops {
            let current = CLLocation(latitude: shop.latitude, longitude: shop.longitude)
            total += previous.distance(from: current)
            previous = current
        }

        return total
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
            MKLaunchOptionsDirectionsModeKey: travelMode.mapsMode
        ])
        if !opened {
            showingMapError = true
        }
    }
}
