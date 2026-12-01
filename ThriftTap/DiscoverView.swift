import SwiftUI
import UIKit
import CoreLocation
import MapKit

struct DiscoverView: View {
    private enum ActiveSheet: Identifiable {
        case shop(Shop)
        case addShop
        case filters
        case trip
        case settings
        case searchArea

        var id: String {
            switch self {
            case .shop(let shop): return "shop-\(shop.id)"
            case .addShop: return "add"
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
    @StateObject private var placeSearch = PlaceSearchService()
    @FocusState private var searchFocused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                searchBar

                if searchFocused && !placeSearch.results.isEmpty {
                    suggestionsList
                } else if searchFocused && store.searchText.isEmpty && !store.recentSearches.isEmpty {
                    recentSearchesBar
                }

                CustomCategoryChipRow(onOpenFilters: { activeSheet = .filters })
                    .padding(.vertical, 6)

                content
                    .refreshable {
                        store.searchNearby()
                        store.syncCommunity()
                    }
            }
                .navigationTitle("ThriftTap")
                .sheet(item: $activeSheet) { sheet in
                    switch sheet {
                    case .shop(let shop):
                        ShopDetailView(shop: shop)
                    case .addShop:
                        AddShopView(onSaved: { _ in store.searchText = "" })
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
                            if store.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                store.runSearch("thrift")
                            } else {
                                store.searchNearby()
                            }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .disabled(store.searchOrigin == nil || store.isLoading)
                        .accessibilityLabel("Refresh results")
                    }
                }
                .task {
                    store.start()
                    store.syncCommunity()
                    updateSearchRegion()
                }
                .onChange(of: store.searchText) { _, newValue in
                    placeSearch.updateQuery(newValue)
                }
                .onChange(of: store.locationVersion) { _, _ in
                    updateSearchRegion()
                }
                .onChange(of: store.searchCenterVersion) { _, _ in
                    updateSearchRegion()
                }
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

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)

            TextField("Search thrift, vintage, flea markets…", text: $store.searchText)
                .focused($searchFocused)
                .submitLabel(.search)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onSubmit {
                    store.recordSearch(store.searchText)
                    searchFocused = false
                    placeSearch.clearResults()
                }

