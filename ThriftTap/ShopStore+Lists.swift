import Foundation
import UIKit

extension ShopStore {
    // MARK: - Wishlist, shopping list, prices

    @MainActor
    func loadPersonalLists() async {
        guard AuthTokenStore.shared.accessToken != nil else { return }
        isLoadingLists = true
        listsError = nil

        do {
            async let wishlistRequest = SupabaseService.shared.fetchWishlist()
            async let shoppingRequest = SupabaseService.shared.fetchShoppingList()
            async let pricesRequest = SupabaseService.shared.fetchPriceEntries()

            let remoteWishlist = try await wishlistRequest
            let remoteShopping = try await shoppingRequest
            let remotePrices = try await pricesRequest

            wishlist = remoteWishlist.map { WishlistItem(remote: $0) }
            shoppingList = remoteShopping.map { ShoppingListItem(remote: $0) }
            priceEntries = remotePrices.map { PriceEntry(remote: $0) }
        } catch {
            listsError = error.localizedDescription
        }

        isLoadingLists = false
        refreshWishlistMatches()
    }

    func clearPersonalLists() {
        wishlist = []
        wishlistMatches = [:]
        shoppingList = []
        priceEntries = []
        listsError = nil
        boards = []
        boardPhotos = [:]
        pinterestConnected = false
        boardsError = nil
        editSuggestions = []
        editSuggestionError = nil
        issueReports = []
        issueReportsError = nil
        photos.likedPhotoIDs = []
        photos.photoLikeCounts = [:]
        photos.photoComments = [:]
        photos.photoReports = []
        photos.moderationPhotos = [:]
    }

