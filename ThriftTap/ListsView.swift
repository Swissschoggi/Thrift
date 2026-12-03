import SwiftUI
import UIKit
import PhotosUI

private enum ListsTab: String, CaseIterable, Identifiable {
    case wishlist = "Wishlist"
    case shopping = "Shopping"
    case prices = "Price Log"

    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .wishlist: return "Things you’re hunting for."
        case .shopping: return "Planned buys and what you actually spent."
        case .prices: return "Prices you saw in shops."
        }
    }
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

    var isTab = false

    @State private var tab: ListsTab = .wishlist
    @State private var showingWishlistAdd = false
    @State private var showingShoppingAdd = false
    @State private var showingPriceAdd = false
    @State private var showingPurchaseAdd = false
    @State private var showingLogin = false
    @State private var photoTarget: WishlistItem?
    @State private var spendTarget: ShoppingListItem?
    @State private var wishlistEditTarget: WishlistItem?
    @State private var shoppingEditTarget: ShoppingListItem?
    @State private var priceEditTarget: PriceEntry?
    @State private var showingClearCheckedConfirmation = false

    init(isTab: Bool = false) {
        self.isTab = isTab
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TTSegmentedControl(items: ListsTab.allCases,
                                   selection: $tab,
                                   title: { $0.rawValue })
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 4)

                Text(tab.subtitle)
                    .font(.caption)
                    .foregroundStyle(TTTheme.subtleInk)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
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
                if !isTab {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { dismiss() }
                    }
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
            .sheet(isPresented: $showingPurchaseAdd) {
                LogPurchaseView()
                    .environmentObject(store)
            }
            .sheet(isPresented: $showingLogin) {
                LoginView()
                    .environmentObject(session)
            }
            .sheet(item: $photoTarget) { item in
                WishlistPhotoSheet(item: item)
                    .environmentObject(store)
            }
            .sheet(item: $spendTarget) { item in
                LogSpendView(item: item)
                    .environmentObject(store)
            }
            .sheet(item: $wishlistEditTarget) { item in
                EditWishlistItemView(item: item)
                    .environmentObject(store)
            }
            .sheet(item: $shoppingEditTarget) { item in
                EditShoppingItemView(item: item)
                    .environmentObject(store)
            }
            .sheet(item: $priceEditTarget) { entry in
                EditPriceEntryView(entry: entry)
                    .environmentObject(store)
            }
            .confirmationDialog("Clear checked items?",
                                isPresented: $showingClearCheckedConfirmation,
                                titleVisibility: .visible) {
                Button("Clear Checked", role: .destructive) {
                    Task { await store.clearCheckedShoppingItems() }
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("This removes checked items from your shopping list.")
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

                WishlistThumbnail(item: item) {
                    photoTarget = item
                }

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
                    if let category = categoryLabel(for: item.categoryID) {
                        Label(category, systemImage: "tag")
                            .font(.caption2)
                            .foregroundStyle(TTTheme.subtleInk)
                    }
                    if let best = bestPrice(for: item) {
                        HStack(spacing: 4) {
                            Image(systemName: "tag.fill")
                            Text("Best \(MoneyFormat.text(best.price, currency: best.currency))")
                            if let shop = best.shopName, !shop.isEmpty {
                                Text("· \(shop)")
                            }
                        }
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(item.targetPrice.map { best.price <= $0 } == true
                                         ? TTTheme.accent
                                         : TTTheme.subtleInk)
                    }
                }

                Spacer()

                Button {
                    photoTarget = item
                } label: {
                    Image(systemName: item.photoPath == nil ? "camera.badge.ellipsis" : "photo")
                        .font(.caption)
                        .foregroundStyle(TTTheme.accent)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.photoPath == nil ? "Add photo" : "Change photo")

                Menu {
                    Button {
                        wishlistEditTarget = item
                    } label: {
                        Label("Edit", systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        Task { await store.deleteWishlistItem(item) }
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.body)
                        .foregroundStyle(TTTheme.subtleInk)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("More actions")
            }
        }
        .opacity(item.isFulfilled ? 0.65 : 1)
    }

    private var shoppingContent: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                shoppingTotal

                if !store.shoppingList.isEmpty {
                    categoryBreakdownCard
                }

                HStack(spacing: 8) {
                    Button {
                        showingShoppingAdd = true
                    } label: {
                        Label("Planned Item", systemImage: "cart.badge.plus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(TTSecondaryButtonStyle())

                    Button {
                        showingPurchaseAdd = true
                    } label: {
                        Label("Log Purchase", systemImage: "dollarsign.circle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(TTSecondaryButtonStyle())
                }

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
                            showingClearCheckedConfirmation = true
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

    private struct CategoryBreakdownRow: Identifiable {
        let id: String
        let planned: Double
        let spent: Double
    }

    private var categoryBreakdownRows: [CategoryBreakdownRow] {
        var planned: [String: Double] = [:]
        var spent: [String: Double] = [:]

        for item in store.shoppingList {
            let name = categoryName(for: item.categoryID)
            planned[name, default: 0] += item.lineTotal ?? 0
            if item.isChecked {
                spent[name, default: 0] += item.spentTotal ?? 0
            }
        }

        return Set(planned.keys)
            .union(spent.keys)
            .map { CategoryBreakdownRow(id: $0, planned: planned[$0] ?? 0, spent: spent[$0] ?? 0) }
            .sorted { $0.planned > $1.planned }
    }

    private var categoryBreakdownCard: some View {
        let rows = categoryBreakdownRows
        let currency = store.shoppingList.first?.currency ?? "USD"
        let maxPlanned = max(rows.map(\.planned).max() ?? 0, 1)

        return TTCard {
            VStack(alignment: .leading, spacing: 10) {
                TTSectionHeader(title: "By category",
                                subtitle: "Planned vs spent")

                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(row.id)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(TTTheme.ink)
                            Spacer()
                            Text("Plan \(MoneyFormat.text(row.planned, currency: currency))")
                                .font(.caption)
                                .foregroundStyle(TTTheme.subtleInk)
                            if row.spent > 0 {
                                Text("Spent \(MoneyFormat.text(row.spent, currency: currency))")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(TTTheme.accent)
                            }
                        }

                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule().fill(TTTheme.accentSoft)
                                Capsule()
                                    .fill(TTTheme.accent)
                                    .frame(width: max(4, proxy.size.width * CGFloat(row.planned / maxPlanned)))
                            }
                        }
                        .frame(height: 5)
                    }
                }
            }
        }
    }

    private func categoryName(for id: String?) -> String {
        guard let id, let tag = store.availableCategories.first(where: { $0.id == id }) else {
            return "Uncategorized"
        }
        return tag.name
    }

    private var shoppingTotal: some View {
        let remaining = store.shoppingList.filter { !$0.isChecked }
        let purchased = store.shoppingList.filter { $0.isChecked }
        let remainingTotal = remaining.compactMap(\.lineTotal).reduce(0, +)
        let spentTotal = purchased.compactMap(\.spentTotal).reduce(0, +)
        let currency = store.shoppingList.first?.currency ?? "USD"

        return TTCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Estimated left")
                            .font(.caption)
                            .foregroundStyle(TTTheme.subtleInk)
                        Text(MoneyFormat.text(remainingTotal, currency: currency))
                            .font(.title3.bold())
                            .foregroundStyle(TTTheme.ink)
                    }
                    Spacer()
                    Text("\(remaining.count) item\(remaining.count == 1 ? "" : "s") left")
                        .font(.caption)
                        .foregroundStyle(TTTheme.subtleInk)
                }

                if !purchased.isEmpty {
                    Divider()
                    HStack {
                        Text("Spent")
                            .font(.caption)
                            .foregroundStyle(TTTheme.subtleInk)
                        Spacer()
                        Text(MoneyFormat.text(spentTotal, currency: currency))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(TTTheme.accent)
                    }
                }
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

                    if let category = categoryLabel(for: item.categoryID) {
                        Label(category, systemImage: "tag")
                            .font(.caption2)
                            .foregroundStyle(TTTheme.subtleInk)
                    }

                    if let actual = item.actualPrice {
                        Text("Spent \(MoneyFormat.text(actual, currency: item.currency))")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(TTTheme.accent)
                        if let shop = item.shopName, !shop.isEmpty {
                            Text(shop)
                                .font(.caption2)
                                .foregroundStyle(TTTheme.subtleInk)
                        }
                    }
                }

                Spacer()

                Button {
                    spendTarget = item
                } label: {
                    Image(systemName: item.actualPrice == nil ? "dollarsign.circle" : "dollarsign.circle.fill")
                        .font(.body)
                        .foregroundStyle(TTTheme.accent)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Log amount spent")

                Menu {
                    Button {
                        shoppingEditTarget = item
                    } label: {
                        Label("Edit", systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        Task { await store.deleteShoppingItem(item) }
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.body)
                        .foregroundStyle(TTTheme.subtleInk)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("More actions")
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
                    if let linked = store.wishlist.first(where: { $0.id == entry.wishlistItemID }) {
                        Label(linked.title, systemImage: "sparkles")
                            .font(.caption2)
                            .foregroundStyle(TTTheme.accent)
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

                Menu {
                    Button {
                        priceEditTarget = entry
                    } label: {
                        Label("Edit", systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        Task { await store.deletePriceEntry(entry) }
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.body)
                        .foregroundStyle(TTTheme.subtleInk)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("More actions")
            }
        }
    }

    private func categoryLabel(for id: String?) -> String? {
        guard let id,
              let tag = store.availableCategories.first(where: { $0.id == id }) else {
            return nil
        }
        return tag.name
    }

    private func bestPrice(for item: WishlistItem) -> PriceEntry? {
        store.priceEntries
            .filter { $0.wishlistItemID == item.id && $0.currency == item.currency }
            .min { $0.price < $1.price }
    }

    private func addTapped() {
        switch tab {
        case .wishlist: showingWishlistAdd = true
        case .shopping: showingShoppingAdd = true
        case .prices: showingPriceAdd = true
        }
    }
}

private enum WishlistReferenceError: LocalizedError {
    case invalidURL
    case notAnImage
    case pinterestFailed

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Enter a valid http or https link."
        case .notAnImage:
            return "That link isn’t a public Pinterest pin or direct image."
        case .pinterestFailed:
            return "Pinterest couldn’t resolve that link."
        }
    }
}

