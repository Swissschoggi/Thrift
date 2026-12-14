import SwiftUI
import MapKit

struct GoogleMapsListImportView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var urlText = ""
    @State private var isLoading = false
    @State private var result: GoogleMapsImportResult?
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if let result {
                ImportListReviewView(result: result)
            } else {
                pasteView
            }
        }
    }

    private var pasteView: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    TTCard {
                        VStack(alignment: .leading, spacing: 10) {
                            TTSectionHeader(title: "Google Maps list",
                                            subtitle: "Paste a public share link")
                            Text("Open the list in Google Maps, tap Share, copy the link, and paste it here. The list must be shared by link.")
                                .font(.footnote)
                                .foregroundStyle(TTTheme.subtleInk)
                        }
                    }

                    TTCard {
                        VStack(alignment: .leading, spacing: 12) {
                            TextField("https://maps.app.goo.gl/…", text: $urlText, axis: .vertical)
                                .keyboardType(.URL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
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

                    Button {
                        Task { await load() }
                    } label: {
                        HStack(spacing: 8) {
                            if isLoading {
                                ProgressView().tint(.white)
                            }
                            Text(isLoading ? "Loading list…" : "Load List")
                        }
                    }
                    .buttonStyle(TTPrimaryButtonStyle())
                    .disabled(isLoading || urlText.trimmed.isEmpty)
                }
                .padding(18)
            }
            .background(TTBackground())
            .navigationTitle("Import Google Maps")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }

        do {
            result = try await SupabaseService.shared.fetchGoogleMapsList(url: urlText.trimmed)
            errorMessage = nil
        } catch {
            result = nil
            errorMessage = error.localizedDescription
        }
    }
}

