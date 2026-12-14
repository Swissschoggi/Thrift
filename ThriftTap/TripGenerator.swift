import SwiftUI
import MapKit
import CoreLocation

struct TripPreferences: Sendable {
    var areaLabel: String
    var latitude: Double
    var longitude: Double
    var radiusKm: Int
    var categoryIDs: Set<String>
    var keyword: String
    var priceTier: ShopPriceTier?
    var amenityIDs: Set<String>
    var maxStops: Int
    var startAtUserLocation: Bool
    var day: Date

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

enum TripPlanner {

    private struct Candidate: Sendable {
        var shop: Shop
        var categoryIDs: Set<String>
        var isVerifiedThrift: Bool
        var sourceBoost: Double
    }

    @MainActor
    static func generate(preferences: TripPreferences,
                         store: ShopStore,
                         userLocation: CLLocation?,
                         includeRemoteResults: Bool = true) async -> [Shop] {
        let center = preferences.coordinate
        let radiusMeters = CLLocationDistance(max(preferences.radiusKm, 1)) * 1000

        var candidates: [String: Candidate] = [:]

        func merge(_ candidate: Candidate) {
            if var existing = candidates[candidate.shop.id] {
                existing.categoryIDs.formUnion(candidate.categoryIDs)
                existing.sourceBoost = max(existing.sourceBoost, candidate.sourceBoost)
                existing.isVerifiedThrift = existing.isVerifiedThrift || candidate.isVerifiedThrift
                if existing.shop.address.isEmpty {
                    existing.shop = candidate.shop
                }
                candidates[candidate.shop.id] = existing
            } else {
                candidates[candidate.shop.id] = candidate
            }
        }

        // Known shops (community, OSM index, custom, current search, saved, trip).
        let known = store.customShops
            + store.communityShops
            + store.externalShops
            + store.shops
            + store.savedShops
            + store.tripShops

        for shop in known {
            var categories = Set(store.categories(for: shop).map(\.id))
            let consensus = store.consensus(for: shop)
            for item in consensus.topCategories where item.confidence >= 0.4 {
                categories.insert(item.id)
            }
            categories.formUnion(inferredCategories(for: shop))

            merge(Candidate(shop: shop,
                            categoryIDs: categories,
                            isVerifiedThrift: true,
                            sourceBoost: store.isCommunityShop(shop) ? 1.5 : 1.0))
        }

        if includeRemoteResults {
            let region = MKCoordinateRegion(center: center,
                                            latitudinalMeters: radiusMeters * 2.2,
                                            longitudinalMeters: radiusMeters * 2.2)

            // Start the optional OSM lookup alongside MapKit instead of waiting for it.
            async let osmResultsTask = fetchOSMShops(
                latitude: center.latitude,
                longitude: center.longitude,
                radiusMeters: radiusMeters
            )

            // MapKit search for the categories the user actually wants to shop.
            let queries = searchQueries(for: preferences.categoryIDs,
                                        keyword: preferences.keyword)
            let localResults = await withTaskGroup(of: [Candidate].self) { group in
                for query in queries {
                    group.addTask {
                        await search(query: query, region: region)
                    }
                }

                var collected: [Candidate] = []
                for await results in group {
                    collected.append(contentsOf: results)
                }
                return collected
            }

            for candidate in localResults {
                merge(candidate)
            }

            if let results = await osmResultsTask {
                for result in results {
                    let categories = Set(result.categoryIDs).union(inferredCategories(for: result.shop))
                    merge(Candidate(shop: result.shop,
                                    categoryIDs: categories,
                                    isVerifiedThrift: true,
                                    sourceBoost: 1.4))
                }
            }
        }

        // Filter by area, relevance, and stated price tier.
        let centerLocation = CLLocation(latitude: center.latitude, longitude: center.longitude)
        var relevant: [(candidate: Candidate, score: Double)] = []

        for candidate in candidates.values {
            let shop = candidate.shop
            let distance = shop.distance(from: centerLocation)
            guard distance <= radiusMeters else { continue }
            guard shop.schedule?.isClosed(on: preferences.day) != true else { continue }

            let consensus = store.consensus(for: shop)
            let keyword = preferences.keyword.trimmingCharacters(in: .whitespacesAndNewlines)
            let keywordMatch = !keyword.isEmpty && (
                shop.name.localizedCaseInsensitiveContains(keyword)
                || shop.address.localizedCaseInsensitiveContains(keyword)
            )

            if preferences.categoryIDs.isEmpty {
                guard candidate.isVerifiedThrift
                        || ShopClassifier.isEstablishedThrift(shop)
                        || keywordMatch else {
                    continue
                }
            } else {
                let direct = preferences.categoryIDs.intersection(candidate.categoryIDs)
                let consensusMatch = preferences.categoryIDs.contains {
                    consensus.categoryConfidence($0) >= 0.5
                }
                guard !direct.isEmpty || consensusMatch || keywordMatch else { continue }
            }

            if let tier = preferences.priceTier,
               let dominant = consensus.dominantPriceTier,
               dominant != tier {
                continue
            }

            var score = candidate.sourceBoost

            if keywordMatch {
                score += 3.0
            }

            if !preferences.categoryIDs.isEmpty {
                score += Double(preferences.categoryIDs.intersection(candidate.categoryIDs).count) * 2.2
                score += preferences.categoryIDs.reduce(0) { partial, id in
                    partial + (consensus.categoryConfidence(id) >= 0.5 ? 1.2 : 0)
                }
            }

            if let tier = preferences.priceTier, consensus.dominantPriceTier == tier {
                score += 1.6
            }

            for amenity in preferences.amenityIDs {
                if consensus.amenityConfidence(amenity) >= 0.5 {
                    score += 1.8
                } else if consensus.reportCount > 0 {
                    score -= 0.7
                }
            }

            if let rating = consensus.ratingAverage {
                score += (rating - 3.0) * 0.5
            }

            if store.isSaved(shop) { score += 1.5 }
            if store.isCheckedIn(shop) { score += 0.6 }

            score -= (distance / max(radiusMeters, 1)) * 1.5

            relevant.append((candidate, score))
        }

        guard !relevant.isEmpty else { return [] }

        // Greedy route-aware selection: repeatedly take the best remaining shop,
        // favouring high relevance but not zig-zagging across the whole area.
        let start = preferences.startAtUserLocation
            ? (userLocation?.coordinate ?? center)
            : center

        var remaining = relevant
        var ordered: [Shop] = []
        var previous = CLLocation(latitude: start.latitude, longitude: start.longitude)

        while ordered.count < max(preferences.maxStops, 1), !remaining.isEmpty {
            let bestIndex = remaining.indices.max { lhs, rhs in
                routeValue(remaining[lhs], from: previous, radiusMeters: radiusMeters)
                    < routeValue(remaining[rhs], from: previous, radiusMeters: radiusMeters)
            } ?? remaining.startIndex

            let picked = remaining.remove(at: bestIndex).candidate.shop
            ordered.append(picked)
            previous = CLLocation(latitude: picked.latitude, longitude: picked.longitude)
        }

        return TripRouteOptimizer.optimize(ordered, startingAt: start)
    }