private enum WishlistReferenceResolver {
    private struct OEmbed: Decodable {
        let thumbnail_url: String?
        let url: String?
    }

    private static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    static func resolve(_ input: String) async throws -> (imageURL: String, pageURL: String?) {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let withScheme = trimmed.contains("://") ? trimmed : "https://\(trimmed)"

        guard let url = URL(string: withScheme),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            throw WishlistReferenceError.invalidURL
        }

        let host = url.host?.lowercased() ?? ""
        let ext = url.pathExtension.lowercased()
        let directExtensions = ["jpg", "jpeg", "png", "webp", "heic", "gif"]

        if directExtensions.contains(ext) || host.contains("pinimg.com") {
            return (url.absoluteString, nil)
        }

        let isPinterest = host.contains("pinterest.") || host == "pin.it" || host.hasSuffix(".pin.it")

        if isPinterest {
            let canonical = canonicalPinterestURL(from: url)
            let initialCandidates = [canonical, url].compactMap { $0 }

            for candidate in initialCandidates {
                if let image = try? await oEmbedImage(for: candidate) {
                    return (image, canonical?.absoluteString ?? url.absoluteString)
                }
            }

            let page = await fetchPage(canonical ?? url)
            let finalURL = page.finalURL ?? canonical ?? url
            let canonicalFinal = canonicalPinterestURL(from: finalURL) ?? canonical

            if let candidate = canonicalFinal,
               candidate != canonical,
               let image = try? await oEmbedImage(for: candidate) {
                return (image, candidate.absoluteString)
            }

            if let html = page.html, let image = ogImage(from: html) {
                return (image, canonicalFinal?.absoluteString ?? finalURL.absoluteString)
            }

            throw WishlistReferenceError.notAnImage
        }

