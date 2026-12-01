import SwiftUI

private enum ListsTab: String, CaseIterable, Identifiable {
    case wishlist = "Wishlist"
    case shopping = "Shopping"
    case prices = "Prices"

    var id: String { rawValue }
}

private enum MoneyFormat {
    static func text(_ value: Double, currency: String) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currency
        return formatter.string(from: NSNumber(value: value)) ?? String(format: "%.2f %@", value, currency)
    }
}

struct ListsView: View {
    @EnvironmentObject private var store: ShopStore
    @EnvironmentObject private var session: UserSession
    @Environment(\.dismiss) private var dismiss

    @State private var tab: ListsTab = .wishlist
    @State private var showingWishlistAdd = false
    @State private var showingShoppingAdd = false
    @State private var showingPriceAdd = false
    @State private var showingLogin = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TTSegmentedControl(items: ListsTab.allCases,
                                   selection: $tab,
                                   title: { $0.rawValue })
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 6)

                if session.isLoggedIn {
                    content
                } else {
                    ScrollView {
                        TTEmptyState(icon: "checklist",
                                     title: "Sign in for your lists",
                                     message: "Your wishlist, shopping list, and price log stay with your account.") {
                            Button("Sign In") { showingLogin = true }
                                .buttonStyle(TTPrimaryButtonStyle())
                                .padding(.top, 4)
                        }
                        .padding(.top, 24)
                    }
                }
            }
            .background(TTBackground())
            .navigationTitle("Lists")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        addTapped()
                    } label: {
                        Image(systemName: "plus")
                    }
                    .disabled(!session.isLoggedIn)
                }
            }
            .sheet(isPresented: $showingWishlistAdd) {
                AddWishlistItemView()
                    .environmentObject(store)
            }
            .sheet(isPresented: $showingShoppingAdd) {
                AddShoppingItemView()
                    .environmentObject(store)
            }
            .sheet(isPresented: $showingPriceAdd) {
                AddPriceEntryView()
                    .environmentObject(store)
            }
            .sheet(isPresented: $showingLogin) {
                LoginView()
                    .environmentObject(session)
            }
            .task {
                if session.isLoggedIn {
                    await store.loadPersonalLists()
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch tab {
        case .wishlist:
            wishlistContent
        case .shopping:
            shoppingContent
        case .prices:
            pricesContent
        }
    }

    private var wishlistContent: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                if store.wishlist.isEmpty {
                    TTEmptyState(icon: "sparkles.rectangle.stack",
                                 title: "Nothing on your wishlist",
                                 message: "Add the things you're hunting for and check them off when you find them.")
                        .padding(.top, 20)
                } else {
                    ForEach(store.wishlist) { item in
                        wishlistRow(item)
                    }
                }

                if let error = store.listsError {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
            .padding(16)
        }
        .refreshable {
            await store.loadPersonalLists()
        }
    }

    private func wishlistRow(_ item: WishlistItem) -> some View {
        TTCard {
            HStack(alignment: .top, spacing: 12) {
                Button {
                    Task { await store.toggleWishlistFulfilled(item) }
                } label: {
                    Image(systemName: item.isFulfilled ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(item.isFulfilled ? TTTheme.accent : TTTheme.subtleInk)
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title)
                        .font(.headline)
                        .foregroundStyle(TTTheme.ink)
                        .strikethrough(item.isFulfilled)
                    if let target = item.targetPrice {
                        Text("Target \(MoneyFormat.text(target, currency: item.currency))")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(TTTheme.accent)
                    }
                    if let note = item.note, !note.isEmpty {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(TTTheme.subtleInk)
                    }
                }

                Spacer()

                Button(role: .destructive) {
                    Task { await store.deleteWishlistItem(item) }
                } label: {
                    Image(systemName: "trash")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                .buttonStyle(.plain)
            }
        }
        .opacity(item.isFulfilled ? 0.65 : 1)
    }

    private var shoppingContent: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                shoppingTotal

                if store.shoppingList.isEmpty {
                    TTEmptyState(icon: "cart",
                                 title: "Your shopping list is empty",
                                 message: "Add what you're looking for before heading out.")
                        .padding(.top, 12)
                } else {
                    ForEach(store.shoppingList) { item in
                        shoppingRow(item)
                    }

                    if store.shoppingList.contains(where: { $0.isChecked }) {
                        Button(role: .destructive) {
                            Task { await store.clearCheckedShoppingItems() }
                        } label: {
                            Label("Clear Checked Items", systemImage: "trash")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(TTSecondaryButtonStyle())
                    }
                }

                if let error = store.listsError {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
            .padding(16)
        }
        .refreshable {
            await store.loadPersonalLists()
        }
    }

    private var shoppingTotal: some View {
        let items = store.shoppingList.filter { !$0.isChecked }
        let total = items.compactMap(\.lineTotal).reduce(0, +)
        let currency = items.first?.currency ?? "USD"

        return TTCard {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Estimated total")
                        .font(.caption)
                        .foregroundStyle(TTTheme.subtleInk)
                    Text(MoneyFormat.text(total, currency: currency))
                        .font(.title3.bold())
                        .foregroundStyle(TTTheme.ink)
                }
                Spacer()
                Text("\(items.count) item\(items.count == 1 ? "" : "s") left")
                    .font(.caption)
                    .foregroundStyle(TTTheme.subtleInk)
            }
        }
    }

    private func shoppingRow(_ item: ShoppingListItem) -> some View {
        TTCard {
            HStack(spacing: 12) {
                Button {
                    Task { await store.toggleShoppingItem(item) }
                } label: {
                    Image(systemName: item.isChecked ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(item.isChecked ? TTTheme.accent : TTTheme.subtleInk)
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .font(.headline)
                        .foregroundStyle(TTTheme.ink)
                        .strikethrough(item.isChecked)
                    HStack(spacing: 8) {
                        Text("Qty \(item.quantity)")
                        if let total = item.lineTotal {
                            Text(MoneyFormat.text(total, currency: item.currency))
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(TTTheme.subtleInk)
                }

                Spacer()

                Button(role: .destructive) {
                    Task { await store.deleteShoppingItem(item) }
                } label: {
                    Image(systemName: "trash")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                .buttonStyle(.plain)
            }
        }
        .opacity(item.isChecked ? 0.65 : 1)
    }

    private var pricesContent: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                if store.priceEntries.isEmpty {
                    TTEmptyState(icon: "tag",
                                 title: "No prices logged",
                                 message: "Log what you see in shops so you know a good deal when it appears.")
                        .padding(.top, 20)
                } else {
                    ForEach(store.priceEntries) { entry in
                        priceRow(entry)
                    }
                }

                if let error = store.listsError {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
            .padding(16)
        }
        .refreshable {
            await store.loadPersonalLists()
        }
    }

    private func priceRow(_ entry: PriceEntry) -> some View {
        TTCard {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.itemName)
                        .font(.headline)
                        .foregroundStyle(TTTheme.ink)
                    if let shop = entry.shopName, !shop.isEmpty {
                        Text(shop)
                            .font(.caption)
                            .foregroundStyle(TTTheme.subtleInk)
                    }
                    if let note = entry.note, !note.isEmpty {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(TTTheme.subtleInk)
                    }
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 3) {
                    Text(MoneyFormat.text(entry.price, currency: entry.currency))
                        .font(.headline)
                        .foregroundStyle(TTTheme.accent)
                    Text(entry.createdAt.formatted(date: .abbreviated, time: .omitted))
                        .font(.caption2)
                        .foregroundStyle(TTTheme.subtleInk)
                }

                Button(role: .destructive) {
                    Task { await store.deletePriceEntry(entry) }
                } label: {
                    Image(systemName: "trash")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func addTapped() {
        switch tab {
        case .wishlist: showingWishlistAdd = true
        case .shopping: showingShoppingAdd = true
        case .prices: showingPriceAdd = true
        }
    }
}

private struct AddWishlistItemView: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var note = ""
    @State private var targetPrice = ""
    @State private var categoryID: String?
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        ListEditorShell(title: "Wishlist Item",
                        isSaving: isSaving,
                        canSave: !title.trimmed.isEmpty,
                        onSave: { Task { await save() } }) {
            TTCard {
                VStack(alignment: .leading, spacing: 12) {
                    TextField("What are you looking for?", text: $title)
                        .textInputAutocapitalization(.sentences)
                        .padding(12)
                        .background(TTTheme.canvas.opacity(0.65),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    HStack(spacing: 8) {
                        TextField("Target price", text: $targetPrice)
                            .keyboardType(.decimalPad)
                            .padding(12)
                            .background(TTTheme.canvas.opacity(0.65),
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        Text(Locale.current.currency?.identifier ?? "USD")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(TTTheme.subtleInk)
                    }

                    TextField("Notes (optional)", text: $note, axis: .vertical)
                        .textInputAutocapitalization(.sentences)
                        .padding(12)
                        .background(TTTheme.canvas.opacity(0.65),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    categoryPicker
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
    }

    private var categoryPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Category (optional)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(TTTheme.subtleInk)

            TTFlowLayout(spacing: 8, lineSpacing: 8) {
                TTPill("Any", isSelected: categoryID == nil) {
                    categoryID = nil
                }
                ForEach(store.availableCategories) { category in
                    TTPill(category.name, isSelected: categoryID == category.id) {
                        categoryID = categoryID == category.id ? nil : category.id
                    }
                }
            }
        }
    }

    private func save() async {
        isSaving = true
        let price = Double(targetPrice.replacingOccurrences(of: ",", with: "."))
        let success = await store.addWishlistItem(
            title: title,
            note: note,
            categoryID: categoryID,
            shopID: nil,
            targetPrice: price,
            currency: Locale.current.currency?.identifier ?? "USD"
        )
        isSaving = false

        if success {
            dismiss()
        } else {
            errorMessage = store.listsError ?? "Couldn't save that item."
        }
    }
}

private struct AddShoppingItemView: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var quantity = 1
    @State private var estimatedPrice = ""
    @State private var categoryID: String?
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        ListEditorShell(title: "Shopping Item",
                        isSaving: isSaving,
                        canSave: !title.trimmed.isEmpty,
                        onSave: { Task { await save() } }) {
            TTCard {
                VStack(alignment: .leading, spacing: 12) {
                    TextField("What do you need?", text: $title)
                        .textInputAutocapitalization(.sentences)
                        .padding(12)
                        .background(TTTheme.canvas.opacity(0.65),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    Stepper(value: $quantity, in: 1...99) {
                        HStack {
                            Text("Quantity")
                            Spacer()
                            Text("\(quantity)")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(TTTheme.accent)
                        }
                        .font(.subheadline)
                    }

                    HStack(spacing: 8) {
                        TextField("Estimated price", text: $estimatedPrice)
                            .keyboardType(.decimalPad)
                            .padding(12)
                            .background(TTTheme.canvas.opacity(0.65),
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        Text(Locale.current.currency?.identifier ?? "USD")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(TTTheme.subtleInk)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Category (optional)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(TTTheme.subtleInk)
                        TTFlowLayout(spacing: 8, lineSpacing: 8) {
                            TTPill("Any", isSelected: categoryID == nil) { categoryID = nil }
                            ForEach(store.availableCategories) { category in
                                TTPill(category.name, isSelected: categoryID == category.id) {
                                    categoryID = categoryID == category.id ? nil : category.id
                                }
                            }
                        }
                    }
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
    }

    private func save() async {
        isSaving = true
        let price = Double(estimatedPrice.replacingOccurrences(of: ",", with: "."))
        let success = await store.addShoppingItem(
            title: title,
            quantity: quantity,
            categoryID: categoryID,
            estimatedPrice: price,
            currency: Locale.current.currency?.identifier ?? "USD"
        )
        isSaving = false

        if success {
            dismiss()
        } else {
            errorMessage = store.listsError ?? "Couldn't save that item."
        }
    }
}

struct AddPriceEntryView: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss

    let shop: Shop?

    @State private var shopName = ""
    @State private var itemName = ""
    @State private var price = ""
    @State private var note = ""
    @State private var wishlistItemID: String?
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(shop: Shop? = nil) {
        self.shop = shop
        _shopName = State(initialValue: shop?.name ?? "")
    }

    var body: some View {
        ListEditorShell(title: "Log a Price",
                        isSaving: isSaving,
                        canSave: !itemName.trimmed.isEmpty && parsedPrice != nil,
                        onSave: { Task { await save() } }) {
            TTCard {
                VStack(alignment: .leading, spacing: 12) {
                    TextField("Item", text: $itemName)
                        .textInputAutocapitalization(.sentences)
                        .padding(12)
                        .background(TTTheme.canvas.opacity(0.65),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    HStack(spacing: 8) {
                        TextField("Price", text: $price)
                            .keyboardType(.decimalPad)
                            .padding(12)
                            .background(TTTheme.canvas.opacity(0.65),
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        Text(Locale.current.currency?.identifier ?? "USD")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(TTTheme.subtleInk)
                    }

                    TextField("Shop (optional)", text: $shopName)
                        .textInputAutocapitalization(.words)
                        .padding(12)
                        .background(TTTheme.canvas.opacity(0.65),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    TextField("Note (optional)", text: $note, axis: .vertical)
                        .textInputAutocapitalization(.sentences)
                        .padding(12)
                        .background(TTTheme.canvas.opacity(0.65),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    if !store.wishlist.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Link to wishlist (optional)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(TTTheme.subtleInk)

                            Picker("Wishlist item", selection: $wishlistItemID) {
                                Text("None").tag(String?.none)
                                ForEach(store.wishlist.filter { !$0.isFulfilled }) { item in
                                    Text(item.title).tag(String?.some(item.id))
                                }
                            }
                            .pickerStyle(.menu)
                        }
                    }
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
    }

    private var parsedPrice: Double? {
        Double(price.replacingOccurrences(of: ",", with: "."))
    }

    private func save() async {
        guard let parsedPrice else { return }
        isSaving = true

        let trimmedShop = shopName.trimmingCharacters(in: .whitespacesAndNewlines)
        let success = await store.addPriceEntry(
            shopID: shop?.id,
            shopName: trimmedShop.isEmpty ? shop?.name : trimmedShop,
            itemName: itemName,
            price: parsedPrice,
            currency: Locale.current.currency?.identifier ?? "USD",
            note: note,
            wishlistItemID: wishlistItemID
        )

        isSaving = false

        if success {
            dismiss()
        } else {
            errorMessage = store.listsError ?? "Couldn't save that price."
        }
    }
}

private struct ListEditorShell<Content: View>: View {
    let title: String
    let isSaving: Bool
    let canSave: Bool
    let onSave: () -> Void
    let content: Content

    init(title: String,
         isSaving: Bool,
         canSave: Bool,
         onSave: @escaping () -> Void,
         @ViewBuilder content: () -> Content) {
        self.title = title
        self.isSaving = isSaving
        self.canSave = canSave
        self.onSave = onSave
        self.content = content()
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    content

                    Button(action: onSave) {
                        HStack(spacing: 8) {
                            if isSaving {
                                ProgressView().tint(.white)
                            }
                            Text("Save")
                        }
                    }
                    .buttonStyle(TTPrimaryButtonStyle())
                    .disabled(!canSave || isSaving)
                }
                .padding(18)
            }
            .background(TTBackground())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

private extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
