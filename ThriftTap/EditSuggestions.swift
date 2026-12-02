import SwiftUI
import UIKit

struct SuggestEditView: View {
    @EnvironmentObject private var store: ShopStore
    @EnvironmentObject private var session: UserSession
    @Environment(\.dismiss) private var dismiss

    let shop: Shop

    @State private var name: String
    @State private var address: String
    @State private var phoneNumber: String
    @State private var website: String
    @State private var publicNotes: String
    @State private var schedule: ShopSchedule?
    @State private var note = ""
    @State private var showingScheduleEditor = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(shop: Shop) {
        self.shop = shop
        _name = State(initialValue: shop.name)
        _address = State(initialValue: shop.address)
        _phoneNumber = State(initialValue: shop.phoneNumber ?? "")
        _website = State(initialValue: shop.websiteURLString ?? "")
        _publicNotes = State(initialValue: shop.publicNotes ?? "")
        _schedule = State(initialValue: shop.schedule)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    TTCard {
                        VStack(alignment: .leading, spacing: 8) {
                            TTSectionHeader(title: "Suggest an edit",
                                            subtitle: shop.name)
                            Text("Changes are reviewed by a moderator. Nothing is changed immediately.")
                                .font(.caption)
                                .foregroundStyle(TTTheme.subtleInk)
                        }
                    }

                    TTCard {
                        VStack(alignment: .leading, spacing: 12) {
                            TTSectionHeader(title: "Shop details")
                            field("Name", text: $name)
                            field("Address", text: $address)
                            field("Phone", text: $phoneNumber, keyboard: .phonePad)
                            field("Website", text: $website, keyboard: .URL)
                            field("Public note", text: $publicNotes, axis: .vertical)
                        }
                    }

                    TTCard {
                        VStack(alignment: .leading, spacing: 10) {
                            TTSectionHeader(title: "Hours & schedule",
                                            subtitle: "Regular, seasonal, and special dates")

                            if let schedule, schedule.hasContent {
                                ForEach(schedule.summaryLines, id: \.self) { line in
                                    Text(line)
                                        .font(.caption)
                                        .foregroundStyle(TTTheme.subtleInk)
                                }
                            } else {
                                Text("No hours suggested.")
                                    .font(.caption)
                                    .foregroundStyle(TTTheme.subtleInk)
                            }

                            Button {
                                showingScheduleEditor = true
                            } label: {
                                Label(schedule == nil ? "Suggest Hours" : "Edit Hours",
                                      systemImage: "clock")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(TTSecondaryButtonStyle())
                        }
                    }

                    TTCard {
                        VStack(alignment: .leading, spacing: 10) {
                            TTSectionHeader(title: "Note for the moderator",
                                            subtitle: "Optional")
                            TextField("What changed and why?",
                                      text: $note,
                                      axis: .vertical)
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

                    Button {
                        Task { await submit() }
                    } label: {
                        HStack(spacing: 8) {
                            if isSaving {
                                ProgressView().tint(.white)
                            }
                            Text("Submit Suggestion")
                        }
                    }
                    .buttonStyle(TTPrimaryButtonStyle())
                    .disabled(isSaving || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(18)
            }
            .background(TTBackground())
            .navigationTitle("Suggest Edit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .sheet(isPresented: $showingScheduleEditor) {
                ScheduleEditorView(schedule: Binding(
                    get: { schedule ?? ShopSchedule.makeDefault() },
                    set: { schedule = $0 }
                ))
            }
        }
    }

    private func field(_ title: String,
                       text: Binding<String>,
                       axis: Axis = .horizontal,
                       keyboard: UIKeyboardType = .default) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(TTTheme.subtleInk)
            TextField(title, text: text, axis: axis)
                .keyboardType(keyboard)
                .textInputAutocapitalization(axis == .vertical ? .sentences : .words)
                .autocorrectionDisabled(axis == .horizontal)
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

    private func submit() async {
        guard session.isLoggedIn else { return }

        isSaving = true

        var payload = SuggestedShopPayload(shop: shop)
        payload.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        payload.address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPhone = phoneNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedWebsite = website.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNotes = publicNotes.trimmingCharacters(in: .whitespacesAndNewlines)
        payload.phoneNumber = trimmedPhone.isEmpty ? nil : trimmedPhone
        payload.websiteURLString = trimmedWebsite.isEmpty ? nil : trimmedWebsite
        payload.publicNotes = trimmedNotes.isEmpty ? nil : trimmedNotes
        if let schedule {
            payload.openingHours = schedule.summaryText
            payload.scheduleNotes = schedule.notes
        }
        payload.schedule = schedule ?? shop.schedule

        let success = await store.submitEditSuggestion(
            shop: shop,
            payload: payload,
            note: note
        )

        isSaving = false

        if success {
            dismiss()
        } else {
            errorMessage = store.editSuggestionError ?? "Couldn't submit that suggestion."
        }
    }
}

struct EditSuggestionsView: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if store.isLoadingEditSuggestions && store.editSuggestions.isEmpty {
                        TTLoadingView(message: "Loading suggestions…")
                            .frame(height: 300)
                    } else if store.editSuggestions.isEmpty {
                        TTEmptyState(icon: "checkmark.shield",
                                     title: "No pending suggestions",
                                     message: "Suggested shop edits will appear here for review.")
                            .padding(.top, 24)
                    } else {
                        ForEach(store.editSuggestions) { suggestion in
                            suggestionCard(suggestion)
                        }
                    }

                    if let error = store.editSuggestionError {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                .padding(18)
            }
            .background(TTBackground())
            .navigationTitle("Edit Suggestions")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                await store.loadEditSuggestions()
            }
        }
    }

    private func suggestionCard(_ suggestion: ShopEditSuggestion) -> some View {
        TTCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(suggestion.shopName ?? suggestion.payload.name)
                            .font(.headline)
                            .foregroundStyle(TTTheme.ink)
                        Text(suggestion.createdAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption2)
                            .foregroundStyle(TTTheme.subtleInk)
                    }
                    Spacer()
                    Text("Pending")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(TTTheme.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(TTTheme.accentSoft, in: Capsule())
                }

                suggestionLine("Name", suggestion.payload.name)
                suggestionLine("Address", suggestion.payload.address)
                if let phone = suggestion.payload.phoneNumber, !phone.isEmpty {
                    suggestionLine("Phone", phone)
                }
                if let website = suggestion.payload.websiteURLString, !website.isEmpty {
                    suggestionLine("Website", website)
                }
                if let schedule = suggestion.payload.schedule, schedule.hasContent {
                    Text(schedule.summaryLines.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(TTTheme.subtleInk)
                }
                if let note = suggestion.note, !note.isEmpty {
                    Text("“\(note)”")
                        .font(.caption)
                        .foregroundStyle(TTTheme.subtleInk)
                }

                HStack(spacing: 10) {
                    Button(role: .destructive) {
                        Task { _ = await store.rejectEditSuggestion(suggestion) }
                    } label: {
                        Label("Reject", systemImage: "xmark")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(TTSecondaryButtonStyle())

                    Button {
                        Task { _ = await store.approveEditSuggestion(suggestion) }
                    } label: {
                        Label("Approve", systemImage: "checkmark")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(TTPrimaryButtonStyle())
                }
            }
        }
    }

    private func suggestionLine(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(TTTheme.subtleInk)
                .frame(width: 58, alignment: .leading)
            Text(value.isEmpty ? "—" : value)
                .font(.caption)
                .foregroundStyle(TTTheme.ink)
        }
    }
}