        if await isDirectImage(url) {
            return (url.absoluteString, nil)
        }

        let page = await fetchPage(url)
        if let html = page.html, let image = ogImage(from: html) {
            return (image, page.finalURL?.absoluteString ?? url.absoluteString)
        }

        throw WishlistReferenceError.notAnImage
    }

    private static func canonicalPinterestURL(from url: URL) -> URL? {
        let components = url.pathComponents.filter { $0 != "/" }
        guard let pinIndex = components.firstIndex(of: "pin"),
              pinIndex + 1 < components.count else {
            return nil
        }

        let token = components[pinIndex + 1]
        let digits: String

        if let range = token.range(of: #"(\d{6,})$"#, options: .regularExpression) {
            digits = String(token[range])
        } else if token.allSatisfy({ $0.isNumber }) {
            digits = token
        } else {
            return nil
        }

        return URL(string: "https://www.pinterest.com/pin/\(digits)/")
    }

    private static func oEmbedImage(for url: URL) async throws -> String? {
        var components = URLComponents(string: "https://www.pinterest.com/oembed.json")
        components?.queryItems = [URLQueryItem(name: "url", value: url.absoluteString)]
        guard let oembedURL = components?.url else {
            throw WishlistReferenceError.invalidURL
        }

        var request = URLRequest(url: oembedURL)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            throw WishlistReferenceError.pinterestFailed
        }

        let oembed = try JSONDecoder().decode(OEmbed.self, from: data)
        guard let image = oembed.thumbnail_url, !image.isEmpty else {
            return nil
        }
        return image
    }

    private static func isDirectImage(_ url: URL) async -> Bool {
        var head = URLRequest(url: url)
        head.httpMethod = "HEAD"
        head.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        if let (_, response) = try? await URLSession.shared.data(for: head),
           let http = response as? HTTPURLResponse,
           let type = http.value(forHTTPHeaderField: "Content-Type"),
           type.lowercased().hasPrefix("image/") {
            return true
        }

        var get = URLRequest(url: url)
        get.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        get.setValue("bytes=0-1024", forHTTPHeaderField: "Range")

        if let (_, response) = try? await URLSession.shared.data(for: get),
           let http = response as? HTTPURLResponse,
           let type = http.value(forHTTPHeaderField: "Content-Type"),
           type.lowercased().hasPrefix("image/") {
            return true
        }

        return false
    }

    private static func fetchPage(_ url: URL) async -> (finalURL: URL?, html: String?) {
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")

        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            return (nil, nil)
        }

        return (response.url, String(data: data, encoding: .utf8))
    }

    private static func ogImage(from html: String) -> String? {
        let patterns = [
            #"<meta[^>]+property=["']og:image["'][^>]+content=["']([^"']+)["']"#,
            #"<meta[^>]+content=["']([^"']+)["'][^>]+property=["']og:image["']"#,
            #"<meta[^>]+name=["']twitter:image["'][^>]+content=["']([^"']+)["']"#,
            #"<meta[^>]+content=["']([^"']+)["'][^>]+name=["']twitter:image["']"#
        ]

        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
                continue
            }

            let range = NSRange(html.startIndex..<html.endIndex, in: html)
            guard let match = regex.firstMatch(in: html, options: [], range: range),
                  match.numberOfRanges > 1,
                  let imageRange = Range(match.range(at: 1), in: html) else {
                continue
            }

            return String(html[imageRange])
                .replacingOccurrences(of: "&amp;", with: "&")
        }

        return nil
    }
}

