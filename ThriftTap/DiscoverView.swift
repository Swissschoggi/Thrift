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
        case tripGenerator
        case photoFeed
        case boards
        case lists
        case settings
        case searchArea
        case login
        case account
        case events

        var id: String {
            switch self {
            case .shop(let shop): return "shop-\(shop.id)"
            case .addShop: return "add"
            case .filters: return "filters"
            case .trip: return "trip"
            case .tripGenerator: return "tripGenerator"
            case .photoFeed: return "photoFeed"
            case .boards: return "boards"
            case .lists: return "lists"
            case .settings: return "settings"
            case .searchArea: return "searchArea"
            case .login: return "login"
            case .account: return "account"
            case .events: return "events"
            }
        }
    }

    @EnvironmentObject var store: ShopStore
    @EnvironmentObject var location: LocationStore
    @EnvironmentObject var session: UserSession
    @Environment(\.openURL) private var openURL
    @AppStorage("thrifttap.onboardingComplete") private var onboardingComplete = false

    @State private var activeSheet: ActiveSheet?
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

                CustomCategoryChipRow(onOpenFilters: { activeSheet = .filters },
                                      onOpenEvents: { activeSheet = .events })
                    .padding(.vertical, 6)

                if store.wishlistMatchShopCount > 0 {
                    wishlistMatchBanner
                        .padding(.bottom, 4)
                }

                eventsEntry
                    .padding(.bottom, 4)

                content
                    .refreshable {
                        store.searchNearby()
                        store.syncCommunity()
                        store.syncEvents(force: true)
                        store.syncReports(for: store.visibleShops, force: true)
                    }
            }
                .background(TTBackground())
                .toolbarBackground(.hidden, for: .navigationBar)
                .navigationTitle("Thrift")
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
                    case .tripGenerator:
                        TripGeneratorView()
                    case .photoFeed:
                        PhotoFeedView()
                    case .boards:
                        BoardsView()
                    case .lists:
                        ListsView()
                    case .settings:
                        SettingsView()
                    case .searchArea:
                        LocationPickerView(
                            coordinate: $searchAreaCoordinate,
                            address: $searchAreaLabel,
                            initialCoordinate: location.searchCenter ?? location.userLocation?.coordinate,
                            onSelect: { coordinate, label in
                                store.setSearchCenter(coordinate: coordinate, label: label)
                            }
                        )
                    case .login:
                        LoginView()
                    case .account:
                        AccountView()
                    case .events:
                        EventsView()
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            activeSheet = .searchArea
                        } label: {
                            Image(systemName: "mappin.and.ellipse")
                        }
                        .accessibilityLabel("Search a different area")
                    }
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            activeSheet = .events
                        } label: {
                            Image(systemName: "calendar")
                        }
                        .accessibilityLabel("Pop-ups and events")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            activeSheet = session.isLoggedIn ? .addShop : .login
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
                    store.syncEvents()
                    updateSearchRegion()
                }
                .onChange(of: store.searchText) { _, newValue in
                    placeSearch.updateQuery(newValue)
                }
                .onChange(of: location.locationVersion) { _, _ in
                    updateSearchRegion()
                }
                .onChange(of: location.searchCenterVersion) { _, _ in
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
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(TTTheme.accent)

            TextField("Search thrift, vintage, flea markets…", text: $store.searchText)
                .focused($searchFocused)
                .submitLabel(.search)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .foregroundStyle(TTTheme.ink)
                .onSubmit {
                    store.recordSearch(store.searchText)
                    searchFocused = false
                    placeSearch.clearResults()
                }

            if !store.searchText.isEmpty {
                Button {
                    Haptics.tap()
                    store.searchText = ""
                    placeSearch.clearResults()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(TTTheme.subtleInk)
                }
                .buttonStyle(TTPressableStyle(scale: 0.85))
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(TTTheme.paper, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .strokeBorder(searchFocused ? TTTheme.accent.opacity(0.55) : TTTheme.stroke,
                              lineWidth: searchFocused ? 1.6 : 1)
        )
        .shadow(color: .black.opacity(0.06), radius: 12, x: 0, y: 6)
        .padding(.horizontal)
        .padding(.top, 8)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: searchFocused)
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
                                .foregroundStyle(TTTheme.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(result.title)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(TTTheme.ink)
                                Text(result.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(TTTheme.subtleInk)
                                    .lineLimit(1)
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                    }
                    .buttonStyle(TTPressableStyle(scale: 0.98))

                    Rectangle()
                        .fill(TTTheme.stroke)
                        .frame(height: 1)
                        .padding(.leading, 40)
                }
            }
        }
        .frame(maxHeight: 240)
        .background(TTTheme.paper)
        .overlay(alignment: .bottom) {
            Rectangle().fill(TTTheme.stroke).frame(height: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(TTTheme.stroke, lineWidth: 1)
        )
        .padding(.horizontal)
        .padding(.top, 6)
    }

    private var recentSearchesBar: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(store.recentSearches, id: \.self) { text in
                        TTPill(text, systemImage: "clock.arrow.circlepath") {
                            Haptics.tap()
                            store.runSearch(text)
                            searchFocused = false
                        }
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
            .accessibilityLabel("Clear recent searches")
        }
        .padding(.vertical, 6)
    }

    private var searchPrompt: some View {
        ScrollView {
            VStack(spacing: 18) {
                TTEmptyState(icon: "binoculars.fill",
                             title: "Find thrift near you",
                             message: "Search for a shop, a neighborhood, or something you're hunting for.") {
                    VStack(spacing: 10) {
                        Button {
                            searchFocused = true
                        } label: {
                            Label("Start Searching", systemImage: "magnifyingglass")
                        }
                        .buttonStyle(TTPrimaryButtonStyle())

                        Button {
                            Haptics.tap()
                            store.runSearch("thrift")
                        } label: {
                            Label("Find Thrift Nearby", systemImage: "location.fill")
                        }
                        .buttonStyle(TTSecondaryButtonStyle())
                    }
                    .padding(.top, 4)
                }

                if !store.recentSearches.isEmpty {
                    TTCard {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                TTSectionHeader(title: "Recent searches")
                                Spacer()
                                Button("Clear") {
                                    Haptics.tap()
                                    store.clearRecentSearches()
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(TTTheme.accent)
                            }

                            ForEach(store.recentSearches, id: \.self) { text in
                                Button {
                                    Haptics.tap()
                                    store.runSearch(text)
                                    searchFocused = false
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: "clock.arrow.circlepath")
                                            .foregroundStyle(TTTheme.accent)
                                        Text(text)
                                            .foregroundStyle(TTTheme.ink)
                                        Spacer()
                                        Image(systemName: "arrow.up.left")
                                            .font(.caption)
                                            .foregroundStyle(TTTheme.subtleInk)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(TTPressableStyle(scale: 0.98))
                            }
                        }
                    }
                    .padding(.horizontal, 18)
                }
            }
            .padding(.top, 24)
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

    @ViewBuilder
    private var content: some View {
        if location.authorizationStatus == .denied || location.authorizationStatus == .restricted {
            if store.visibleShops.isEmpty && location.searchCenter == nil {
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
                TTEmptyState(icon: "location.slash",
                             title: "Location unavailable",
                             message: error) {
                    VStack(spacing: 10) {
                        Button("Try Again") { store.start() }
                            .buttonStyle(TTPrimaryButtonStyle())
                        Button("Search an Area") { activeSheet = .searchArea }
                            .buttonStyle(TTSecondaryButtonStyle())
                    }
                    .padding(.top, 4)
                }
            } else {
                TTLoadingView(message: "Getting your location…")
            }
        } else if store.isLoading && store.visibleShops.isEmpty {
            TTLoadingView(message: "Finding thrift stores near you…")
        } else if store.visibleShops.isEmpty
                    && store.hasSearched
                    && !store.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            TTEmptyState(icon: "magnifyingglass",
                         title: "No shops found",
                         message: store.errorMessage ?? "Try a different search or adjust your filters.") {
                VStack(spacing: 10) {
                    Button("Add a Shop") { activeSheet = .addShop }
                        .buttonStyle(TTPrimaryButtonStyle())
                    if store.selectedTagID != nil {
                        Button("Show All") { store.selectTag(nil) }
                            .buttonStyle(TTSecondaryButtonStyle())
                    }
                    if store.hasActiveFilters {
                        Button("Clear Filters") { store.resetFilters() }
                            .buttonStyle(TTSecondaryButtonStyle())
                    }
                    Button("Search Again") { store.searchNearby() }
                        .buttonStyle(TTSecondaryButtonStyle())
                }
                .padding(.top, 4)
            }
        } else if store.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && store.visibleShops.isEmpty {
            searchPrompt
        } else {
            resultsList
        }
    }

    private var wishlistMatchBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .foregroundStyle(TTTheme.accent)

            VStack(alignment: .leading, spacing: 2) {
                Text("\(store.wishlistMatchShopCount) shop\(store.wishlistMatchShopCount == 1 ? "" : "s") match your wishlist")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(TTTheme.ink)
                if !wishlistMatchSummary.isEmpty {
                    Text(wishlistMatchSummary)
                        .font(.caption2)
                        .foregroundStyle(TTTheme.subtleInk)
                        .lineLimit(1)
                }
            }

            Spacer()
        }
        .padding(10)
        .background(TTTheme.accentSoft,
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.horizontal)
    }

    @ViewBuilder
    private var eventsEntry: some View {
        if let featuredEvent = store.featuredEvent {
            eventBanner(featuredEvent)
        } else {
            eventsDiscoverCard
        }
    }

    private var eventsDiscoverCard: some View {
        Button {
            Haptics.tap()
            activeSheet = .events
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "calendar.badge.plus")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(TTTheme.accent)
                    .frame(width: 30, height: 30)
                    .background(TTTheme.accentSoft, in: Circle())

                VStack(alignment: .leading, spacing: 1) {
                    Text("Pop-ups & events")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(TTTheme.ink)
                    Text("Flea markets, sales and one-day pop-ups")
                        .font(.caption2)
                        .foregroundStyle(TTTheme.subtleInk)
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                Text("Add one")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(TTTheme.accent)

                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(TTTheme.subtleInk)
            }
            .padding(10)
            .background(TTTheme.paper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(TTTheme.stroke, lineWidth: 1)
            )
        }
        .buttonStyle(TTPressableStyle(scale: 0.98))
        .padding(.horizontal)
        .accessibilityLabel("Pop-ups and events. Add one or browse what's happening.")
    }

    private func eventBanner(_ event: ShopEvent) -> some View {
        Button {
            Haptics.tap()
            activeSheet = .events
        } label: {
            HStack(spacing: 10) {
                Image(systemName: event.kind.icon)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(TTTheme.accent)
                    .frame(width: 30, height: 30)
                    .background(TTTheme.accentSoft, in: Circle())

                VStack(alignment: .leading, spacing: 1) {
                    Text(event.isLive ? "Happening now" : "Coming up")
                        .font(.caption2.weight(.bold))
                        .tracking(0.4)
                        .foregroundStyle(TTTheme.accent)
                    Text(event.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(TTTheme.ink)
                        .lineLimit(1)
                    Text("\(event.dateRangeText) · \(event.locationName)")
                        .font(.caption2)
                        .foregroundStyle(TTTheme.subtleInk)
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                if store.activeEvents.count > 1 {
                    Text("\(store.activeEvents.count)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(TTTheme.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(TTTheme.accentSoft, in: Capsule(style: .continuous))
                }

                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(TTTheme.subtleInk)
            }
            .padding(10)
            .background(TTTheme.paper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(TTTheme.stroke, lineWidth: 1)
            )
        }
        .buttonStyle(TTPressableStyle(scale: 0.98))
        .padding(.horizontal)
        .accessibilityLabel("Pop-ups and events. \(event.title). \(event.dateRangeText)")
    }

    private var wishlistMatchSummary: String {
        let titles = Array(Set(store.wishlistMatches.values.flatMap { $0 }.map(\.title)))
            .sorted()
        return titles.prefix(2).joined(separator: " · ")
    }

    private var resultsList: some View {
        ScrollView {
            if location.searchCenter != nil {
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
                        .transition(.opacity.combined(with: .scale(scale: 0.98)))
                }
            }
            .padding()
            .animation(.spring(response: 0.45, dampingFraction: 0.85),
                       value: store.visibleShops.map(\.id))
        }
    }

    private var resultsHeader: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text("\(store.visibleShops.count) \(store.visibleShops.count == 1 ? "shop" : "shops")")
                    .font(.headline)
                    .foregroundStyle(TTTheme.ink)
                    .contentTransition(.numericText())
                    .animation(.spring(response: 0.4, dampingFraction: 0.8),
                               value: store.visibleShops.count)
                if store.isLoadingExternal {
                    Text("Indexing flea markets…")
                        .font(.caption2)
                        .foregroundStyle(TTTheme.subtleInk)
                }
            }
            Spacer()
            Button {
                if let shop = store.visibleShops.randomElement() {
                    activeSheet = .shop(shop)
                }
            } label: {
                Image(systemName: "sparkles")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(TTTheme.accent)
                    .padding(8)
                    .background(TTTheme.paper, in: Circle())
                    .overlay(Circle().strokeBorder(TTTheme.stroke, lineWidth: 1))
            }
            .buttonStyle(TTPressableStyle(scale: 0.9))
            .accessibilityLabel("Surprise me")

            TTPill(store.sortOption.rawValue, systemImage: "arrow.up.arrow.down") {
                cycleSort()
            }
            .accessibilityLabel("Sort shops, currently \(store.sortOption.rawValue)")
        }
        .padding(.horizontal)
        .padding(.top, 4)
    }

    private func cycleSort() {
        let options = ShopSort.allCases
        guard let index = options.firstIndex(of: store.sortOption) else { return }
        let next = options[(index + 1) % options.count]
        withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
            store.setSort(next)
        }
    }
}

