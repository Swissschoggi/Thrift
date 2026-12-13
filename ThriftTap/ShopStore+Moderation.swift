import Foundation

extension ShopStore {
    // MARK: - Edit suggestions

    @MainActor
    func submitEditSuggestion(shop: Shop,
                              payload: SuggestedShopPayload,
                              note: String?) async -> Bool {
        var filterTexts: [String?] = [
            payload.name, payload.address, payload.publicNotes,
            payload.scheduleNotes, payload.openingHours, note
        ]
        if let schedule = payload.schedule {
            filterTexts.append(schedule.notes)
            filterTexts.append(contentsOf: schedule.seasons.flatMap { [$0.name, $0.note] })
            filterTexts.append(contentsOf: schedule.specials.map(\.note))
        }
        if let message = ContentFilter.message(for: filterTexts) {
            editSuggestionError = message
            return false
        }

        do {
            try await SupabaseService.shared.submitEditSuggestion(
                shop: shop,
                payload: payload,
                note: note?.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            editSuggestionError = nil
            return true
        } catch {
            editSuggestionError = error.localizedDescription
            return false
        }
    }

    @MainActor
    func loadEditSuggestions() async {
        guard AuthTokenStore.shared.accessToken != nil else { return }
        isLoadingEditSuggestions = true

        do {
            let remote = try await SupabaseService.shared.fetchEditSuggestions()
            editSuggestions = remote.map { ShopEditSuggestion(remote: $0) }
            editSuggestionError = nil
        } catch {
            editSuggestionError = error.localizedDescription
        }

        isLoadingEditSuggestions = false
    }

    @MainActor
    func approveEditSuggestion(_ suggestion: ShopEditSuggestion) async -> Bool {
        do {
            try await SupabaseService.shared.approveEditSuggestion(suggestion)
            let updated = suggestion.payload.shop
            if let index = communityShops.firstIndex(where: { $0.id == updated.id }) {
                communityShops[index] = updated
            } else {
                communityShops.insert(updated, at: 0)
            }
            replaceShopReferences(id: updated.id, with: updated)
            editSuggestions.removeAll { $0.id == suggestion.id }
            editSuggestionError = nil
            syncCommunity()
            return true
        } catch {
            editSuggestionError = error.localizedDescription
            return false
        }
    }

    @MainActor
    func rejectEditSuggestion(_ suggestion: ShopEditSuggestion) async -> Bool {
        do {
            try await SupabaseService.shared.rejectEditSuggestion(suggestion)
            editSuggestions.removeAll { $0.id == suggestion.id }
            editSuggestionError = nil
            return true
        } catch {
            editSuggestionError = error.localizedDescription
            return false
        }
    }

    // MARK: - Issue reports

    @MainActor
    func loadIssueReports() async {
        guard AuthTokenStore.shared.accessToken != nil else { return }
        isLoadingIssueReports = true

        do {
            let remote = try await SupabaseService.shared.fetchIssueReports()
            issueReports = remote.map { ShopIssueReport(remote: $0) }
            issueReportsError = nil
        } catch {
            issueReportsError = error.localizedDescription
        }

        isLoadingIssueReports = false
    }

    @MainActor
    func resolveIssueReport(_ report: ShopIssueReport) async -> Bool {
        do {
            try await SupabaseService.shared.reviewIssueReport(id: report.id, status: "resolved")
            issueReports.removeAll { $0.id == report.id }
            issueReportsError = nil
            return true
        } catch {
            issueReportsError = error.localizedDescription
            return false
        }
    }

    @MainActor
    func dismissIssueReport(_ report: ShopIssueReport) async -> Bool {
        do {
            try await SupabaseService.shared.reviewIssueReport(id: report.id, status: "dismissed")
            issueReports.removeAll { $0.id == report.id }
            issueReportsError = nil
            return true
        } catch {
            issueReportsError = error.localizedDescription
            return false
        }
    }
}
