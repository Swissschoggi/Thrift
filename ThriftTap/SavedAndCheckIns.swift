import SwiftUI
import Charts
import Foundation

struct SavedView: View {
    @EnvironmentObject var store: ShopStore
    @Environment(\.dismiss) private var dismiss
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
            VStack(spacing: 0) {
                if !store.savedShops.isEmpty {
                    TTSearchField(placeholder: "Search saved shops", text: $searchText)
                        .padding(.horizontal)
                        .padding(.top, 8)
                        .padding(.bottom, 4)
                }

                Group {
                if store.savedShops.isEmpty {
                    TTEmptyState(icon: "heart",
                                 title: "No saved shops yet",
                                 message: "Tap the heart on a shop to keep it here for later.")
                } else if filteredShops.isEmpty {
                    TTEmptyState(icon: "magnifyingglass",
                                 title: "No matches",
                                 message: "No saved shops match \"\(searchText)\".")
                } else {
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(filteredShops) { shop in
                                ShopRow(shop: shop)
                                    .onTapGesture { presentedShop = shop }
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                    }
                }
            }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(TTBackground())
            .toolbarBackground(.hidden, for: .navigationBar)
            .navigationTitle("Saved")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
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
    @Environment(\.dismiss) private var dismiss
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
            VStack(spacing: 0) {
                if !store.visits.isEmpty {
                    TTSearchField(placeholder: "Search check-ins", text: $searchText)
                        .padding(.horizontal)
                        .padding(.top, 8)
                        .padding(.bottom, 4)
                }

                Group {
                if store.visits.isEmpty {
                    TTEmptyState(icon: "mappin.circle",
                                 title: "No check-ins yet",
                                 message: "Visit a shop and check in to log it here.")
                } else if filteredVisits.isEmpty {
                    TTEmptyState(icon: "magnifyingglass",
                                 title: "No matches",
                                 message: "No check-ins match \"\(searchText)\".")
                } else {
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            if searchText.trimmed.isEmpty {
                                visitInsightsCard
                            }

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
                        .frame(maxWidth: .infinity)
                        .padding()
                    }
                }
            }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(TTBackground())
            .toolbarBackground(.hidden, for: .navigationBar)
            .navigationTitle("Check-ins")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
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

    private var visitInsights: VisitInsights {
        VisitInsightsBuilder.build(from: store.visits)
    }

    private var visitInsightsCard: some View {
        let insights = visitInsights
        return TTCard {
            VStack(alignment: .leading, spacing: 12) {
                TTSectionHeader(title: "Visit history",
                                subtitle: "Your check-ins over the last 6 months")

                HStack(spacing: 10) {
                    insightCell(title: "Total", value: "\(insights.totalVisits)")
                    insightCell(title: "This month", value: "\(insights.visitsThisMonth)")
                    insightCell(title: "Shops", value: "\(insights.uniqueShops)")
                }

                Chart(insights.monthly) { point in
                    BarMark(
                        x: .value("Month", point.month, unit: .month),
                        y: .value("Visits", point.count)
                    )
                    .foregroundStyle(TTTheme.accent)
                    .cornerRadius(4)
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .month)) { _ in
                        AxisValueLabel(format: .dateTime.month(.abbreviated))
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading)
                }
                .frame(height: 130)

                HStack(spacing: 8) {
                    Text(visitTrendText(insights))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(insights.monthOverMonthChange >= 0
                                         ? TTTheme.accent
                                         : TTTheme.subtleInk)
                    Spacer()
                    Text(String(format: "%.1f per month", insights.averagePerMonth))
                        .font(.caption)
                        .foregroundStyle(TTTheme.subtleInk)
                }

                if let topName = insights.topShopName {
                    Label("\(topName) · \(insights.topShopVisits) visit\(insights.topShopVisits == 1 ? "" : "s")",
                          systemImage: "heart.fill")
                        .font(.caption)
                        .foregroundStyle(TTTheme.subtleInk)
                }
            }
        }
    }

    private func insightCell(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption)
                .foregroundStyle(TTTheme.subtleInk)
            Text(value)
                .font(.title3.bold())
                .foregroundStyle(TTTheme.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(TTTheme.canvas.opacity(0.55),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func visitTrendText(_ insights: VisitInsights) -> String {
        let change = insights.monthOverMonthChange
        if change > 0 {
            return "+\(change) vs last month"
        } else if change < 0 {
            return "\(change) vs last month"
        }
        return "Same as last month"
    }
}