struct LocationPermissionView: View {
    let openSettings: () -> Void

    var body: some View {
        TTEmptyState(icon: "location.slash",
                     title: "Location Needed",
                     message: "Thrift uses your location to find thrift and vintage shops near you. Turn on location access in Settings to continue.") {
            Button("Open Settings", action: openSettings)
                .buttonStyle(TTPrimaryButtonStyle())
                .padding(.top, 4)
        }
    }
}

struct CustomCategoryChipRow: View {
    @EnvironmentObject var store: ShopStore
    var onOpenFilters: (() -> Void)? = nil
    var onOpenEvents: (() -> Void)? = nil

    private var orderedCategories: [(tag: ShopTag, count: Int)] {
        store.availableCategories
            .map { (tag: $0, count: store.shopCount(for: $0)) }
            .sorted {
                if $0.count == $1.count {
                    return $0.tag.name.localizedCaseInsensitiveCompare($1.tag.name) == .orderedAscending
                }
                return $0.count > $1.count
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

                if let onOpenEvents {
                    chip(title: store.activeEvents.isEmpty ? "Events" : "Events \(store.activeEvents.count)",
                         systemImage: "calendar",
                         isActive: false,
                         action: onOpenEvents)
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

                chip(title: "Open now",
                     systemImage: "clock.badge.checkmark",
                     isActive: store.filterOpenNow) {
                    store.toggleOpenNow()
                }

                Divider()
                    .frame(height: 18)
                    .padding(.horizontal, 2)

                ForEach(orderedCategories, id: \.tag.id) { item in
                    let category = item.tag
                    chip(title: item.count > 0 ? "\(category.name) \(item.count)" : category.name,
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
        TTPill(title, systemImage: systemImage, isSelected: isActive, action: action)
    }
}
