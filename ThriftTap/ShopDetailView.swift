import SwiftUI
import MapKit
import UIKit

struct ShopDetailView: View {
    @EnvironmentObject var store: ShopStore
    @EnvironmentObject var trips: TripStore
    @EnvironmentObject var session: UserSession
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let shop: Shop

    private enum DetailSheet: String, Identifiable {
        case checkIn
        case issue

        var id: String { rawValue }
    }

    @State private var activeSheet: DetailSheet?
    @State private var showingDeleteConfirmation = false
    @State private var showingLogin = false
    @State private var showingLogPrice = false
    @State private var showingSuggestEdit = false
    @State private var showingAdminEdit = false
    @State private var selectedEvent: ShopEvent?

    private var current: Shop {
        store.shop(withID: shop.id) ?? shop
    }

    private var shopVisits: [Visit] {
        store.visits(for: current)
    }

    private var shopEvents: [ShopEvent] {
        store.events(for: current)
    }

    private var consensus: ShopConsensus {
        store.consensus(for: current)
    }

    private var distanceText: String {
        store.distanceText(for: current)
    }

    private var phoneURL: URL? {
        guard let phone = current.phoneNumber else { return nil }
        let digits = phone.filter { $0.isNumber || $0 == "+" }
        guard !digits.isEmpty else { return nil }
        return URL(string: "tel://\(digits)")
    }

    private var websiteURL: URL? {
        guard let raw = current.websiteURLString else { return nil }
        return URL(string: raw)
    }

    private var websiteHost: String? {
        guard let url = websiteURL, let host = url.host else { return nil }
        return host.replacingOccurrences(of: "www.", with: "")
    }

    private var noteBinding: Binding<String> {
        Binding(
            get: { store.note(for: current) },
            set: { store.setNote($0, for: current) }
        )
    }

