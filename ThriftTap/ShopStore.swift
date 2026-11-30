import Foundation
import Combine

@MainActor
final class ShopStore: ObservableObject {
    @Published var shops: [Shop] = Shop.sample
    @Published var searchText: String = ""
    @Published var selectedCategory: ShopCategory = .all

    @Published private(set) var savedIDs: Set<Int> = []
    @Published private(set) var checkedInIDs: Set<Int> = []

    private let savedKey = "thrifttap.saved"
    private let checkinsKey = "thrifttap.checkins"

    init() {
        let defaults = UserDefaults.standard
        savedIDs = Set(defaults.array(forKey: savedKey) as? [Int] ?? [])
        checkedInIDs = Set(defaults.array(forKey: checkinsKey) as? [Int] ?? [])
    }

    var filteredShops: [Shop] {
        shops.filter { shop in
            let matchesCategory = selectedCategory == .all || shop.category == selectedCategory
            let matchesSearch = searchText.isEmpty
                || shop.name.localizedCaseInsensitiveContains(searchText)
                || shop.tags.contains { $0.localizedCaseInsensitiveContains(searchText) }
            return matchesCategory && matchesSearch
        }
    }

    var savedShops: [Shop] { shops.filter { savedIDs.contains($0.id) } }
    var checkedInShops: [Shop] { shops.filter { checkedInIDs.contains($0.id) } }

    func isSaved(_ shop: Shop) -> Bool { savedIDs.contains(shop.id) }
    func isCheckedIn(_ shop: Shop) -> Bool { checkedInIDs.contains(shop.id) }

    func toggleSaved(_ shop: Shop) {
        if savedIDs.contains(shop.id) {
            savedIDs.remove(shop.id)
        } else {
            savedIDs.insert(shop.id)
        }
        UserDefaults.standard.set(Array(savedIDs), forKey: savedKey)
    }

    func checkIn(_ shop: Shop) {
        checkedInIDs.insert(shop.id)
        UserDefaults.standard.set(Array(checkedInIDs), forKey: checkinsKey)
    }
}
