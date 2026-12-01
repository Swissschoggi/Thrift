import SwiftUI

struct SavedView: View {
    @EnvironmentObject var store: ShopStore
    @State private var presentedShop: Shop?
    @State private var searchText = ""

    private var filteredShops: [Shop] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return store.savedShops }
        return store.savedShops.filter { shop in
            shop.name.localizedCaseInsensitiveContains(query)
                || shop.address.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if store.savedShops.isEmpty {
                    ContentUnavailableView("No saved shops yet",
                                            systemImage: "heart",
                                            description: Text("Tap the heart on a shop to keep it here for later."))
                } else if filteredShops.isEmpty {
                    ContentUnavailableView("No matches",
                                            systemImage: "magnifyingglass",
                                            description: Text("No saved shops match \"\(searchText)\"."))
                } else {
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(filteredShops) { shop in
                                ShopRow(shop: shop)
                                    .onTapGesture { presentedShop = shop }
                            }
                        }
                        .padding()
                    }
                }
            }
            .navigationTitle("Saved")
            .searchable(text: $searchText, prompt: "Search saved shops")
            .toolbar {
                if !store.savedShops.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Text("\(store.savedShops.count)")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .sheet(item: $presentedShop) { shop in ShopDetailView(shop: shop) }
        }
    }
}

struct CheckInsView: View {
    @EnvironmentObject var store: ShopStore
    @State private var presentedShop: Shop?
    @State private var editingVisit: Visit?
    @State private var noteDraft = ""
    @State private var showingNoteEditor = false
    @State private var searchText = ""

    private var filteredVisits: [Visit] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return store.visits }
        return store.visits.filter { visit in
            visit.shop.name.localizedCaseInsensitiveContains(query)
                || visit.shop.address.localizedCaseInsensitiveContains(query)
                || (visit.note?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if store.visits.isEmpty {
                    ContentUnavailableView("No check-ins yet",
                                            systemImage: "mappin.circle",
                                            description: Text("Visit a shop and check in to log it here."))
                } else if filteredVisits.isEmpty {
                    ContentUnavailableView("No matches",
                                            systemImage: "magnifyingglass",
                                            description: Text("No check-ins match \"\(searchText)\"."))
                } else {
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(filteredVisits) { visit in
                                VStack(alignment: .leading, spacing: 6) {
                                    ShopRow(shop: visit.shop)
                                        .onTapGesture { presentedShop = visit.shop }

                                    HStack(spacing: 8) {
                                        Label(
                                            visit.date.formatted(date: .abbreviated, time: .shortened),
                                            systemImage: "calendar"
                                        )
                                        if let note = visit.note, !note.isEmpty {
                                            Text("• \(note)")
                                                .lineLimit(1)
                                        }
                                    }
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 4)
                                }
                                .contextMenu {
                                    Button {
                                        editingVisit = visit
                                        noteDraft = visit.note ?? ""
                                        showingNoteEditor = true
                                    } label: {
                                        Label("Edit Note", systemImage: "note.text")
                                    }

                                    Button(role: .destructive) {
                                        store.removeVisit(visit)
                                    } label: {
                                        Label("Remove Visit", systemImage: "trash")
                                    }
                                }
                            }
                        }
                        .padding()
                    }
                }
            }
            .navigationTitle("Check-ins")
            .searchable(text: $searchText, prompt: "Search check-ins")
            .toolbar {
                if !store.visits.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Text("\(store.visits.count)")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .sheet(item: $presentedShop) { shop in ShopDetailView(shop: shop) }
            .alert("Visit Note", isPresented: $showingNoteEditor) {
                TextField("Note", text: $noteDraft)
                Button("Save") {
                    if let editingVisit {
                        store.updateVisitNote(editingVisit, note: noteDraft)
                    }
                    editingVisit = nil
                    noteDraft = ""
                }
                Button("Cancel", role: .cancel) {
                    editingVisit = nil
                    noteDraft = ""
                }
            } message: {
                Text("Add a note about this visit.")
            }
        }
    }
}