    private static func fetchOSMShops(latitude: Double,
                                      longitude: Double,
                                      radiusMeters: CLLocationDistance) async -> [OSMShopResult]? {
        let fetch = Task {
            try await OpenStreetMapService.shared.fetchSecondHandShops(
                latitude: latitude,
                longitude: longitude,
                radiusMeters: radiusMeters
            )
        }
        let timeout = Task {
            try await Task.sleep(nanoseconds: 8_000_000_000)
            fetch.cancel()
        }
        defer { timeout.cancel() }
        return try? await fetch.value
    }

    private static func routeValue(_ entry: (candidate: Candidate, score: Double),
                                   from previous: CLLocation,
                                   radiusMeters: CLLocationDistance) -> Double {
        let distance = CLLocation(latitude: entry.candidate.shop.latitude,
                                  longitude: entry.candidate.shop.longitude)
            .distance(from: previous)
        return entry.score - (distance / max(radiusMeters, 1)) * 2.0
    }

    private static func search(query: String,
                               region: MKCoordinateRegion) async -> [Candidate] {
        await withCheckedContinuation { continuation in
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = query
            request.region = region
            request.resultTypes = .pointOfInterest

            MKLocalSearch(request: request).start { response, _ in
                let candidates = (response?.mapItems ?? []).compactMap { item -> Candidate? in
                    guard let shop = Shop(mapItem: item) else { return nil }
                    return Candidate(shop: shop,
                                     categoryIDs: inferredCategories(for: shop),
                                     isVerifiedThrift: ShopClassifier.isEstablishedThrift(shop),
                                     sourceBoost: 0.5)
                }
                continuation.resume(returning: candidates)
            }
        }
    }