struct ImportListReviewView: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss

    let result: GoogleMapsImportResult

    private struct Candidate: Identifiable {
        let place: GoogleMapsImportPlace
        let shop: Shop
        let isThrift: Bool
        let duplicate: Shop?

        var id: String { place.id }
    }

    @State private var candidates: [Candidate] = []
    @State private var selectedIDs: Set<String> = []
    @State private var isPreparing = true
    @State private var isImporting = false
    @State private var autoImportedCount = 0
    @State private var inspectedCandidate: Candidate?
    @State private var errorMessage: String?

    private var thriftCandidates: [Candidate] {
        candidates.filter(\.isThrift).sorted { $0.place.sourceIndex < $1.place.sourceIndex }
    }

    private var otherCandidates: [Candidate] {
        candidates.filter { !$0.isThrift }.sorted { $0.place.sourceIndex < $1.place.sourceIndex }
    }

    private var selectedCandidates: [Candidate] {
        candidates.filter { selectedIDs.contains($0.id) }
    }

    private var matchedCandidateCount: Int {
        candidates.filter { $0.duplicate != nil }.count
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    importHeader

                    if autoImportedCount > 0 {
                        autoImportNotice
                    }

                    if isPreparing {
                        TTLoadingView(message: "Checking places…")
                            .frame(height: 220)
                    } else {
                        if !thriftCandidates.isEmpty {
                            candidateSection(title: "Likely thrift shops",
                                             subtitle: "\(thriftCandidates.count) places",
                                             candidates: thriftCandidates,
                                             allowsBulkSelection: true)
                        }

                        if !otherCandidates.isEmpty {
                            candidateSection(title: "Probably not a thrift shop",
                                             subtitle: "Review before selecting",
                                             candidates: otherCandidates,
                                             allowsBulkSelection: false)
                        }
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }

                    Button {
                        Task { await importSelected() }
                    } label: {
                        HStack(spacing: 8) {
                            if isImporting {
                                ProgressView().tint(.white)
                            }
                            Text(importButtonTitle)
                        }
                    }
                    .buttonStyle(TTPrimaryButtonStyle())
                    .disabled(selectedIDs.isEmpty || isImporting || isPreparing)
                }
                .padding(18)
            }
            .background(TTBackground())
            .navigationTitle("Review Import")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .task(id: result.id) {
                prepareCandidates()
            }
            .sheet(item: $inspectedCandidate) { candidate in
                candidateDetailView(candidate)
            }
        }
    }

    private var importHeader: some View {
        TTCard {
            VStack(alignment: .leading, spacing: 8) {
                TTSectionHeader(title: result.list.title,
                                subtitle: "\(result.count) places from Google Maps")
                Text("Every place starts unchecked. Select only the ones you want to add. Matches use nearby shops and shop names.")
                    .font(.footnote)
                    .foregroundStyle(TTTheme.subtleInk)

                if matchedCandidateCount > 0 {
                    Label(matchedCandidateCount == 1
                          ? "1 place matches a shop already in your library"
                          : "\(matchedCandidateCount) places match shops already in your library",
                          systemImage: "checkmark.seal.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(TTTheme.accent)
                }
            }
        }
    }

    private var autoImportNotice: some View {
        TTCard {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(TTTheme.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text(autoImportedCount == 1
                         ? "1 shop imported automatically"
                         : "\(autoImportedCount) shops imported automatically")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(TTTheme.ink)
                    Text("OpenStreetMap confirmed these as second-hand shops. You can edit them from their shop pages.")
                        .font(.caption)
                        .foregroundStyle(TTTheme.subtleInk)
                }
            }
        }
    }

    private var importButtonTitle: String {
        if isImporting {
            return "Importing…"
        }
        let count = selectedIDs.count
        return count == 1 ? "Import 1 Shop" : "Import \(count) Shops"
    }

    private func candidateSection(title: String,
                                  subtitle: String,
                                  candidates: [Candidate],
                                  allowsBulkSelection: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .bottom) {
                TTSectionHeader(title: title, subtitle: subtitle)
                Spacer()
                if allowsBulkSelection {
                    bulkSelectionButton(for: candidates)
                }
            }

            ForEach(candidates) { candidate in
                candidateRow(candidate)
            }
        }
    }

    @ViewBuilder
    private func bulkSelectionButton(for candidates: [Candidate]) -> some View {
        let selectable = candidates.filter { $0.duplicate == nil }
        let selected = selectable.filter { selectedIDs.contains($0.id) }

        if !selectable.isEmpty {
            Button(selected.count == selectable.count ? "Clear" : "Select All") {
                let ids = Set(selectable.map(\.id))
                if selected.count == selectable.count {
                    selectedIDs.subtract(ids)
                } else {
                    selectedIDs.formUnion(ids)
                }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(TTTheme.accent)
            .buttonStyle(.plain)
        }
    }

    private func candidateRow(_ candidate: Candidate) -> some View {
        let selected = selectedIDs.contains(candidate.id)

        return TTCard {
            HStack(alignment: .top, spacing: 12) {
                Button {
                    toggleSelection(candidate.id)
                } label: {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(selected ? TTTheme.accent : TTTheme.subtleInk)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(selected ? "Deselect \(candidate.place.name)" : "Select \(candidate.place.name)")

                Button {
                    inspectedCandidate = candidate
                } label: {
                    HStack(alignment: .top, spacing: 8) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(candidate.place.name)
                                .font(.headline)
                                .foregroundStyle(TTTheme.ink)

                            if let address = candidate.place.address, !address.isEmpty {
                                Text(address)
                                    .font(.caption)
                                    .foregroundStyle(TTTheme.subtleInk)
                            }

                            if candidate.place.osmType != nil {
                                Label("OpenStreetMap verified", systemImage: "checkmark.seal.fill")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(TTTheme.accent)
                            } else if candidate.isThrift {
                                Label("Likely thrift by name", systemImage: "sparkles")
                                    .font(.caption2)
                                    .foregroundStyle(TTTheme.subtleInk)
                            }

                            if let duplicate = candidate.duplicate {
                                Label("Already in your library: \(duplicate.name)",
                                      systemImage: "checkmark.seal.fill")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.orange)
                            }
                        }

                        Spacer()

                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(TTTheme.subtleInk)
                            .padding(.top, 2)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("View details for \(candidate.place.name)")
            }
        }
    }

    private func candidateDetailView(_ candidate: Candidate) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Map(initialPosition: .region(mapRegion(for: candidate.shop))) {
                        Marker(candidate.place.name, coordinate: candidate.shop.coordinate)
                            .tint(TTTheme.accent)
                    }
                    .frame(height: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(TTTheme.stroke, lineWidth: 1)
                    )

                    TTCard {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(candidate.place.name)
                                .font(.title3.bold())
                                .foregroundStyle(TTTheme.ink)

                            if let address = candidate.place.address, !address.isEmpty {
                                Text(address)
                                    .font(.subheadline)
                                    .foregroundStyle(TTTheme.subtleInk)
                            }

                            Text(String(format: "%.5f, %.5f",
                                        candidate.place.latitude,
                                        candidate.place.longitude))
                                .font(.caption.monospaced())
                                .foregroundStyle(TTTheme.subtleInk)

                            Divider()

                            detailLine("Classification",
                                       candidate.isThrift ? "Likely thrift shop" : "Probably not a thrift shop")
                            detailLine("OSM type", candidate.place.osmType ?? "Not verified")

                            if let duplicate = candidate.duplicate {
                                Text("Matched existing shop: \(duplicate.name)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(TTTheme.accent)
                                if !duplicate.address.isEmpty {
                                    Text(duplicate.address)
                                        .font(.caption)
                                        .foregroundStyle(TTTheme.subtleInk)
                                }
                            }
                        }
                    }

                    if let mapsURL = googleMapsURL(for: candidate.place) {
                        Link(destination: mapsURL) {
                            Label("Open in Google Maps", systemImage: "arrow.up.right.square")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(TTSecondaryButtonStyle())
                    }

                    Button {
                        toggleSelection(candidate.id)
                    } label: {
                        Label(selectedIDs.contains(candidate.id) ? "Remove from Import" : "Select for Import",
                              systemImage: selectedIDs.contains(candidate.id) ? "minus.circle" : "plus.circle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(TTPrimaryButtonStyle())
                }
                .padding(18)
            }
            .background(TTBackground())
            .navigationTitle("Shop Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { inspectedCandidate = nil }
                }
            }
        }
    }

    private func detailLine(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(TTTheme.subtleInk)
                .frame(width: 96, alignment: .leading)
            Text(value)
                .font(.caption)
                .foregroundStyle(TTTheme.ink)
        }
    }

    private func mapRegion(for shop: Shop) -> MKCoordinateRegion {
        MKCoordinateRegion(center: shop.coordinate,
                           latitudinalMeters: 600,
                           longitudinalMeters: 600)
    }

    private func googleMapsURL(for place: GoogleMapsImportPlace) -> URL? {
        var components = URLComponents(string: "https://www.google.com/maps/search/")
        var items = [
            URLQueryItem(name: "api", value: "1"),
            URLQueryItem(name: "query", value: "\(place.latitude),\(place.longitude)"),
        ]
        if let placeID = place.googlePlaceID, !placeID.isEmpty {
            items.append(URLQueryItem(name: "query_place_id", value: placeID))
        }
        components?.queryItems = items
        return components?.url
    }

    private func toggleSelection(_ id: String) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
    }

    private func prepareCandidates() {
        isPreparing = true
        defer { isPreparing = false }

        let allCandidates = result.places.map { place in
            let shop = Shop(
                id: "google:\(place.googlePlaceID ?? place.googleCID ?? String(place.sourceIndex))",
                name: place.name,
                latitude: place.latitude,
                longitude: place.longitude,
                address: place.address ?? ""
            )
            let duplicate = store.matchExistingShop(name: place.name,
                                                    address: place.address,
                                                    near: shop.coordinate)

            return Candidate(
                place: place,
                shop: shop,
                isThrift: ShopClassifier.isEstablishedThrift(shop),
                duplicate: duplicate
            )
        }

        var remaining: [Candidate] = []
        var importedKeys = Set<String>()
        var imported = 0

        for candidate in allCandidates {
            guard candidate.place.autoImportEligible == true,
                  candidate.duplicate == nil,
                  !importedKeys.contains(autoImportKey(for: candidate.shop)) else {
                remaining.append(candidate)
                continue
            }

            importedKeys.insert(autoImportKey(for: candidate.shop))
            _ = store.addCustomShop(
                name: candidate.place.name,
                address: candidate.place.address ?? "",
                coordinate: candidate.shop.coordinate,
                phoneNumber: nil,
                websiteURLString: nil
            )
            imported += 1
        }

        candidates = remaining
        autoImportedCount = imported
    }

    private func autoImportKey(for shop: Shop) -> String {
        "\(shop.name.lowercased())|\(Int((shop.latitude * 10_000).rounded()))|\(Int((shop.longitude * 10_000).rounded()))"
    }

    private func importSelected() async {
        isImporting = true
        defer { isImporting = false }

        for candidate in selectedCandidates {
            _ = store.addCustomShop(
                name: candidate.place.name,
                address: candidate.place.address ?? "",
                coordinate: candidate.shop.coordinate,
                phoneNumber: nil,
                websiteURLString: nil
            )
        }

        errorMessage = nil
        dismiss()
    }
}
