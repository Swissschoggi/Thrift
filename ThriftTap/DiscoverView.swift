import SwiftUI
import UIKit
import CoreLocation

struct DiscoverView: View {
    private enum ActiveSheet: Identifiable {
        case shop(Shop)
        case addShop
        case categories
        case filters
        case trip
        case settings
        case searchArea

        var id: String {
            switch self {
            case .shop(let shop): return "shop-\(shop.id)"
            case .addShop: return "add"
            case .categories: return "categories"
            case .filters: return "filters"
            case .trip: return "trip"
            case .settings: return "settings"
            case .searchArea: return "searchArea"
            }
        }
    }

    @EnvironmentObject var store: ShopStore
    @Environment(\.openURL) private var openURL
    @AppStorage("thrifttap.onboardingComplete") private var onboardingComplete = false

    @State private var activeSheet: ActiveSheet?
    @State private var showingResetConfirmation = false
    @State private var showingOnboarding = false
    @State private var searchAreaCoordinate: CLLocationCoordinate2D?
    @State private var searchAreaLabel = ""

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("ThriftTap")
                .searchable(text: $store.searchText, prompt: "Search thrift, vintage, consignment…")
                .sheet(item: $activeSheet) { sheet in
                    switch sheet {
                    case .shop(let shop):
                        ShopDetailView(shop: shop)
                    case .addShop:
                        AddShopView(onSaved: { _ in store.searchText = "" })
                    case .categories:
                        ManageCategoriesView()
                    case .filters:
                        FiltersView()
                    case .trip:
                        TripView()
                    case .settings:
                        SettingsView()
                    case .searchArea:
                        LocationPickerView(
                            coordinate: $searchAreaCoordinate,
                            address: $searchAreaLabel,
                            initialCoordinate: store.searchCenter ?? store.userLocation?.coordinate,
                            onSelect: { coordinate, label in
                                store.setSearchCenter(coordinate: coordinate, label: label)
                            }
                        )
                    }
                }
                .alert("Reset App Data?", isPresented: $showingResetConfirmation) {
                    Button("Reset", role: .destructive) { store.resetAllData() }
                    Button("Cancel", role: .cancel) { }
                } message: {
                    Text("This removes your saved shops, visits, added shops, notes, trip, and categories. This can't be undone.")
                }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        menu
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            activeSheet = .addShop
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
                        .disabled(store.searchOrigin == nil || store.isLoading)
                        .accessibilityLabel("Refresh results")
                    }
                }
                .task { store.start() }
                .refreshable { store.searchNearby() }
                .onAppear {
                    if !onboardingComplete {
                        showingOnboarding = true
                    }
                }
                .fullScreenCover(isPresented: $showingOnboarding) {
                    OnboardingView {
                        onboardingComplete = true
                        showingOnboarding = false
                    }
                }
        }
    }

    private var menu: some View {
        Menu {
            Button {
                activeSheet = .categories
            } label: {
                Label("Manage Categories", systemImage: "tag")
            }

            Button {
                activeSheet = .filters
            } label: {
                Label(store.activeFilterCount > 0 ? "Filters (\(store.activeFilterCount))" : "Filters",
                      systemImage: "line.3.horizontal.decrease.circle")
            }

            Button {
                activeSheet = .trip
            } label: {
                Label(store.tripShopIDs.isEmpty ? "My Trip" : "My Trip (\(store.tripShopIDs.count))",
                      systemImage: "map")
            }

            Divider()

            Button {
                activeSheet = .searchArea
            } label: {
                Label("Search a Different Area", systemImage: "mappin.and.ellipse")
            }

            if store.searchCenter != nil {
                Button {
                    store.clearSearchCenter()
                } label: {
                    Label("Use My Location", systemImage: "location.fill")
                }
            }

            Divider()

            Button {
                activeSheet = .settings
            } label: {
                Label("Settings", systemImage: "gearshape")
            }

            Button(role: .destructive) {
                showingResetConfirmation = true
            } label: {
                Label("Reset App Data", systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
    }

    @ViewBuilder
    private var content: some View {
        if store.authorizationStatus == .denied || store.authorizationStatus == .restricted {
            if store.visibleShops.isEmpty && store.searchCenter == nil {
                LocationPermissionView {
                    if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                        openURL(settingsURL)
                    }
                }
            } else {
                resultsList
            }
        } else if store.searchOrigin == nil && store.customShops.isEmpty {
            if let error = store.errorMessage {
                ContentUnavailableView {
                    Label("Location unavailable", systemImage: "location.slash")
                } description: {
                    Text(error)
                } actions: {
                    Button("Try Again") { store.start() }
                        .buttonStyle(.borderedProminent)
                        .tint(.brown)
                    Button("Search an Area") { activeSheet = .searchArea }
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
                Button("Add a Shop") { activeSheet = .addShop }
                    .buttonStyle(.borderedProminent)
                    .tint(.brown)
                if store.selectedTagID != nil {
                    Button("Show All") { store.selectedTagID = nil }
                }
                if store.hasActiveFilters {
                    Button("Clear Filters") { store.resetFilters() }
                }
                Button("Search Again") { store.searchNearby() }
            }
        } else {
            resultsList
        }
    }

    private var resultsList: some View {
        ScrollView {
            if store.searchCenter != nil {
                HStack {
                    Label("Near \(store.searchOriginLabel)", systemImage: "mappin.and.ellipse")
                    Spacer()
                    Button("Use My Location") { store.clearSearchCenter() }
                        .font(.caption)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal)
                .padding(.top, 4)
            }

            CategoryChipRow(selected: $store.selectedCategory)
                .padding(.horizontal)
                .padding(.top, 4)

            CustomCategoryChipRow()
                .padding(.horizontal)
                .padding(.top, 2)

            if store.hasActiveFilters {
                HStack {
                    Label("\(store.activeFilterCount) filter\(store.activeFilterCount == 1 ? "" : "s") active",
                          systemImage: "line.3.horizontal.decrease.circle")
                    Spacer()
                    Button("Clear") { store.resetFilters() }
                        .font(.caption)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal)
                .padding(.top, 2)
            }

            LazyVStack(spacing: 12) {
                ForEach(store.visibleShops) { shop in
                    ShopRow(shop: shop)
                        .onTapGesture { activeSheet = .shop(shop) }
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

struct CustomCategoryChipRow: View {
    @EnvironmentObject var store: ShopStore
    @State private var showingManage = false

    var body: some View {
        if !store.customCategories.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip(title: "All",
                         systemImage: "line.3.horizontal.decrease.circle",
                         isActive: store.selectedTagID == nil) {
                        store.selectedTagID = nil
                    }

                    ForEach(store.customCategories) { category in
                        chip(title: category.name,
                             systemImage: nil,
                             isActive: store.selectedTagID == category.id) {
                            store.selectedTagID = store.selectedTagID == category.id ? nil : category.id
                        }
                    }

                    Button {
                        showingManage = true
                    } label: {
                        Label("Manage", systemImage: "slider.horizontal.3")
                            .font(.subheadline)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.brown.opacity(0.12), in: Capsule())
                            .foregroundStyle(.brown)
                    }
                    .buttonStyle(.plain)
                }
            }
            .sheet(isPresented: $showingManage) {
                ManageCategoriesView()
            }
        }
    }

    @ViewBuilder
    private func chip(title: String,
                      systemImage: String?,
                      isActive: Bool,
                      action: @escaping () -> Void) -> some View {
        HStack(spacing: 5) {
            if let systemImage {
                Image(systemName: systemImage)
            }
            Text(title)
        }
        .font(.subheadline.weight(isActive ? .semibold : .regular))
        .padding(.horizontal, 13)
        .padding(.vertical, 6)
        .background(isActive ? Color.brown : Color.brown.opacity(0.12), in: Capsule())
        .foregroundStyle(isActive ? .white : .primary)
        .onTapGesture(perform: action)
    }
}