    private static let categoryQueries: [String: [String]] = [
        "menswear": ["mens thrift store", "mens second hand clothing"],
        "womenswear": ["womens thrift store", "womens second hand clothing"],
        "vintage": ["vintage store", "second hand store"],
        "furniture": ["thrift furniture store", "used furniture"],
        "home": ["thrift home goods", "used home decor"],
        "records": ["used record store", "vinyl shop"],
        "books": ["used bookstore", "second hand books"],
        "electronics": ["used electronics store", "second hand electronics"],
        "kids": ["childrens thrift store", "used kids clothes"],
        "accessories": ["second hand accessories", "vintage accessories"],
        "shoes": ["used shoe store", "second hand shoes"],
        "flea": ["flea market", "swap meet"],
        "consignment": ["consignment shop"],
        "charity": ["charity shop", "thrift store"]
    ]

    private static func searchQueries(for categoryIDs: Set<String>,
                                      keyword: String) -> [String] {
        var queries: [String] = []
        func add(_ query: String) {
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !queries.contains(trimmed) else { return }
            queries.append(trimmed)
        }

        add("thrift store")
        add("second hand shop")
        add("flea market")

        let trimmedKeyword = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedKeyword.isEmpty {
            add("\(trimmedKeyword) thrift")
            add("\(trimmedKeyword) second hand")
        }

        for id in categoryIDs.sorted() {
            for query in categoryQueries[id] ?? [] {
                add(query)
            }
        }

        return Array(queries.prefix(10))
    }

    private static let categoryKeywords: [String: [String]] = [
        "menswear": ["men's", "mens", "menswear", "men "],
        "womenswear": ["women's", "womens", "womenswear", "women "],
        "vintage": ["vintage", "retro", "second hand", "secondhand", "thrift"],
        "furniture": ["furniture", "sofa", "chair", "desk", "table"],
        "home": ["home", "houseware", "kitchen", "decor"],
        "records": ["record", "vinyl", "music"],
        "books": ["book", "library"],
        "electronics": ["electronic", "computer", "console", "game", "tech"],
        "kids": ["kids", "children", "baby", "toy"],
        "accessories": ["accessor", "jewel", "bag", "hat", "scarf"],
        "shoes": ["shoe", "sneaker", "boot", "footwear"],
        "flea": ["flea", "market", "swap meet"],
        "consignment": ["consignment"],
        "charity": ["charity", "goodwill", "salvation", "oxfam"]
    ]

    static func inferredCategories(for shop: Shop) -> Set<String> {
        let haystack = (shop.name + " " + shop.address).lowercased()
        var result = Set<String>()

        for (id, keywords) in categoryKeywords {
            if keywords.contains(where: { haystack.contains($0) }) {
                result.insert(id)
            }
        }

        return result
    }
}

struct TripGeneratorView: View {
    @EnvironmentObject private var store: ShopStore
    @EnvironmentObject private var location: LocationStore
    @Environment(\.dismiss) private var dismiss

    @State private var areaCoordinate: CLLocationCoordinate2D?
    @State private var areaLabel = ""
    @State private var radiusKm = 25
    @State private var keyword = ""
    @State private var selectedCategories: Set<String> = []
    @State private var selectedAmenities: Set<String> = []
    @State private var priceTier: ShopPriceTier?
    @State private var maxStops = 5
    @State private var startAtUserLocation = false
    @State private var tripDay = Date()
    @State private var showingAreaPicker = false
    @State private var isGenerating = false
    @State private var generatedShops: [Shop] = []
    @State private var errorMessage: String?
    @State private var appliedPreferences: TripPreferences?