            if !store.searchText.isEmpty {
                Button {
                    store.searchText = ""
                    placeSearch.clearResults()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.1),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal)
        .padding(.top, 8)
    }

    private var suggestionsList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(placeSearch.results.prefix(6)), id: \.self) { result in
                    Button {
                        store.runSearch(result.title)
                        searchFocused = false
                        placeSearch.clearResults()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "mappin.circle.fill")
                                .foregroundStyle(.brown)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(result.title)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                Text(result.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                        }
                        .padding(.horizontal)
                        .padding(.vertical, 10)
                    }
                    .buttonStyle(.plain)

                    Divider()
                        .padding(.leading, 40)
                }
            }
        }
        .frame(maxHeight: 240)
        .background(Color(UIColor.systemBackground))
        .overlay(alignment: .bottom) {
            Divider()
        }
    }

    private var recentSearchesBar: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(store.recentSearches, id: \.self) { text in
                        Button {
                            store.runSearch(text)
                            searchFocused = false
                        } label: {
                            Label(text, systemImage: "clock.arrow.circlepath")
                                .font(.subheadline)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.brown.opacity(0.12), in: Capsule())
                                .foregroundStyle(.primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }

            Button {
                store.clearRecentSearches()
            } label: {
                Image(systemName: "xmark.circle")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .padding(.trailing)
        }
        .padding(.vertical, 6)
    }

    private var searchPrompt: some View {
        ScrollView {
            VStack(spacing: 16) {
                Image(systemName: "binoculars.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(.brown)

                Text("Find thrift near you")
                    .font(.title2.bold())

                Text("Search for a shop, a neighborhood, or something you're hunting for.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)

                Button {
                    searchFocused = true
                } label: {
                    Label("Start Searching", systemImage: "magnifyingglass")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.brown)
                .padding(.horizontal, 32)

                Button {
                    store.runSearch("thrift")
                } label: {
                    Label("Find Thrift Nearby", systemImage: "location.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(.brown)
                .padding(.horizontal, 32)

                if !store.recentSearches.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Recent searches")
                                .font(.headline)
                            Spacer()
                            Button("Clear") { store.clearRecentSearches() }
                                .font(.caption)
                        }

                        ForEach(store.recentSearches, id: \.self) { text in
                            Button {
                                store.runSearch(text)
                                searchFocused = false
                            } label: {
                                HStack {
                                    Label(text, systemImage: "clock.arrow.circlepath")
                                    Spacer()
                                    Image(systemName: "arrow.up.left")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Divider()
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 12)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 40)
            .padding(.bottom, 24)
        }
    }

    private func updateSearchRegion() {
        guard let origin = store.searchOrigin else { return }
        let span = max(store.searchRadiusMeters * 2, 10_000)
        placeSearch.setRegion(
            MKCoordinateRegion(center: origin.coordinate,
                               latitudinalMeters: span,
                               longitudinalMeters: span)
        )
    }

    private var menu: some View {
        Menu {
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

            Button {
                if let shop = store.visibleShops.randomElement() {
                    activeSheet = .shop(shop)
                }
            } label: {
                Label("Surprise Me", systemImage: "sparkles")
            }
            .disabled(store.visibleShops.isEmpty)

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
                store.syncCommunity()
            } label: {
                Label(store.isSyncing ? "Syncing…" : "Sync Community",
                      systemImage: "arrow.triangle.2.circlepath")
            }
            .disabled(store.isSyncing || !SupabaseConfig.isConfigured)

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
        } else if store.visibleShops.isEmpty
                    && store.hasSearched
                    && !store.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            ContentUnavailableView {
                Label("No shops found", systemImage: "magnifyingglass")
            } description: {
                Text(store.errorMessage ?? "Try a different search or adjust your filters.")
            } actions: {
                Button("Add a Shop") { activeSheet = .addShop }
                    .buttonStyle(.borderedProminent)
                    .tint(.brown)
                if store.selectedTagID != nil {
                    Button("Show All") { store.selectTag(nil) }
                }
                if store.hasActiveFilters {
                    Button("Clear Filters") { store.resetFilters() }
                }
                Button("Search Again") { store.searchNearby() }
            }
        } else if store.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && store.visibleShops.isEmpty {
            searchPrompt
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

            resultsHeader

            LazyVStack(spacing: 12) {
                ForEach(store.visibleShops) { shop in
                    ShopRow(shop: shop)
                        .onTapGesture { activeSheet = .shop(shop) }
                }
            }
            .padding()
        }
    }

    private var resultsHeader: some View {
        HStack {
            Text("\(store.visibleShops.count) \(store.visibleShops.count == 1 ? "shop" : "shops")")
                .font(.subheadline.weight(.semibold))
            if store.isLoadingExternal {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Indexing flea markets")
            }
            Spacer()
            Menu {
                Picker("Sort", selection: Binding(
                    get: { store.sortOption },
                    set: { store.setSort($0) }
                )) {
                    ForEach(ShopSort.allCases) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
            } label: {
                Label(store.sortOption.rawValue, systemImage: "arrow.up.arrow.down")
                    .font(.caption)
            }
            .accessibilityLabel("Sort shops, currently \(store.sortOption.rawValue)")
        }
        .padding(.horizontal)
        .padding(.top, 4)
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

struct CustomCategoryChipRow: View {
    @EnvironmentObject var store: ShopStore
    var onOpenFilters: (() -> Void)? = nil

    private var orderedCategories: [ShopTag] {
        store.availableCategories.sorted {
            let left = store.shopCount(for: $0)
            let right = store.shopCount(for: $1)
            if left == right {
                return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            return left > right
        }
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if let onOpenFilters {
                    chip(title: store.activeFilterCount > 0 ? "Filters (\(store.activeFilterCount))" : "Filters",
                         systemImage: "line.3.horizontal.decrease.circle",
                         isActive: store.activeFilterCount > 0,
                         action: onOpenFilters)
                }

                chip(title: "All",
                     systemImage: nil,
                     isActive: store.selectedTagID == nil) {
                    store.selectTag(nil)
                }

                chip(title: "Saved",
                     systemImage: "heart",
                     isActive: store.filterOnlySaved) {
                    store.toggleOnlySaved()
                }

                chip(title: "Visited",
                     systemImage: "mappin.circle",
                     isActive: store.filterOnlyVisited) {
                    store.toggleOnlyVisited()
                }

                chip(title: "Trip",
                     systemImage: "map",
                     isActive: store.filterOnlyTrip) {
                    store.toggleOnlyTrip()
                }

                Divider()
                    .frame(height: 18)
                    .padding(.horizontal, 2)

                ForEach(orderedCategories) { category in
                    let count = store.shopCount(for: category)
                    chip(title: count > 0 ? "\(category.name) \(count)" : category.name,
                         systemImage: nil,
                         isActive: store.selectedTagID == category.id) {
                        store.selectTag(store.selectedTagID == category.id ? nil : category.id)
                    }
                }
            }
            .padding(.horizontal)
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
        .contentShape(Capsule())
        .onTapGesture(perform: action)
        .accessibilityAddTraits(.isButton)
    }
}
