import SwiftUI

struct FiltersView: View {
    @EnvironmentObject var store: ShopStore
    @Environment(\.dismiss) private var dismiss

    @State private var maxDistanceKm = 0
    @State private var requirePhone = false
    @State private var requireWebsite = false
    @State private var onlyCustom = false
    @State private var sort: ShopSort = .distance

    private let distanceOptions = [1, 5, 10, 25, 50, 100]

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

                Section("Distance") {
                    Picker("Max distance", selection: $maxDistanceKm) {
                        Text("Any").tag(0)
                        ForEach(distanceOptions, id: \.self) { km in
                            Text("\(km) km").tag(km)
                        }
                    }
                }

                Section("Requirements") {
                    Toggle("Has phone number", isOn: $requirePhone)
                    Toggle("Has website", isOn: $requireWebsite)
                    Toggle("Only my added shops", isOn: $onlyCustom)
                }

                Section {
                    Button("Reset Filters", role: .destructive) {
                        maxDistanceKm = 0
                        requirePhone = false
                        requireWebsite = false
                        onlyCustom = false
                        sort = .distance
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
                        store.applyFilters(maxDistanceKm: maxDistanceKm,
                                           requirePhone: requirePhone,
                                           requireWebsite: requireWebsite,
                                           onlyCustom: onlyCustom,
                                           sort: sort)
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
                sort = store.sortOption
            }
        }
    }
}
