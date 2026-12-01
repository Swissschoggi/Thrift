import SwiftUI

struct FiltersView: View {
    @EnvironmentObject var store: ShopStore
    @Environment(\.dismiss) private var dismiss

    @State private var maxDistanceKm = 0
    @State private var requirePhone = false
    @State private var requireWebsite = false
    @State private var onlyCustom = false
    @State private var onlySaved = false
    @State private var onlyVisited = false
    @State private var onlyTrip = false
    @State private var openNow = false
    @State private var sort: ShopSort = .distance
    @State private var minRating = 0
    @State private var priceTier: ShopPriceTier?
    @State private var selectedAmenities: Set<String> = []
    @State private var selectedCategoryID: String?

    private let distanceOptions = [1, 5, 10, 25, 50, 100]

    var body: some View {
        NavigationStack {
            ZStack {
                TTBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        sortSection
                        categorySection
                        distanceSection
                        availabilitySection
                        priceSection
                        ratingSection
                        amenitiesSection
                        requirementsSection
                        myShopsSection
                        resetButton
                    }
                    .padding(18)
                    .padding(.bottom, 110)
                }
            }
            .navigationTitle("Filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .foregroundStyle(TTTheme.accent)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button {
                    apply()
                } label: {
                    Label("Apply Filters", systemImage: "slider.horizontal.3")
                }
                .buttonStyle(TTPrimaryButtonStyle())
                .padding(.horizontal, 18)
                .padding(.top, 10)
                .padding(.bottom, 8)
                .background(.ultraThinMaterial)
            }
            .onAppear(perform: load)
        }
    }

    private var sortSection: some View {
        card(title: "Sort", subtitle: "How results are ordered") {
            TTSegmentedControl(items: ShopSort.allCases,
                               selection: $sort,
                               title: { $0.rawValue })
        }
    }

    private var categorySection: some View {
        card(title: "Reported Category", subtitle: "What most people report") {
            TTFlowLayout(spacing: 8, lineSpacing: 8) {
                TTPill("Any", isSelected: selectedCategoryID == nil) {
                    selectCategory(nil)
                }
                ForEach(store.availableCategories) { category in
                    let count = store.shopCount(for: category)
                    TTPill(count > 0 ? "\(category.name) \(count)" : category.name,
                           isSelected: selectedCategoryID == category.id) {
                        selectCategory(selectedCategoryID == category.id ? nil : category.id)
                    }
                }
            }
        }
    }

    private var distanceSection: some View {
        card(title: "Distance", subtitle: "Maximum distance from your search area") {
            TTFlowLayout(spacing: 8, lineSpacing: 8) {
                TTPill("Any", isSelected: maxDistanceKm == 0) {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.75)) {
                        maxDistanceKm = 0
                    }
                }
                ForEach(distanceOptions, id: \.self) { km in
                    TTPill("\(km) km", isSelected: maxDistanceKm == km) {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.75)) {
                            maxDistanceKm = km
                        }
                    }
                }
            }
        }
    }

    private var availabilitySection: some View {
        card(title: "Availability", subtitle: "Shops with hours that are open right now") {
            TTToggleRow(title: "Open now",
                        systemImage: "clock.badge.checkmark",
                        isOn: $openNow)
        }
    }

    private var priceSection: some View {
        card(title: "Price Range", subtitle: "Majority community report") {
            TTFlowLayout(spacing: 8, lineSpacing: 8) {
                TTPill("Any", isSelected: priceTier == nil) {
                    selectPrice(nil)
                }
                ForEach(ShopPriceTier.allCases) { tier in
                    TTPill("\(tier.symbol) \(tier.rawValue)", isSelected: priceTier == tier) {
                        selectPrice(priceTier == tier ? nil : tier)
                    }
                }
            }
        }
    }

    private var ratingSection: some View {
        card(title: "Minimum Rating", subtitle: "Average rating from community reports") {
            HStack(spacing: 12) {
                TTStarRating(rating: $minRating)
                Spacer()
                Text(minRating == 0 ? "Any" : "\(minRating)+")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(TTTheme.subtleInk)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(TTTheme.accentSoft, in: Capsule(style: .continuous))
            }
        }
    }

    private var amenitiesSection: some View {
        card(title: "Reported Amenities", subtitle: "At least 50% of reports must agree") {
            TTFlowLayout(spacing: 8, lineSpacing: 8) {
                ForEach(ShopAmenity.presets) { amenity in
                    TTPill(amenity.name,
                           systemImage: amenity.icon,
                           isSelected: selectedAmenities.contains(amenity.id)) {
                        Haptics.tap()
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.75)) {
                            if selectedAmenities.contains(amenity.id) {
                                selectedAmenities.remove(amenity.id)
                            } else {
                                selectedAmenities.insert(amenity.id)
                            }
                        }
                    }
                }
            }
        }
    }

    private var requirementsSection: some View {
        card(title: "Requirements", subtitle: "Hard filters") {
            VStack(spacing: 2) {
                TTToggleRow(title: "Has phone number", systemImage: "phone", isOn: $requirePhone)
                separator
                TTToggleRow(title: "Has website", systemImage: "globe", isOn: $requireWebsite)
                separator
                TTToggleRow(title: "Only my added shops", systemImage: "person.crop.circle", isOn: $onlyCustom)
            }
        }
    }

    private var myShopsSection: some View {
        card(title: "My Shops", subtitle: "Limit to your own activity") {
            VStack(spacing: 2) {
                TTToggleRow(title: "Only saved", systemImage: "heart", isOn: $onlySaved)
                separator
                TTToggleRow(title: "Only visited", systemImage: "mappin.circle", isOn: $onlyVisited)
                separator
                TTToggleRow(title: "Only in my trip", systemImage: "map", isOn: $onlyTrip)
            }
        }
    }

    private var resetButton: some View {
        Button {
            Haptics.tap()
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                maxDistanceKm = 0
                requirePhone = false
                requireWebsite = false
                onlyCustom = false
                onlySaved = false
                onlyVisited = false
                onlyTrip = false
                openNow = false
                sort = .distance
                minRating = 0
                priceTier = nil
                selectedAmenities = []
                selectedCategoryID = nil
            }
        } label: {
            Label("Reset All Filters", systemImage: "arrow.counterclockwise")
        }
        .buttonStyle(TTSecondaryButtonStyle())
    }

    private var separator: some View {
        Rectangle()
            .fill(TTTheme.stroke)
            .frame(height: 1)
    }

    private func card<Content: View>(title: String,
                                     subtitle: String,
                                     @ViewBuilder content: () -> Content) -> some View {
        TTCard {
            VStack(alignment: .leading, spacing: 12) {
                TTSectionHeader(title: title, subtitle: subtitle)
                content()
            }
        }
    }

    private func selectCategory(_ id: String?) {
        Haptics.tap()
        withAnimation(.spring(response: 0.32, dampingFraction: 0.75)) {
            selectedCategoryID = id
        }
    }

    private func selectPrice(_ tier: ShopPriceTier?) {
        Haptics.tap()
        withAnimation(.spring(response: 0.32, dampingFraction: 0.75)) {
            priceTier = tier
        }
    }

    private func load() {
        maxDistanceKm = store.filterMaxDistanceKm
        requirePhone = store.filterRequirePhone
        requireWebsite = store.filterRequireWebsite
        onlyCustom = store.filterOnlyCustom
        onlySaved = store.filterOnlySaved
        onlyVisited = store.filterOnlyVisited
        onlyTrip = store.filterOnlyTrip
        openNow = store.filterOpenNow
        sort = store.sortOption
        minRating = store.filterMinRating
        priceTier = store.filterPriceTier
        selectedAmenities = Set(store.filterAmenities)
        selectedCategoryID = store.selectedTagID
    }

    private func apply() {
        store.selectTag(selectedCategoryID)
        store.applyFilters(maxDistanceKm: maxDistanceKm,
                           requirePhone: requirePhone,
                           requireWebsite: requireWebsite,
                           onlyCustom: onlyCustom,
                           onlySaved: onlySaved,
                           onlyVisited: onlyVisited,
                           onlyTrip: onlyTrip,
                           openNow: openNow,
                           sort: sort,
                           minRating: minRating,
                           priceTier: priceTier,
                           amenities: Array(selectedAmenities))
        Haptics.success()
        dismiss()
    }
}