    private let radiusOptions = [5, 10, 25, 50, 100, 150]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    areaCard
                    categoryCard
                    preferencesCard
                    generateButton

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .padding(.horizontal, 4)
                    }

                    if !generatedShops.isEmpty {
                        resultsCard
                    }
                }
                .padding(18)
            }
            .background(TTBackground())
            .toolbarBackground(.hidden, for: .navigationBar)
            .navigationTitle("Generate a Trip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .sheet(isPresented: $showingAreaPicker) {
                LocationPickerView(
                    coordinate: $areaCoordinate,
                    address: $areaLabel,
                    initialCoordinate: areaCoordinate ?? location.searchCenter ?? location.userLocation?.coordinate,
                    onSelect: { coordinate, label in
                        areaCoordinate = coordinate
                        if !label.isEmpty {
                            areaLabel = label
                        }
                    }
                )
            }
            .onAppear(perform: primeDefaults)
        }
    }

    private var areaCard: some View {
        TTCard {
            VStack(alignment: .leading, spacing: 12) {
                TTSectionHeader(title: "Area",
                                subtitle: "Generate stops inside this search area")

                Button {
                    Haptics.tap()
                    showingAreaPicker = true
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "mappin.and.ellipse")
                            .foregroundStyle(TTTheme.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(areaLabel.isEmpty ? "Choose an area" : areaLabel)
                                .foregroundStyle(TTTheme.ink)
                                .lineLimit(2)
                            Text(areaCoordinate == nil ? "Around your current location" : "Tap to change")
                                .font(.caption)
                                .foregroundStyle(TTTheme.subtleInk)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(TTTheme.subtleInk)
                    }
                }
                .buttonStyle(TTPressableStyle(scale: 0.98))

                Picker("Radius", selection: $radiusKm) {
                    ForEach(radiusOptions, id: \.self) { km in
                        Text("\(km) km").tag(km)
                    }
                }
                .pickerStyle(.segmented)

                TTToggleRow(title: "Start from my location",
                            systemImage: "location.fill",
                            isOn: $startAtUserLocation)
                    .font(.subheadline)
            }
        }
    }

    private var categoryCard: some View {
        TTCard {
            VStack(alignment: .leading, spacing: 12) {
                TTSectionHeader(title: "What do you want to shop?",
                                subtitle: "Pick categories, search for an item, or leave both empty")

                TTSearchField(placeholder: "e.g. lamps, denim, vinyl", text: $keyword)

                TTFlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(store.availableCategories) { category in
                        TTPill(category.name,
                               isSelected: selectedCategories.contains(category.id)) {
                            toggleCategory(category.id)
                        }
                    }
                }
            }
        }
    }

    private var preferencesCard: some View {
        TTCard {
            VStack(alignment: .leading, spacing: 14) {
                TTSectionHeader(title: "Trip preferences")

                DatePicker("Day",
                           selection: $tripDay,
                           displayedComponents: .date)
                    .font(.subheadline)

                Stepper(value: $maxStops, in: 2...12) {
                    HStack {
                        Label("Stops", systemImage: "mappin.circle")
                        Spacer()
                        Text("\(maxStops)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(TTTheme.accent)
                    }
                    .font(.subheadline)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Budget")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(TTTheme.subtleInk)

                    TTFlowLayout(spacing: 8, lineSpacing: 8) {
                        TTPill("Any", isSelected: priceTier == nil) {
                            priceTier = nil
                        }

                        ForEach(ShopPriceTier.allCases) { tier in
                            TTPill("\(tier.symbol) \(tier.rawValue)",
                                   isSelected: priceTier == tier) {
                                priceTier = priceTier == tier ? nil : tier
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Nice to have")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(TTTheme.subtleInk)

                    TTFlowLayout(spacing: 8, lineSpacing: 8) {
                        ForEach(ShopAmenity.presets) { amenity in
                            TTPill(amenity.name,
                                   systemImage: amenity.icon,
                                   isSelected: selectedAmenities.contains(amenity.id)) {
                                toggleAmenity(amenity.id)
                            }
                        }
                    }
                }
            }
        }
    }

    private var generateButton: some View {
        Button(action: generate) {
            HStack(spacing: 8) {
                if isGenerating {
                    ProgressView().tint(.white)
                } else {
                    Image(systemName: "wand.and.stars")
                }
                Text(isGenerating ? "Building your route…" : (generatedShops.isEmpty ? "Generate Trip" : "Generate Another"))
            }
        }
        .buttonStyle(TTPrimaryButtonStyle())
        .disabled(isGenerating)
    }

    private var resultsCard: some View {
        TTCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    TTSectionHeader(title: "Suggested route",
                                    subtitle: "\(generatedShops.count) stops")
                    Spacer()
                    if let appliedPreferences {
                        Text("\(appliedPreferences.radiusKm) km")
                            .font(.caption)
                            .foregroundStyle(TTTheme.subtleInk)
                    }
                }

                ForEach(Array(generatedShops.enumerated()), id: \.element.id) { index, shop in
                    HStack(alignment: .top, spacing: 10) {
                        Text("\(index + 1)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(TTTheme.accent))

                        VStack(alignment: .leading, spacing: 2) {
                            Text(shop.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(TTTheme.ink)
                            if !shop.address.isEmpty {
                                Text(shop.address)
                                    .font(.caption)
                                    .foregroundStyle(TTTheme.subtleInk)
                                    .lineLimit(2)
                            }
                        }

                        Spacer()

                        Text(store.distanceText(for: shop))
                            .font(.caption)
                            .foregroundStyle(TTTheme.subtleInk)
                    }
                }

                Button {
                    guard let appliedPreferences else { return }
                    store.applyGeneratedTrip(generatedShops,
                                             areaLabel: appliedPreferences.areaLabel)
                    dismiss()
                } label: {
                    Label("Use This Trip", systemImage: "checkmark.circle.fill")
                }
                .buttonStyle(TTPrimaryButtonStyle())
            }
        }
    }

    private func primeDefaults() {
        if areaCoordinate == nil {
            if let center = location.searchCenter {
                areaCoordinate = center
                areaLabel = location.searchCenterLabel ?? "Selected area"
            } else if let userCoordinate = location.userLocation?.coordinate {
                areaCoordinate = userCoordinate
                areaLabel = "Near me"
            }
        }

        if radiusKm == 25 {
            radiusKm = store.searchRadiusKm
        }

        if selectedCategories.isEmpty, let selectedTagID = store.selectedTagID {
            selectedCategories.insert(selectedTagID)
        }
    }

    private func toggleCategory(_ id: String) {
        Haptics.tap()
        if selectedCategories.contains(id) {
            selectedCategories.remove(id)
        } else {
            selectedCategories.insert(id)
        }
    }

    private func toggleAmenity(_ id: String) {
        Haptics.tap()
        if selectedAmenities.contains(id) {
            selectedAmenities.remove(id)
        } else {
            selectedAmenities.insert(id)
        }
    }

    private func generate() {
        guard let coordinate = areaCoordinate
                ?? location.searchCenter
                ?? location.userLocation?.coordinate else {
            errorMessage = "Choose an area first."
            return
        }

        let preferences = TripPreferences(
            areaLabel: areaLabel.isEmpty ? "Selected area" : areaLabel,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            radiusKm: radiusKm,
            categoryIDs: selectedCategories,
            keyword: keyword,
            priceTier: priceTier,
            amenityIDs: selectedAmenities,
            maxStops: maxStops,
            startAtUserLocation: startAtUserLocation,
            day: tripDay
        )

        isGenerating = true
        errorMessage = nil
        let userLocation = location.userLocation

        Task {
            let shops = await TripPlanner.generate(preferences: preferences,
                                                   store: store,
                                                   userLocation: userLocation)
            await MainActor.run {
                isGenerating = false
                generatedShops = shops
                appliedPreferences = preferences

                if shops.isEmpty {
                    errorMessage = "No shops matched those choices. Try a larger radius or fewer preferences."
                }
            }
        }
    }
}