private struct ShopSelector: View {
    @EnvironmentObject private var store: ShopStore
    @Binding var selectedShopID: String?
    var title: String = "Shop (optional)"
    var fallbackShopID: String? = nil
    var fallbackShopName: String? = nil

    private struct Option: Identifiable {
        let id: String
        let name: String
    }

    private var options: [Option] {
        var items = store.selectableShops.map { Option(id: $0.id, name: $0.name) }
        if let fallbackShopID,
           let fallbackShopName,
           !items.contains(where: { $0.id == fallbackShopID }) {
            items.append(Option(id: fallbackShopID, name: fallbackShopName))
        }
        return items
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker(title, selection: $selectedShopID) {
                Text("None").tag(String?.none)
                ForEach(options) { shop in
                    Text(shop.name).tag(Optional(shop.id))
                }
            }
            .pickerStyle(.menu)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(TTTheme.canvas.opacity(0.65),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            if store.selectableShops.isEmpty {
                Text("Search for shops first, then pick one here.")
                    .font(.caption2)
                    .foregroundStyle(TTTheme.subtleInk)
            }
        }
    }
}

private struct WishlistThumbnail: View {
    let item: WishlistItem
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            Group {
                if let url = item.referenceImageURL {
                    AsyncImage(url: url) { image in
                        image
                            .resizable()
                            .scaledToFill()
                    } placeholder: {
                        ProgressView()
                    }
                } else {
                    ZStack {
                        TTTheme.accentSoft
                        Image(systemName: "photo")
                            .foregroundStyle(TTTheme.accent)
                    }
                }
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(TTTheme.stroke, lineWidth: 1)
            )
            .overlay(alignment: .bottomTrailing) {
                if item.isPinterestReference {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(4)
                        .background(TTTheme.accent, in: Circle())
                        .padding(3)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.referenceImageURL == nil ? "Add reference" : "Change reference")
    }
}

