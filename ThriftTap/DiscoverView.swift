import SwiftUI
import UIKit

struct DiscoverView: View {
    @EnvironmentObject var store: ShopStore
    @Environment(\.openURL) private var openURL
    @State private var presentedShop: Shop?
    @State private var showingAddShop = false

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("ThriftTap")
                .searchable(text: $store.searchText, prompt: "Search thrift, vintage, consignment…")
                .sheet(item: $presentedShop) { shop in
                    ShopDetailView(shop: shop)
                }
                .sheet(isPresented: $showingAddShop) {
                    AddShopView(onSaved: { _ in store.searchText = "" })
                }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showingAddShop = true
                        } label: {
                            Image(systemName: "plus")
                        }
                        .accessibilityLabel("Add shop")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            store.searchNearby()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .disabled(store.userLocation == nil || store.isLoading)
                        .accessibilityLabel("Refresh results")
                    }
                }
                .task { store.start() }
                .refreshable { store.searchNearby() }
        }
    }

    @ViewBuilder
    private var content: some View {
        if store.authorizationStatus == .denied || store.authorizationStatus == .restricted {
            if store.visibleShops.isEmpty {
                LocationPermissionView {
                    if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                        openURL(settingsURL)
                    }
                }
            } else {
                resultsList
            }
        } else if store.userLocation == nil && store.customShops.isEmpty {
            if let error = store.errorMessage {
                ContentUnavailableView {
                    Label("Location unavailable", systemImage: "location.slash")
                } description: {
                    Text(error)
                } actions: {
                    Button("Try Again") { store.start() }
                        .buttonStyle(.borderedProminent)
                        .tint(.brown)
                }
            } else {
                ProgressView("Getting your location…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else if store.isLoading && store.visibleShops.isEmpty {
            ProgressView("Finding thrift stores near you…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if store.visibleShops.isEmpty && store.hasSearched {
            ContentUnavailableView {
                Label("No shops found", systemImage: "magnifyingglass")
            } description: {
                Text(store.errorMessage ?? "Try a different search or category, then refresh.")
            } actions: {
                Button("Add a Shop") { showingAddShop = true }
                    .buttonStyle(.borderedProminent)
                    .tint(.brown)
                Button("Search Again") { store.searchNearby() }
            }
        } else {
            resultsList
        }
    }

    private var resultsList: some View {
        ScrollView {
            CategoryChipRow(selected: $store.selectedCategory)
                .padding(.horizontal)
                .padding(.top, 4)

            LazyVStack(spacing: 12) {
                ForEach(store.visibleShops) { shop in
                    ShopRow(shop: shop)
                        .onTapGesture { presentedShop = shop }
                }
            }
            .padding()
        }
    }
}

struct LocationPermissionView: View {
    let openSettings: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Location Needed", systemImage: "location.slash")
        } description: {
            Text("ThriftTap uses your location to find thrift and vintage shops near you. Turn on location access in Settings to continue.")
        } actions: {
            Button("Open Settings", action: openSettings)
                .buttonStyle(.borderedProminent)
                .tint(.brown)
        }
    }
}

struct CategoryChipRow: View {
    @Binding var selected: ShopCategory

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ShopCategory.allCases) { category in
                    let isActive = category == selected
                    Text(category.rawValue)
                        .font(.subheadline.weight(isActive ? .semibold : .regular))
                        .padding(.horizontal, 13)
                        .padding(.vertical, 6)
                        .background(isActive ? Color.brown : Color.brown.opacity(0.12),
                                    in: Capsule())
                        .foregroundStyle(isActive ? .white : .primary)
                        .onTapGesture {
                            withAnimation(.snappy) { selected = category }
                        }
                }
            }
        }
    }
}