    private var shareText: String {
        let query = current.name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? current.name
        let maps = "https://maps.apple.com/?ll=\(current.latitude),\(current.longitude)&q=\(query)"
        var lines = [current.name]
        if !current.address.isEmpty {
            lines.append(current.address)
        }
        lines.append(maps)
        return lines.joined(separator: "\n")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    wishlistMatchBadge
                    mapPreview
                    info
                    ShopPhotosSection(shop: current)
                    scheduleSection
                    if !shopEvents.isEmpty {
                        eventsSection
                    }
                    if let publicNotes = current.publicNotes, !publicNotes.isEmpty {
                        section(title: "Public Notes") {
                            Text(publicNotes)
                                .font(.subheadline)
                                .foregroundStyle(TTTheme.ink)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    consensusSection
                    categories
                    ratingSection
                    amenitiesSection
                    priceTierSection
                    notes
                    visitsSection
                    pricesSection
                    actions
                }
                .padding(18)
            }
            .background(TTBackground())
            .toolbarBackground(.hidden, for: .navigationBar)
            .task { [store, shop] in
                store.syncReports(for: [shop], force: true)
                store.syncEvents()
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(item: $activeSheet) { sheet in
                switch sheet {
                case .checkIn:
                    CheckInSheet(shop: current) { note in
                        store.checkIn(current, note: note)
                    }
                case .issue:
                    ShopIssueReportView(shop: current)
                        .environmentObject(store)
                }
            }
            .sheet(isPresented: $showingLogin) {
                LoginView()
            }
            .sheet(isPresented: $showingLogPrice) {
                AddPriceEntryView(shop: current)
                    .environmentObject(store)
            }
            .sheet(isPresented: $showingSuggestEdit) {
                SuggestEditView(shop: current)
            }
            .sheet(isPresented: $showingAdminEdit) {
                AddShopView(shopToEdit: current)
                    .environmentObject(store)
            }
            .sheet(item: $selectedEvent) { event in
                EventDetailView(event: event)
            }
            .confirmationDialog("Remove this shop?",
                                isPresented: $showingDeleteConfirmation,
                                titleVisibility: .visible) {
                Button("Remove Shop", role: .destructive) {
                    store.deleteCustomShop(current)
                    dismiss()
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("This removes \(current.name) from the shops you added.")
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(current.name)
                .font(.system(.title2, design: .rounded).weight(.bold))
                .foregroundStyle(TTTheme.ink)
            HStack(spacing: 10) {
                if !distanceText.isEmpty {
                    Text(distanceText)
                }
                if !shopVisits.isEmpty {
                    Label("\(shopVisits.count) visit\(shopVisits.count == 1 ? "" : "s")",
                          systemImage: "checkmark.seal")
                }
                if let open = current.openState {
                    Label(open ? "Open now" : "Closed now",
                          systemImage: open ? "clock.badge.checkmark" : "clock.badge.xmark")
                        .foregroundStyle(open ? TTTheme.accent : .red)
                }
            }
            .font(.subheadline)
            .foregroundStyle(TTTheme.subtleInk)
        }
    }

    @ViewBuilder
    private var wishlistMatchBadge: some View {
        let matches = store.wishlistMatchItems(for: current)
        if let first = matches.first {
            Label(matches.count > 1
                  ? "\(matches.count) wishlist matches"
                  : "Matches your wishlist: \(first.title)",
                  systemImage: "sparkles")
                .font(.caption.weight(.semibold))
                .foregroundStyle(TTTheme.accent)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(TTTheme.accentSoft, in: Capsule(style: .continuous))
        }
    }

    private var mapPreview: some View {
        Map(initialPosition: .region(MKCoordinateRegion(
            center: current.coordinate,
            latitudinalMeters: 900,
            longitudinalMeters: 900
        ))) {
            Marker(current.name, coordinate: current.coordinate)
                .tint(TTTheme.accent)
        }
        .frame(height: 150)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(alignment: .bottomTrailing) {
            Button {
                openDirections(mode: MKLaunchOptionsDirectionsModeDriving)
            } label: {
                Label("Directions", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: Capsule(style: .continuous))
                    .overlay(Capsule(style: .continuous).strokeBorder(TTTheme.stroke))
            }
            .buttonStyle(.plain)
            .padding(8)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(TTTheme.stroke, lineWidth: 1)
                .allowsHitTesting(false)
        )
    }

    @ViewBuilder
    private var scheduleSection: some View {
        if let schedule = current.schedule, schedule.hasContent {
            section(title: "Hours & Schedule") {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(schedule.summaryLines, id: \.self) { line in
                        Text(line)
                            .font(.subheadline)
                            .foregroundStyle(TTTheme.ink)
                    }

                    if !schedule.seasons.isEmpty {
                        Divider()
                        ForEach(schedule.seasons) { season in
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "sun.max")
                                    .foregroundStyle(TTTheme.accent)
                                    .frame(width: 20)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(season.name.isEmpty ? "Seasonal hours" : season.name)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(TTTheme.ink)
                                    Text("\(ShopSchedule.monthName(season.startMonth)) \(season.startDay) – \(ShopSchedule.monthName(season.endMonth)) \(season.endDay)")
                                        .font(.caption)
                                        .foregroundStyle(TTTheme.subtleInk)
                                    if let note = season.note, !note.isEmpty {
                                        Text(note)
                                            .font(.caption)
                                            .foregroundStyle(TTTheme.subtleInk)
                                    }
                                }
                            }
                        }
                    }

                    let upcoming = schedule.specials
                        .filter { $0.date >= Calendar.current.startOfDay(for: Date()) }
                        .sorted { $0.date < $1.date }
                        .prefix(5)

                    if !upcoming.isEmpty {
                        Divider()
                        ForEach(Array(upcoming)) { special in
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: special.isClosed ? "calendar.badge.exclamationmark" : "calendar")
                                    .foregroundStyle(special.isClosed ? .red : TTTheme.accent)
                                    .frame(width: 20)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(special.date.formatted(date: .abbreviated, time: .omitted))
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(TTTheme.ink)
                                    Text(special.isClosed
                                         ? "Closed"
                                         : special.intervals.map {
                                             "\(ShopSchedule.timeText($0.openMinutes))–\(ShopSchedule.timeText($0.closeMinutes))"
                                         }.joined(separator: ", "))
                                        .font(.caption)
                                        .foregroundStyle(TTTheme.subtleInk)
                                    if let note = special.note, !note.isEmpty {
                                        Text(note)
                                            .font(.caption)
                                            .foregroundStyle(TTTheme.subtleInk)
                                    }
                                }
                            }
                        }
                    }

                    if let notes = schedule.notes, !notes.isEmpty {
                        Divider()
                        Text(notes)
                            .font(.caption)
                            .foregroundStyle(TTTheme.subtleInk)
                    }
                }
            }
        } else {
            let hours = current.openingHours?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let legacyNotes = current.scheduleNotes?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !hours.isEmpty || !legacyNotes.isEmpty {
                section(title: "Hours & Schedule") {
                    VStack(alignment: .leading, spacing: 10) {
                        if !hours.isEmpty {
                            Label(hours, systemImage: "clock")
                        }
                        if !legacyNotes.isEmpty {
                            Label(legacyNotes, systemImage: "calendar")
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(TTTheme.ink)
                }
            }
        }
    }

    private var eventsSection: some View {
        section(title: "Events at this shop") {
            VStack(spacing: 10) {
                ForEach(shopEvents) { event in
                    Button {
                        Haptics.tap()
                        selectedEvent = event
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: event.kind.icon)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(TTTheme.accent)
                                .frame(width: 26)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(event.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(TTTheme.ink)
                                    .lineLimit(1)
                                Text(event.dateRangeText)
                                    .font(.caption)
                                    .foregroundStyle(TTTheme.subtleInk)
                            }

                            Spacer(minLength: 6)

                            if event.isLive {
                                Text("LIVE")
                                    .font(.system(size: 9, weight: .bold))
                                    .tracking(0.5)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .foregroundStyle(.white)
                                    .background(TTTheme.accent, in: Capsule(style: .continuous))
                            }

                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(TTTheme.subtleInk)
                        }
                        .padding(10)
                        .background(TTTheme.accentSoft,
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(TTPressableStyle(scale: 0.98))
                }
            }
        }
    }

    private var info: some View {
        section(title: "Details") {
            VStack(alignment: .leading, spacing: 12) {
                if !current.address.isEmpty {
                    Label(current.address, systemImage: "mappin.and.ellipse")
                }
                if let phone = current.phoneNumber, !phone.isEmpty {
                    Label(phone, systemImage: "phone")
                }
                if let host = websiteHost {
                    Label(host, systemImage: "globe")
                }
                if let last = shopVisits.first {
                    Label("Last visit \(last.date.formatted(date: .abbreviated, time: .shortened))",
                          systemImage: "clock")
                }
                if store.isCustomShop(current) {
                    Label("Added by you", systemImage: "person.crop.circle")
                        .foregroundStyle(TTTheme.accent)
                }
                if store.isExternalShop(current) {
                    Label("Indexed from OpenStreetMap", systemImage: "globe")
                        .foregroundStyle(TTTheme.accent)
                }
            }
            .font(.subheadline)
            .foregroundStyle(TTTheme.ink)
        }
    }

    @ViewBuilder
    private var consensusSection: some View {
        if consensus.reportCount > 0 {
            TTCard {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        TTSectionHeader(title: "What people report")
                        Spacer()
                        if store.isLoadingReports {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Text("\(consensus.reportCount) report\(consensus.reportCount == 1 ? "" : "s")")
                                .font(.caption)
                                .foregroundStyle(TTTheme.subtleInk)
                        }
                    }

                    if let average = consensus.ratingAverage {
                        consensusRow(title: "Rating",
                                     value: String(format: "%.1f / 5", average),
                                     confidence: consensus.ratingConfidence,
                                     detail: "\(consensus.ratingCount) rating\(consensus.ratingCount == 1 ? "" : "s")")
                    }

                    if let tier = consensus.dominantPriceTier {
                        let confidence = Int((consensus.priceConfidence * 100).rounded())
                        consensusRow(title: "Price",
                                     value: "\(tier.symbol) · \(confidence)% of reports",
                                     confidence: consensus.priceConfidence,
                                     detail: "\(tier.rawValue) · \(consensus.priceCount) price report\(consensus.priceCount == 1 ? "" : "s")")
                    }

                    let topCategories = consensus.topCategories
                        .filter { $0.confidence > 0.4 }
                        .prefix(4)
                    if !topCategories.isEmpty {
                        consensusChips(title: "Categories",
                                       items: topCategories.map {
                                           (name: categoryName($0.id), confidence: $0.confidence)
                                       })
                    }

                    let topAmenities = consensus.topAmenities
                        .filter { $0.confidence > 0.4 }
                        .prefix(4)
                    if !topAmenities.isEmpty {
                        consensusChips(title: "Amenities",
                                       items: topAmenities.map {
                                           (name: amenityName($0.id), confidence: $0.confidence)
                                       })
                    }
                }
            }
        }
    }

    private func consensusRow(title: String,
                              value: String,
                              confidence: Double,
                              detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.subheadline.weight(.medium))
                Spacer()
                Text(value)
                    .font(.subheadline)
            }
            TTConfidenceBar(value: confidence)
            Text("\(Int((confidence * 100).rounded()))% agreement · \(detail)")
                .font(.caption2)
                .foregroundStyle(TTTheme.subtleInk)
        }
    }

    private func consensusChips(title: String,
                                items: [(name: String, confidence: Double)]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.subheadline.weight(.medium))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                        Text("\(item.name) \(Int((item.confidence * 100).rounded()))%")
                            .font(.caption)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(TTTheme.accentSoft, in: Capsule(style: .continuous))
                    }
                }
            }
        }
    }

    private func categoryName(_ id: String) -> String {
        store.availableCategories.first { $0.id == id }?.name ?? id
    }

    private func amenityName(_ id: String) -> String {
        ShopAmenity.presets.first { $0.id == id }?.name ?? id
    }

    private func section<Content: View>(title: String,
                                        @ViewBuilder content: () -> Content) -> some View {
        TTCard {
            VStack(alignment: .leading, spacing: 12) {
                TTSectionHeader(title: title)
                content()
            }
        }
    }

    private var categories: some View {
        section(title: "Your Categories") {
            TTFlowLayout(spacing: 8, lineSpacing: 8) {
                ForEach(store.availableCategories) { category in
                    TTPill(category.name, isSelected: store.isTagged(current, with: category)) {
                        requireAccount {
                            withAnimation(.spring(response: 0.32, dampingFraction: 0.75)) {
                                store.toggleTag(category, for: current)
                            }
                        }
                    }
                }
            }
        }
    }

    private var ratingSection: some View {
        section(title: "Your Rating") {
            HStack(spacing: 12) {
                TTStarRating(rating: Binding(
                    get: { store.rating(for: current) ?? 0 },
                    set: { value in
                        requireAccount {
                            store.setRating(value, for: current)
                        }
                    }
                ))
                Spacer()
                if let rating = store.rating(for: current) {
                    Text("\(rating)/5")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(TTTheme.subtleInk)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(TTTheme.accentSoft, in: Capsule(style: .continuous))
                }
            }
        }
    }

    private var amenitiesSection: some View {
        section(title: "Your Amenities") {
            TTFlowLayout(spacing: 8, lineSpacing: 8) {
                ForEach(ShopAmenity.presets) { amenity in
                    TTPill(amenity.name,
                           systemImage: amenity.icon,
                           isSelected: store.hasAmenity(amenity, for: current)) {
                        requireAccount {
                            withAnimation(.spring(response: 0.32, dampingFraction: 0.75)) {
                                store.toggleAmenity(amenity, for: current)
                            }
                        }
                    }
                }
            }
        }
    }

    private var priceTierSection: some View {
        section(title: "Your Price Range") {
            TTFlowLayout(spacing: 8, lineSpacing: 8) {
                ForEach(ShopPriceTier.allCases) { tier in
                    TTPill("\(tier.symbol) \(tier.rawValue)",
                           isSelected: store.priceTier(for: current) == tier) {
                        requireAccount {
                            withAnimation(.spring(response: 0.32, dampingFraction: 0.75)) {
                                store.setPriceTier(store.priceTier(for: current) == tier ? nil : tier,
                                                   for: current)
                            }
                        }
                    }
                }
            }
        }
    }

    private var notes: some View {
        section(title: "My Notes") {
            ZStack(alignment: .topLeading) {
                TextEditor(text: noteBinding)
                    .frame(minHeight: 90)
                    .scrollContentBackground(.hidden)
                    .foregroundStyle(TTTheme.ink)
                    .padding(8)
                    .background(TTTheme.canvas.opacity(0.65),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                if store.note(for: current).isEmpty {
                    Text("Add a note for your next visit…")
                        .foregroundStyle(TTTheme.subtleInk.opacity(0.6))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 16)
                        .allowsHitTesting(false)
                }
            }
        }
    }

    private var visitsSection: some View {
        section(title: "Visits") {
            VStack(alignment: .leading, spacing: 10) {
                if shopVisits.isEmpty {
                    Text("No visits yet. Check in when you stop by.")
                        .font(.subheadline)
                        .foregroundStyle(TTTheme.subtleInk)
                } else {
                    ForEach(Array(shopVisits.prefix(3))) { visit in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "mappin.circle.fill")
                                .foregroundStyle(TTTheme.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(visit.date.formatted(date: .abbreviated, time: .shortened))
                                    .font(.subheadline)
                                    .foregroundStyle(TTTheme.ink)
                                if let note = visit.note, !note.isEmpty {
                                    Text(note)
                                        .font(.caption)
                                        .foregroundStyle(TTTheme.subtleInk)
                                }
                            }
                            Spacer()
                        }
                    }
                }
            }
        }
    }

    private var actions: some View {
        VStack(spacing: 12) {
            directionsAction
            saveCheckInActions
            contactActions
            tripShareActions
            priceAction
            suggestEditAction
            adminEditAction
            manageActions
            reportAction
        }
    }

    private var directionsAction: some View {
        Menu {
            Button {
                openDirections(mode: MKLaunchOptionsDirectionsModeWalking)
            } label: {
                Label("Walking", systemImage: "figure.walk")
            }
            Button {
                openDirections(mode: MKLaunchOptionsDirectionsModeDriving)
            } label: {
                Label("Driving", systemImage: "car")
            }
            Button {
                openDirections(mode: MKLaunchOptionsDirectionsModeTransit)
            } label: {
                Label("Transit", systemImage: "bus")
            }
        } label: {
            Label("Directions", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(TTPrimaryButtonStyle())
    }

    private var saveCheckInActions: some View {
        HStack(spacing: 10) {
            Button {
                requireAccount {
                    store.toggleSaved(current)
                }
            } label: {
                Label(store.isSaved(current) ? "Saved" : "Save",
                      systemImage: store.isSaved(current) ? "heart.fill" : "heart")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(TTSecondaryButtonStyle())

            Button {
                requireAccount {
                    activeSheet = .checkIn
                }
            } label: {
                Label(store.isCheckedIn(current) ? "Check In Again" : "Check In",
                      systemImage: "mappin.circle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(TTSecondaryButtonStyle())
        }
    }

    private var contactActions: some View {
        HStack(spacing: 10) {
            if let phoneURL {
                Button {
                    openURL(phoneURL)
                } label: {
                    Label("Call", systemImage: "phone.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(TTSecondaryButtonStyle())
            }

            if let websiteURL {
                Link(destination: websiteURL) {
                    Label("Website", systemImage: "safari")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(TTSecondaryButtonStyle())
            }

            if !current.address.isEmpty {
                Button {
                    UIPasteboard.general.string = current.address
                    Haptics.tap()
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(TTSecondaryButtonStyle())
            }
        }
    }

    private var tripShareActions: some View {
        HStack(spacing: 10) {
            Button {
                requireAccount {
                    store.toggleTrip(current)
                }
            } label: {
                Label(trips.contains(current.id) ? "In Trip" : "Add to Trip",
                      systemImage: trips.contains(current.id) ? "checkmark.circle.fill" : "map")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(TTSecondaryButtonStyle())

            ShareLink(item: shareText) {
                Label("Share", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(TTSecondaryButtonStyle())
        }
    }

    private var priceAction: some View {
        Button {
            requireAccount {
                showingLogPrice = true
            }
        } label: {
            Label("Log a Price", systemImage: "tag")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(TTSecondaryButtonStyle())
    }

    @ViewBuilder
    private var pricesSection: some View {
        let entries = Array(store.priceEntries.filter { $0.shopID == current.id }.prefix(4))

        if !entries.isEmpty {
            section(title: "Prices you've logged") {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(entries) { entry in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "tag.fill")
                                .foregroundStyle(TTTheme.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.itemName)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(TTTheme.ink)
                                Text(entry.createdAt.formatted(date: .abbreviated, time: .omitted))
                                    .font(.caption2)
                                    .foregroundStyle(TTTheme.subtleInk)
                            }
                            Spacer()
                            Text(entry.price, format: .currency(code: entry.currency))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(TTTheme.accent)
                        }
                    }
                }
            }
        }
    }

    private var suggestEditAction: some View {
        Button {
            requireAccount {
                showingSuggestEdit = true
            }
        } label: {
            Label("Suggest an Edit", systemImage: "pencil.and.list.clipboard")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(TTSecondaryButtonStyle())
    }

    @ViewBuilder
    private var adminEditAction: some View {
        if session.currentUser?.isAdmin == true {
            Button {
                showingAdminEdit = true
            } label: {
                Label("Admin Edit", systemImage: "pencil")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(TTSecondaryButtonStyle())
        }
    }

    @ViewBuilder
    private var manageActions: some View {
        if store.isCustomShop(current) {
            Button(role: .destructive) {
                requireAccount {
                    showingDeleteConfirmation = true
                }
            } label: {
                Label("Remove Shop", systemImage: "trash")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(TTSecondaryButtonStyle())
        }
    }

    private var reportAction: some View {
        Button {
            requireAccount {
                Haptics.tap()
                activeSheet = .issue
            }
        } label: {
            Label("Report Wrong or Outdated Info", systemImage: "exclamationmark.bubble")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(TTSecondaryButtonStyle())
    }

    private func requireAccount(_ action: () -> Void) {
        guard session.isLoggedIn else {
            Haptics.tap()
            showingLogin = true
            return
        }
        action()
    }

    private func openDirections(mode: String) {
        let placemark = MKPlacemark(coordinate: current.coordinate)
        let item = MKMapItem(placemark: placemark)
        item.name = current.name
        _ = item.openInMaps(launchOptions: [
            MKLaunchOptionsDirectionsModeKey: mode
        ])
    }
}

private struct CheckInSheet: View {
    let shop: Shop
    let onCheckIn: (String?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var note = ""

    var body: some View {
        NavigationStack {
            ZStack {
                TTBackground()
                VStack(alignment: .leading, spacing: 16) {
                    TTCard {
                        VStack(alignment: .leading, spacing: 12) {
                            TTSectionHeader(title: "Log a visit", subtitle: shop.name)
                            TextField("Note (optional)", text: $note, axis: .vertical)
                                .foregroundStyle(TTTheme.ink)
                                .padding(12)
                                .background(TTTheme.canvas.opacity(0.65),
                                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(TTTheme.stroke, lineWidth: 1)
                                )
                        }
                    }

                    Button {
                        Haptics.success()
                        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
                        onCheckIn(trimmed.isEmpty ? nil : trimmed)
                        dismiss()
                    } label: {
                        Label("Check In", systemImage: "mappin.circle.fill")
                    }
                    .buttonStyle(TTPrimaryButtonStyle())

                    Spacer()
                }
                .padding(18)
            }
            .navigationTitle("Check In")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

private struct ShopIssueReportView: View {
    @EnvironmentObject var store: ShopStore
    @Environment(\.dismiss) private var dismiss
    let shop: Shop

    @State private var reason: ShopIssueReason = .closed
    @State private var note = ""
    @State private var showingResult = false
    @State private var reportSucceeded = false

    var body: some View {
        NavigationStack {
            ZStack {
                TTBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        TTCard {
                            VStack(alignment: .leading, spacing: 10) {
                                TTSectionHeader(title: "What's wrong?", subtitle: shop.name)
                                ForEach(ShopIssueReason.allCases) { option in
                                    Button {
                                        Haptics.tap()
                                        withAnimation(.spring(response: 0.32, dampingFraction: 0.75)) {
                                            reason = option
                                        }
                                    } label: {
                                        HStack(spacing: 10) {
                                            Image(systemName: option.icon)
                                                .foregroundStyle(reason == option ? TTTheme.accent : TTTheme.subtleInk)
                                                .frame(width: 22)
                                            Text(option.rawValue)
                                                .foregroundStyle(TTTheme.ink)
                                                .multilineTextAlignment(.leading)
                                            Spacer()
                                            Image(systemName: reason == option ? "checkmark.circle.fill" : "circle")
                                                .foregroundStyle(reason == option ? TTTheme.accent : TTTheme.subtleInk)
                                        }
                                        .padding(.vertical, 7)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(TTPressableStyle(scale: 0.98))
                                }
                            }
                        }

                        TTCard {
                            VStack(alignment: .leading, spacing: 10) {
                                TTSectionHeader(title: "Details", subtitle: "Optional")
                                TextField("What should be corrected?", text: $note, axis: .vertical)
                                    .foregroundStyle(TTTheme.ink)
                                    .padding(12)
                                    .background(TTTheme.canvas.opacity(0.65),
                                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(TTTheme.stroke, lineWidth: 1)
                                    )
                            }
                        }

                        Button {
                            Haptics.tap()
                            Task { @MainActor in
                                reportSucceeded = await store.reportIssue(for: shop,
                                                                          reason: reason,
                                                                          note: note)
                                showingResult = true
                            }
                        } label: {
                            Label("Send Report", systemImage: "paperplane.fill")
                        }
                        .buttonStyle(TTPrimaryButtonStyle())
                    }
                    .padding(18)
                }
            }
            .navigationTitle("Report Data")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .alert(Text(reportSucceeded ? "Thanks" : "Couldn't Send"),
                   isPresented: $showingResult) {
                if reportSucceeded {
                    Button("Done") { dismiss() }
                } else {
                    Button("OK", role: .cancel) { }
                }
            } message: {
                Text(reportSucceeded
                     ? "Your report helps keep Thrift accurate."
                     : (store.issueReportError ?? "Please check your connection and try again."))
            }
        }
    }
}
