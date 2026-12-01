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
    @State private var sort: ShopSort = .distance
    @State private var minRating = 0
    @State private var priceTier: ShopPriceTier?
    @State private var selectedAmenities: Set<String> = []
    @State private var selectedCategoryID: String?

    private let distanceOptions = [1, 5, 10, 25, 50, 100]

    private func amenityBinding(_ amenity: ShopAmenity) -> Binding<Bool> {
        Binding(
            get: { selectedAmenities.contains(amenity.id) },
            set: { isOn in
                if isOn {
                    selectedAmenities.insert(amenity.id)
                } else {
                    selectedAmenities.remove(amenity.id)
                }
            }
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Sort") {
                    Picker("Sort by", selection: $sort) {
                        ForEach(ShopSort.allCases) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                }

                Section("Category") {
                    Picker("Category", selection: $selectedCategoryID) {
                        Text("Any").tag(Optional<String>.none)
                        ForEach(store.availableCategories) { category in
                            Text("\(category.name) (\(store.shopCount(for: category)))")
                                .tag(Optional(category.id))
                        }
                    }
                }

                Section("Distance") {
                    Picker("Max distance", selection: $maxDistanceKm) {
                        Text("Any").tag(0)
                        ForEach(distanceOptions, id: \.self) { km in
                            Text("\(km) km").tag(km)
                        }
                    }
                }

                Section("Price & Rating") {
                    Picker("Price range", selection: $priceTier) {
                        Text("Any").tag(Optional<ShopPriceTier>.none)
                        ForEach(ShopPriceTier.allCases) { tier in
                            Text("\(tier.symbol) \(tier.rawValue)").tag(Optional(tier))
                        }
                    }

                    Picker("Minimum rating", selection: $minRating) {
                        Text("Any").tag(0)
                        ForEach(1...5, id: \.self) { value in
                            Text("\(value)+ star\(value == 1 ? "" : "s")").tag(value)
                        }
                    }
                }

                Section("Amenities") {
                    ForEach(ShopAmenity.presets) { amenity in
                        Toggle(isOn: amenityBinding(amenity)) {
                            Label(amenity.name, systemImage: amenity.icon)
                        }
                    }
                }

                Section("Requirements") {
                    Toggle("Has phone number", isOn: $requirePhone)
                    Toggle("Has website", isOn: $requireWebsite)
                    Toggle("Only my added shops", isOn: $onlyCustom)
                }

                Section("My Shops") {
                    Toggle("Only saved", isOn: $onlySaved)
                    Toggle("Only visited", isOn: $onlyVisited)
                    Toggle("Only in my trip", isOn: $onlyTrip)
                }

                Section {
                    Button("Reset Filters", role: .destructive) {
                        maxDistanceKm = 0
                        requirePhone = false
                        requireWebsite = false
                        onlyCustom = false
                        onlySaved = false
                        onlyVisited = false
                        onlyTrip = false
                        sort = .distance
                        minRating = 0
                        priceTier = nil
                        selectedAmenities = []
                        selectedCategoryID = nil
                    }
                }
            }
            .navigationTitle("Filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        store.selectTag(selectedCategoryID)
                        store.applyFilters(maxDistanceKm: maxDistanceKm,
                                           requirePhone: requirePhone,
                                           requireWebsite: requireWebsite,
                                           onlyCustom: onlyCustom,
                                           onlySaved: onlySaved,
                                           onlyVisited: onlyVisited,
                                           onlyTrip: onlyTrip,
                                           sort: sort,
                                           minRating: minRating,
                                           priceTier: priceTier,
                                           amenities: Array(selectedAmenities))
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                maxDistanceKm = store.filterMaxDistanceKm
                requirePhone = store.filterRequirePhone
                requireWebsite = store.filterRequireWebsite
                onlyCustom = store.filterOnlyCustom
                onlySaved = store.filterOnlySaved
                onlyVisited = store.filterOnlyVisited
                onlyTrip = store.filterOnlyTrip
                sort = store.sortOption
                minRating = store.filterMinRating
                priceTier = store.filterPriceTier
                selectedAmenities = Set(store.filterAmenities)
                selectedCategoryID = store.selectedTagID
            }
        }
    }
}