    @MainActor
    func addWishlistItem(title: String,
                         note: String?,
                         categoryID: String?,
                         shopID: String?,
                         targetPrice: Double?,
                         currency: String = "USD",
                         photoPath: String? = nil,
                         referenceURL: String? = nil,
                         referencePageURL: String? = nil) async -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            listsError = "Give the wishlist item a title."
            return false
        }
        if let message = ContentFilter.message(for: [trimmed, note]) {
            listsError = message
            return false
        }

        do {
            let remote = try await SupabaseService.shared.addWishlistItem(
                title: trimmed,
                note: note?.trimmingCharacters(in: .whitespacesAndNewlines),
                categoryID: categoryID,
                shopID: shopID,
                targetPrice: targetPrice,
                currency: currency,
                photoPath: photoPath,
                referenceURL: referenceURL,
                referencePageURL: referencePageURL
            )
            wishlist.insert(WishlistItem(remote: remote), at: 0)
            refreshWishlistMatches()
            listsError = nil
            return true
        } catch {
            listsError = error.localizedDescription
            return false
        }
    }

    @MainActor
    func uploadWishlistPhoto(_ image: UIImage) async -> String? {
        guard let data = ImageProcessing.jpegData(from: image) else {
            listsError = "That photo couldn't be prepared for upload."
            return nil
        }

        do {
            let path = try await SupabaseService.shared.uploadWishlistPhoto(jpegData: data)
            listsError = nil
            return path
        } catch {
            listsError = error.localizedDescription
            return nil
        }
    }

    @MainActor
    func setWishlistPhoto(_ item: WishlistItem, image: UIImage) async -> Bool {
        guard let path = await uploadWishlistPhoto(image) else { return false }

        do {
            try await SupabaseService.shared.updateWishlistPhoto(id: item.id, photoPath: path)
            if let oldPath = item.photoPath, oldPath != path {
                await SupabaseService.shared.deleteWishlistPhoto(path: oldPath)
            }
            if let index = wishlist.firstIndex(where: { $0.id == item.id }) {
                wishlist[index].photoPath = path
                wishlist[index].referenceURL = nil
                wishlist[index].referencePageURL = nil
            }
            return true
        } catch {
            listsError = error.localizedDescription
            return false
        }
    }

    @MainActor
    func setWishlistReference(_ item: WishlistItem,
                              imageURL: String,
                              pageURL: String?) async -> Bool {
        do {
            try await SupabaseService.shared.updateWishlistReference(
                id: item.id,
                imageURL: imageURL,
                pageURL: pageURL
            )

            if let oldPath = item.photoPath {
                await SupabaseService.shared.deleteWishlistPhoto(path: oldPath)
            }

            if let index = wishlist.firstIndex(where: { $0.id == item.id }) {
                wishlist[index].photoPath = nil
                wishlist[index].referenceURL = imageURL
                wishlist[index].referencePageURL = pageURL
            }
            listsError = nil
            return true
        } catch {
            listsError = error.localizedDescription
            return false
        }
    }

    @MainActor
    func updateWishlistItem(_ item: WishlistItem,
                            title: String,
                            note: String?,
                            categoryID: String?,
                            targetPrice: Double?) async -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            listsError = "Give the wishlist item a title."
            return false
        }
        if let message = ContentFilter.message(for: [trimmed, note]) {
            listsError = message
            return false
        }

        let trimmedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)

        do {
            try await SupabaseService.shared.updateWishlistItem(
                id: item.id,
                title: trimmed,
                note: (trimmedNote?.isEmpty ?? true) ? nil : trimmedNote,
                categoryID: categoryID,
                targetPrice: targetPrice
            )
            if let index = wishlist.firstIndex(where: { $0.id == item.id }) {
                wishlist[index].title = trimmed
                wishlist[index].note = (trimmedNote?.isEmpty ?? true) ? nil : trimmedNote
                wishlist[index].categoryID = categoryID
                wishlist[index].targetPrice = targetPrice
                wishlist[index].updatedAt = Date()
            }
            refreshWishlistMatches()
            listsError = nil
            return true
        } catch {
            listsError = error.localizedDescription
            return false
        }
    }

    @MainActor
    func toggleWishlistFulfilled(_ item: WishlistItem) async {
        let next = !item.isFulfilled

        do {
            try await SupabaseService.shared.setWishlistFulfilled(id: item.id, fulfilled: next)
            if let index = wishlist.firstIndex(where: { $0.id == item.id }) {
                wishlist[index].isFulfilled = next
            }
            refreshWishlistMatches()
            listsError = nil
        } catch {
            listsError = error.localizedDescription
        }
    }

    @MainActor
    func deleteWishlistItem(_ item: WishlistItem) async {
        do {
            try await SupabaseService.shared.deleteWishlistItem(id: item.id, photoPath: item.photoPath)
            wishlist.removeAll { $0.id == item.id }
            refreshWishlistMatches()
        } catch {
            listsError = error.localizedDescription
        }
    }

    @MainActor
    func addShoppingItem(title: String,
                         quantity: Int,
                         categoryID: String?,
                         estimatedPrice: Double?,
                         currency: String = "USD",
                         actualPrice: Double? = nil,
                         spentAt: Date? = nil,
                         shopName: String? = nil,
                         purchaseNote: String? = nil,
                         isChecked: Bool = false) async -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            listsError = "Give the shopping item a title."
            return false
        }
        if let message = ContentFilter.message(for: [trimmed, shopName, purchaseNote]) {
            listsError = message
            return false
        }

        do {
            let remote = try await SupabaseService.shared.addShoppingItem(
                title: trimmed,
                quantity: min(max(quantity, 1), 99),
                categoryID: categoryID,
                estimatedPrice: estimatedPrice,
                currency: currency,
                actualPrice: actualPrice,
                spentAt: spentAt,
                shopName: shopName,
                purchaseNote: purchaseNote,
                isChecked: isChecked
            )
            shoppingList.insert(ShoppingListItem(remote: remote), at: 0)
            listsError = nil
            return true
        } catch {
            listsError = error.localizedDescription
            return false
        }
    }

    @MainActor
    func addShoppingPurchase(title: String,
                             quantity: Int,
                             amount: Double,
                             shopName: String?,
                             note: String?,
                             currency: String = "USD") async -> Bool {
        await addShoppingItem(
            title: title,
            quantity: quantity,
            categoryID: nil,
            estimatedPrice: nil,
            currency: currency,
            actualPrice: amount,
            spentAt: Date(),
            shopName: shopName?.trimmingCharacters(in: .whitespacesAndNewlines),
            purchaseNote: note?.trimmingCharacters(in: .whitespacesAndNewlines),
            isChecked: true
        )
    }

    @MainActor
    func updateShoppingItem(_ item: ShoppingListItem,
                            title: String,
                            quantity: Int,
                            categoryID: String?,
                            estimatedPrice: Double?) async -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            listsError = "Give the shopping item a title."
            return false
        }
        if let message = ContentFilter.message(for: [trimmed]) {
            listsError = message
            return false
        }

        let clamped = min(max(quantity, 1), 99)

        do {
            try await SupabaseService.shared.updateShoppingItem(
                id: item.id,
                title: trimmed,
                quantity: clamped,
                categoryID: categoryID,
                estimatedPrice: estimatedPrice
            )
            if let index = shoppingList.firstIndex(where: { $0.id == item.id }) {
                shoppingList[index].title = trimmed
                shoppingList[index].quantity = clamped
                shoppingList[index].categoryID = categoryID
                shoppingList[index].estimatedPrice = estimatedPrice
                shoppingList[index].updatedAt = Date()
            }
            listsError = nil
            return true
        } catch {
            listsError = error.localizedDescription
            return false
        }
    }

    @MainActor
    func toggleShoppingItem(_ item: ShoppingListItem) async {
        let next = !item.isChecked

        do {
            try await SupabaseService.shared.setShoppingItemChecked(id: item.id, checked: next)
            if let index = shoppingList.firstIndex(where: { $0.id == item.id }) {
                shoppingList[index].isChecked = next
            }
            listsError = nil
        } catch {
            listsError = error.localizedDescription
        }
    }

    @MainActor
    func recordShoppingSpend(_ item: ShoppingListItem,
                             amount: Double,
                             shopName: String?,
                             note: String?) async -> Bool {
        guard amount >= 0 else {
            listsError = "Enter a valid amount."
            return false
        }
        if let message = ContentFilter.message(for: [shopName, note]) {
            listsError = message
            return false
        }

        let trimmedShop = shopName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let spentAt = Date()

        do {
            try await SupabaseService.shared.recordShoppingSpend(
                id: item.id,
                amount: amount,
                shopName: (trimmedShop?.isEmpty ?? true) ? nil : trimmedShop,
                note: (trimmedNote?.isEmpty ?? true) ? nil : trimmedNote,
                spentAt: spentAt
            )

            if let index = shoppingList.firstIndex(where: { $0.id == item.id }) {
                shoppingList[index].actualPrice = amount
                shoppingList[index].spentAt = spentAt
                shoppingList[index].shopName = (trimmedShop?.isEmpty ?? true) ? nil : trimmedShop
                shoppingList[index].purchaseNote = (trimmedNote?.isEmpty ?? true) ? nil : trimmedNote
                shoppingList[index].isChecked = true
            }
            listsError = nil
            return true
        } catch {
            listsError = error.localizedDescription
            return false
        }
    }

    @MainActor
    func deleteShoppingItem(_ item: ShoppingListItem) async {
        do {
            try await SupabaseService.shared.deleteShoppingItem(id: item.id)
            shoppingList.removeAll { $0.id == item.id }
        } catch {
            listsError = error.localizedDescription
        }
    }

    @MainActor
    func clearCheckedShoppingItems() async {
        for item in shoppingList where item.isChecked {
            await deleteShoppingItem(item)
        }
    }

    @MainActor
    func addPriceEntry(shopID: String?,
                       shopName: String?,
                       itemName: String,
                       price: Double,
                       currency: String = "USD",
                       note: String?,
                       wishlistItemID: String?) async -> Bool {
        let trimmed = itemName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, price >= 0 else {
            listsError = "Enter an item and a valid price."
            return false
        }
        if let message = ContentFilter.message(for: [trimmed, shopName, note]) {
            listsError = message
            return false
        }

        do {
            let remote = try await SupabaseService.shared.addPriceEntry(
                shopID: shopID,
                shopName: shopName,
                itemName: trimmed,
                price: price,
                currency: currency,
                note: note?.trimmingCharacters(in: .whitespacesAndNewlines),
                wishlistItemID: wishlistItemID
            )
            priceEntries.insert(PriceEntry(remote: remote), at: 0)
            listsError = nil
            return true
        } catch {
            listsError = error.localizedDescription
            return false
        }
    }

    @MainActor
    func updatePriceEntry(_ entry: PriceEntry,
                          shopID: String?,
                          shopName: String?,
                          itemName: String,
                          price: Double,
                          note: String?,
                          wishlistItemID: String?) async -> Bool {
        let trimmed = itemName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, price >= 0 else {
            listsError = "Enter an item and a valid price."
            return false
        }
        if let message = ContentFilter.message(for: [trimmed, shopName, note]) {
            listsError = message
            return false
        }

        let trimmedShop = shopName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)

        do {
            try await SupabaseService.shared.updatePriceEntry(
                id: entry.id,
                shopID: shopID,
                shopName: (trimmedShop?.isEmpty ?? true) ? nil : trimmedShop,
                itemName: trimmed,
                price: price,
                note: (trimmedNote?.isEmpty ?? true) ? nil : trimmedNote,
                wishlistItemID: wishlistItemID
            )
            if let index = priceEntries.firstIndex(where: { $0.id == entry.id }) {
                priceEntries[index].shopID = shopID
                priceEntries[index].shopName = (trimmedShop?.isEmpty ?? true) ? nil : trimmedShop
                priceEntries[index].itemName = trimmed
                priceEntries[index].price = price
                priceEntries[index].note = (trimmedNote?.isEmpty ?? true) ? nil : trimmedNote
                priceEntries[index].wishlistItemID = wishlistItemID
            }
            listsError = nil
            return true
        } catch {
            listsError = error.localizedDescription
            return false
        }
    }

    @MainActor
    func deletePriceEntry(_ entry: PriceEntry) async {
        do {
            try await SupabaseService.shared.deletePriceEntry(id: entry.id)
            priceEntries.removeAll { $0.id == entry.id }
        } catch {
            listsError = error.localizedDescription
        }
    }
}