private struct WishlistPhotoSheet: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss

    let item: WishlistItem

    @State private var pickerItem: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var referenceLink: String
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(item: WishlistItem) {
        self.item = item
        _referenceLink = State(initialValue: item.referencePageURL ?? item.referenceURL ?? "")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    TTCard {
                        VStack(alignment: .leading, spacing: 12) {
                            TTSectionHeader(title: "Reference photo", subtitle: item.title)

                            PhotosPicker(selection: $pickerItem,
                                         matching: .images,
                                         photoLibrary: .shared()) {
                                Label(image == nil ? "Choose Photo" : "Change Photo",
                                      systemImage: "photo.on.rectangle.angled")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(TTSecondaryButtonStyle())

                            if let image {
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(maxHeight: 300)
                                    .frame(maxWidth: .infinity)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            } else if let url = item.referenceImageURL {
                                AsyncImage(url: url) { loaded in
                                    loaded
                                        .resizable()
                                        .scaledToFit()
                                } placeholder: {
                                    ProgressView()
                                }
                                .frame(maxHeight: 300)
                                .frame(maxWidth: .infinity)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                        }
                    }

                    TTCard {
                        VStack(alignment: .leading, spacing: 12) {
                            TTSectionHeader(title: "Pinterest or image link",
                                            subtitle: "Paste a pin URL or direct image URL")

                            TextField("https://www.pinterest.com/pin/…", text: $referenceLink)
                                .keyboardType(.URL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(12)
                                .background(TTTheme.canvas.opacity(0.65),
                                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                            if let page = item.referencePageURL, let url = URL(string: page) {
                                Link("Open current source link", destination: url)
                                    .font(.caption.weight(.semibold))
                            }
                        }
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }

                    Button {
                        Task { await save() }
                    } label: {
                        HStack(spacing: 8) {
                            if isSaving {
                                ProgressView().tint(.white)
                            }
                            Text("Save Reference")
                        }
                    }
                    .buttonStyle(TTPrimaryButtonStyle())
                    .disabled((image == nil && referenceLink.trimmed.isEmpty) || isSaving)
                }
                .padding(18)
            }
            .background(TTBackground())
            .navigationTitle("Wishlist Reference")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onChange(of: pickerItem) { _, newItem in
                Task {
                    guard let data = try? await newItem?.loadTransferable(type: Data.self),
                          let loaded = UIImage(data: data) else {
                        return
                    }
                    await MainActor.run {
                        image = loaded
                    }
                }
            }
        }
    }

    private func save() async {
        isSaving = true

        if let image {
            let success = await store.setWishlistPhoto(item, image: image)
            isSaving = false
            if success {
                dismiss()
            } else {
                errorMessage = store.listsError ?? "Couldn't save that photo."
            }
            return
        }

        let trimmed = referenceLink.trimmed
        guard !trimmed.isEmpty else {
            isSaving = false
            errorMessage = "Choose a photo or paste a link."
            return
        }

        do {
            let resolved = try await WishlistReferenceResolver.resolve(trimmed)
            let success = await store.setWishlistReference(
                item,
                imageURL: resolved.imageURL,
                pageURL: resolved.pageURL
            )
            isSaving = false

            if success {
                dismiss()
            } else {
                errorMessage = store.listsError ?? "Couldn't save that link."
            }
        } catch {
            isSaving = false
            errorMessage = error.localizedDescription
        }
    }
}