struct IssueReportsView: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss

    @State private var selectedShop: Shop?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if store.isLoadingIssueReports && store.issueReports.isEmpty {
                        TTLoadingView(message: "Loading shop reports…")
                            .frame(height: 300)
                    } else if store.issueReports.isEmpty {
                        TTEmptyState(icon: "checkmark.bubble",
                                     title: "No pending shop reports",
                                     message: "Reports about closed shops, wrong addresses, or bad hours will appear here.")
                            .padding(.top, 24)
                    } else {
                        ForEach(store.issueReports) { report in
                            reportCard(report)
                        }
                    }

                    if let error = store.issueReportsError {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                .padding(18)
            }
            .background(TTBackground())
            .navigationTitle("Shop Reports")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                await store.loadIssueReports()
            }
            .sheet(item: $selectedShop) { shop in
                ShopDetailView(shop: shop)
            }
        }
    }

    private func reportCard(_ report: ShopIssueReport) -> some View {
        TTCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(report.shopName ?? "Shop report")
                            .font(.headline)
                            .foregroundStyle(TTTheme.ink)
                        Text(report.createdAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption2)
                            .foregroundStyle(TTTheme.subtleInk)
                    }
                    Spacer()
                    Text(report.reason)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(TTTheme.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(TTTheme.accentSoft, in: Capsule())
                }

                if let note = report.note, !note.isEmpty {
                    Text(note)
                        .font(.subheadline)
                        .foregroundStyle(TTTheme.ink)
                }

                HStack(spacing: 8) {
                    if let shop = store.shop(withID: report.shopID) {
                        Button {
                            selectedShop = shop
                        } label: {
                            Label("View Shop", systemImage: "mappin.circle")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(TTSecondaryButtonStyle())
                    }

                    Button(role: .destructive) {
                        Task { _ = await store.dismissIssueReport(report) }
                    } label: {
                        Label("Dismiss", systemImage: "xmark")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(TTSecondaryButtonStyle())

                    Button {
                        Task { _ = await store.resolveIssueReport(report) }
                    } label: {
                        Label("Resolve", systemImage: "checkmark")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(TTPrimaryButtonStyle())
                }
            }
        }
    }
}
