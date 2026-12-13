import Foundation

extension ShopStore {
    /// Groups remote reports by shop and converts them into local models.
    /// Kept pure so merge behavior can be tested without a network round trip.
    static func groupedReports(from reports: [RemoteShopReport]) -> [String: [ShopReport]] {
        var grouped: [String: [ShopReport]] = [:]
        for report in reports {
            grouped[report.shopID, default: []].append(ShopReport(remote: report))
        }
        return grouped
    }

    func syncCommunity() {
        guard SupabaseService.shared.isConfigured else { return }
        guard !isSyncing else { return }

        isSyncing = true
        syncError = nil

        Task { @MainActor [weak self] in
            do {
                let shops = try await SupabaseService.shared.fetchShops()
                guard let self else { return }
                self.communityShops = shops.map { Shop(remote: $0) }
                self.isSyncing = false
                self.lastSyncedAt = Date()
                self.syncReports(for: self.communityShops)
                self.syncEvents()
                self.refreshWishlistMatches()
            } catch {
                guard let self else { return }
                self.isSyncing = false
                self.syncError = error.localizedDescription
            }
        }
    }

    // MARK: - Community reports
    func syncReports(for shops: [Shop], force: Bool = false) {
        guard SupabaseService.shared.isConfigured else { return }

        var ids = Array(Set(shops.map(\.id))).filter { !$0.isEmpty }
        if !force {
            ids = ids.filter { !reportsLoadedIDs.contains($0) }
        }
        guard !ids.isEmpty else { return }
        let shopIDs = ids

        let token = UUID()
        reportsFetchToken = token
        isLoadingReports = true

        Task { @MainActor [weak self] in
            do {
                let reports = try await SupabaseService.shared.fetchReports(shopIDs: shopIDs)
                guard let self, self.reportsFetchToken == token else { return }
                let grouped = Self.groupedReports(from: reports)
                for (shopID, items) in grouped {
                    self.communityReportsByShop[shopID] = items
                }
                self.reportsLoadedIDs.formUnion(shopIDs)
                self.isLoadingReports = false
            } catch {
                guard let self, self.reportsFetchToken == token else { return }
                self.isLoadingReports = false
            }
        }
    }

    @MainActor
    func reportIssue(for shop: Shop,
                     reason: ShopIssueReason,
                     note: String?) async -> Bool {
        guard SupabaseService.shared.isConfigured else {
            issueReportError = "Data reports are unavailable right now."
            return false
        }
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let reportNote = (trimmed?.isEmpty ?? true) ? nil : trimmed

        if let message = ContentFilter.message(for: [reportNote]) {
            issueReportError = message
            return false
        }

        do {
            try await SupabaseService.shared.submitIssueReport(shopID: shop.id,
                                                               shopName: shop.name,
                                                               deviceID: deviceID,
                                                               reason: reason.rawValue,
                                                               note: reportNote)
            issueReportError = nil
            return true
        } catch {
            issueReportError = error.localizedDescription
            return false
        }
    }

    func scheduleReportSubmit(for shop: Shop) {
        guard SupabaseService.shared.isConfigured else { return }

        pendingReportWorkItems[shop.id]?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let report = NewShopReport(
                shopID: shop.id,
                shopName: shop.name,
                deviceID: self.deviceID,
                rating: self.shopRatings[shop.id],
                priceTier: self.shopPriceTiers[shop.id]?.rawValue,
                categories: Array(self.shopTags[shop.id] ?? []),
                amenities: Array(self.shopAmenities[shop.id] ?? [])
            )
            Task { @MainActor [weak self] in
                do {
                    try await SupabaseService.shared.submitReport(report)
                    guard let self else { return }
                    self.reportSyncError = nil
                    self.syncReports(for: [shop], force: true)
                } catch {
                    self?.reportSyncError = error.localizedDescription
                }
            }
        }
        pendingReportWorkItems[shop.id] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

}