private struct LogPurchaseView: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var quantity = 1
    @State private var amount = ""
    @State private var selectedShopID: String?
    @State private var note = ""
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        ListEditorShell(title: "Log Purchase",
                        isSaving: isSaving,
                        canSave: !title.trimmed.isEmpty && parsedAmount != nil,
                        onSave: { Task { await save() } }) {
            TTCard {
                VStack(alignment: .leading, spacing: 12) {
                    TTSectionHeader(title: "What did you buy?",
                                    subtitle: "This logs it as purchased and adds to your spent total")

                    TextField("Item", text: $title)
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
                        TextField("Amount spent", text: $amount)
                            .keyboardType(.decimalPad)
                            .padding(12)
                            .background(TTTheme.canvas.opacity(0.65),
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        Text(Locale.current.currency?.identifier ?? "USD")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(TTTheme.subtleInk)
                    }

                    ShopSelector(selectedShopID: $selectedShopID)

                    TextField("Note (optional)", text: $note, axis: .vertical)
                        .textInputAutocapitalization(.sentences)
                        .padding(12)
                        .background(TTTheme.canvas.opacity(0.65),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
    }

    private var parsedAmount: Double? {
        Double(amount.replacingOccurrences(of: ",", with: "."))
    }

    private func save() async {
        guard let parsedAmount else { return }
        isSaving = true

        let selectedShop = store.selectableShops.first { $0.id == selectedShopID }
        let success = await store.addShoppingPurchase(
            title: title,
            quantity: quantity,
            amount: parsedAmount,
            shopName: selectedShop?.name,
            note: note,
            currency: Locale.current.currency?.identifier ?? "USD"
        )

        isSaving = false

        if success {
            dismiss()
        } else {
            errorMessage = store.listsError ?? "Couldn't log that purchase."
        }
    }
}

private struct LogSpendView: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss

    let item: ShoppingListItem

    @State private var amount: String
    @State private var selectedShopID: String?
    @State private var note: String
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(item: ShoppingListItem) {
        self.item = item
        _amount = State(initialValue: item.actualPrice.map { String(format: "%.2f", $0) } ?? "")
        _selectedShopID = State(initialValue: nil)
        _note = State(initialValue: item.purchaseNote ?? "")
    }

    var body: some View {
        ListEditorShell(title: "Log Spend",
                        isSaving: isSaving,
                        canSave: parsedAmount != nil,
                        onSave: { Task { await save() } }) {
            TTCard {
                VStack(alignment: .leading, spacing: 12) {
                    TTSectionHeader(title: item.title,
                                    subtitle: "How much did you actually spend?")

                    HStack(spacing: 8) {
                        TextField("Amount", text: $amount)
                            .keyboardType(.decimalPad)
                            .padding(12)
                            .background(TTTheme.canvas.opacity(0.65),
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        Text(item.currency)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(TTTheme.subtleInk)
                    }

                    ShopSelector(selectedShopID: $selectedShopID)

                    TextField("Note (optional)", text: $note, axis: .vertical)
                        .textInputAutocapitalization(.sentences)
                        .padding(12)
                        .background(TTTheme.canvas.opacity(0.65),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
        .onAppear {
            if selectedShopID == nil, let name = item.shopName {
                selectedShopID = store.selectableShops.first { $0.name == name }?.id
            }
        }
    }

    private var parsedAmount: Double? {
        Double(amount.replacingOccurrences(of: ",", with: "."))
    }

    private func save() async {
        guard let parsedAmount else { return }
        isSaving = true

        let selectedShop = store.selectableShops.first { $0.id == selectedShopID }
        let success = await store.recordShoppingSpend(
            item,
            amount: parsedAmount,
            shopName: selectedShop?.name ?? item.shopName,
            note: note
        )
        isSaving = false

        if success {
            dismiss()
        } else {
            errorMessage = store.listsError ?? "Couldn't save that amount."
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
    @State private var pickerItem: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var referenceLink = ""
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

                    PhotosPicker(selection: $pickerItem,
                                 matching: .images,
                                 photoLibrary: .shared()) {
                        Label(image == nil ? "Add reference photo" : "Change photo",
                              systemImage: "photo.on.rectangle.angled")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(TTSecondaryButtonStyle())

                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 220)
                            .frame(maxWidth: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(TTTheme.stroke, lineWidth: 1)
                            )
                    }

                    TextField("Pinterest pin or image link (optional)", text: $referenceLink)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(12)
                        .background(TTTheme.canvas.opacity(0.65),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    Text("Add a custom photo above, or paste a Pinterest pin / direct image link.")
                        .font(.caption2)
                        .foregroundStyle(TTTheme.subtleInk)

                    categoryPicker
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
        .onChange(of: pickerItem) { _, newItem in
            Task {
                guard let data = try? await newItem?.loadTransferable(type: Data.self),
                      let loaded = UIImage(data: data) else {
                    return
                }
                await MainActor.run {
                    image = loaded
                }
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

        var photoPath: String?
        var referenceURL: String?
        var referencePageURL: String?

        if let image {
            photoPath = await store.uploadWishlistPhoto(image)
            if photoPath == nil {
                isSaving = false
                errorMessage = store.listsError ?? "Couldn't upload that photo."
                return
            }
        } else if !referenceLink.trimmed.isEmpty {
            do {
                let resolved = try await WishlistReferenceResolver.resolve(referenceLink)
                referenceURL = resolved.imageURL
                referencePageURL = resolved.pageURL
            } catch {
                isSaving = false
                errorMessage = error.localizedDescription
                return
            }
        }

        let price = Double(targetPrice.replacingOccurrences(of: ",", with: "."))
        let success = await store.addWishlistItem(
            title: title,
            note: note,
            categoryID: categoryID,
            shopID: nil,
            targetPrice: price,
            currency: Locale.current.currency?.identifier ?? "USD",
            photoPath: photoPath,
            referenceURL: referenceURL,
            referencePageURL: referencePageURL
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

    @State private var selectedShopID: String?
    @State private var itemName = ""
    @State private var price = ""
    @State private var note = ""
    @State private var wishlistItemID: String?
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(shop: Shop? = nil) {
        self.shop = shop
        _selectedShopID = State(initialValue: shop?.id)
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

                    ShopSelector(selectedShopID: $selectedShopID,
                                 fallbackShopID: shop?.id,
                                 fallbackShopName: shop?.name)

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

        let selectedShop = store.selectableShops.first { $0.id == selectedShopID }
        let success = await store.addPriceEntry(
            shopID: selectedShop?.id ?? shop?.id,
            shopName: selectedShop?.name ?? shop?.name,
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

private struct EditWishlistItemView: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss

    let item: WishlistItem

    @State private var title: String
    @State private var note: String
    @State private var targetPrice: String
    @State private var categoryID: String?
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(item: WishlistItem) {
        self.item = item
        _title = State(initialValue: item.title)
        _note = State(initialValue: item.note ?? "")
        _targetPrice = State(initialValue: item.targetPrice.map { String(format: "%.2f", $0) } ?? "")
        _categoryID = State(initialValue: item.categoryID)
    }

    var body: some View {
        ListEditorShell(title: "Edit Wishlist Item",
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
                        Text(item.currency)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(TTTheme.subtleInk)
                    }

                    TextField("Notes (optional)", text: $note, axis: .vertical)
                        .textInputAutocapitalization(.sentences)
                        .padding(12)
                        .background(TTTheme.canvas.opacity(0.65),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))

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
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
    }

    private var parsedTarget: Double? {
        let trimmed = targetPrice.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return Double(trimmed.replacingOccurrences(of: ",", with: "."))
    }

    private func save() async {
        isSaving = true
        let success = await store.updateWishlistItem(
            item,
            title: title,
            note: note,
            categoryID: categoryID,
            targetPrice: parsedTarget
        )
        isSaving = false

        if success {
            dismiss()
        } else {
            errorMessage = store.listsError ?? "Couldn't save that item."
        }
    }
}

private struct EditShoppingItemView: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss

    let item: ShoppingListItem

    @State private var title: String
    @State private var quantity: Int
    @State private var estimatedPrice: String
    @State private var categoryID: String?
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(item: ShoppingListItem) {
        self.item = item
        _title = State(initialValue: item.title)
        _quantity = State(initialValue: item.quantity)
        _estimatedPrice = State(initialValue: item.estimatedPrice.map { String(format: "%.2f", $0) } ?? "")
        _categoryID = State(initialValue: item.categoryID)
    }

    var body: some View {
        ListEditorShell(title: "Edit Shopping Item",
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
                        Text(item.currency)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(TTTheme.subtleInk)
                    }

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
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
    }

    private var parsedEstimate: Double? {
        let trimmed = estimatedPrice.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return Double(trimmed.replacingOccurrences(of: ",", with: "."))
    }

    private func save() async {
        isSaving = true
        let success = await store.updateShoppingItem(
            item,
            title: title,
            quantity: quantity,
            categoryID: categoryID,
            estimatedPrice: parsedEstimate
        )
        isSaving = false

        if success {
            dismiss()
        } else {
            errorMessage = store.listsError ?? "Couldn't save that item."
        }
    }
}

private struct EditPriceEntryView: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss

    let entry: PriceEntry

    @State private var itemName: String
    @State private var price: String
    @State private var selectedShopID: String?
    @State private var note: String
    @State private var wishlistItemID: String?
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(entry: PriceEntry) {
        self.entry = entry
        _itemName = State(initialValue: entry.itemName)
        _price = State(initialValue: String(format: "%.2f", entry.price))
        _selectedShopID = State(initialValue: entry.shopID)
        _note = State(initialValue: entry.note ?? "")
        _wishlistItemID = State(initialValue: entry.wishlistItemID)
    }

    var body: some View {
        ListEditorShell(title: "Edit Price",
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
                        Text(entry.currency)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(TTTheme.subtleInk)
                    }

                    ShopSelector(selectedShopID: $selectedShopID,
                                 fallbackShopID: entry.shopID,
                                 fallbackShopName: entry.shopName)

                    TextField("Note (optional)", text: $note, axis: .vertical)
                        .textInputAutocapitalization(.sentences)
                        .padding(12)
                        .background(TTTheme.canvas.opacity(0.65),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    if !wishlistOptions.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Link to wishlist (optional)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(TTTheme.subtleInk)

                            Picker("Wishlist item", selection: $wishlistItemID) {
                                Text("None").tag(String?.none)
                                ForEach(wishlistOptions) { item in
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

    private var wishlistOptions: [WishlistItem] {
        var options = store.wishlist.filter { !$0.isFulfilled }
        if let id = entry.wishlistItemID,
           let current = store.wishlist.first(where: { $0.id == id }),
           !options.contains(where: { $0.id == id }) {
            options.insert(current, at: 0)
        }
        return options
    }

    private var parsedPrice: Double? {
        Double(price.replacingOccurrences(of: ",", with: "."))
    }

    private func save() async {
        guard let parsedPrice else { return }
        isSaving = true

        let selectedShop = store.selectableShops.first { $0.id == selectedShopID }
        let shopID = selectedShop?.id ?? (selectedShopID == nil ? nil : entry.shopID)
        let shopName: String?
        if let selectedShop {
            shopName = selectedShop.name
        } else if selectedShopID == nil {
            shopName = entry.shopID == nil ? entry.shopName : nil
        } else {
            shopName = entry.shopName
        }

        let success = await store.updatePriceEntry(
            entry,
            shopID: shopID,
            shopName: shopName,
            itemName: itemName,
            price: parsedPrice,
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

