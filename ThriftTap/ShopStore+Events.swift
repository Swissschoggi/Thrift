import Foundation
import CoreLocation

extension ShopStore {
    // MARK: - Reading events

    /// Events that have not ended, soonest first. Ended events disappear here
    /// even before the next network refresh.
    var activeEvents: [ShopEvent] {
        events
            .filter { !$0.hasEnded }
            .sorted { $0.startDate < $1.startDate }
    }

    var liveEvents: [ShopEvent] {
        activeEvents.filter(\.isLive)
    }

    var upcomingEvents: [ShopEvent] {
        activeEvents.filter(\.isUpcoming)
    }

    var featuredEvent: ShopEvent? {
        let candidates = liveEvents.isEmpty ? upcomingEvents : liveEvents
        guard let origin = searchOrigin else { return candidates.first }
        return candidates.min {
            $0.distance(from: origin) < $1.distance(from: origin)
        }
    }

    var myActiveEvents: [ShopEvent] {
        activeEvents.filter(\.isOwnedByCurrentUser)
    }

    func events(for shop: Shop) -> [ShopEvent] {
        activeEvents.filter { $0.shopID == shop.id }
    }

    func distanceText(for event: ShopEvent) -> String? {
        guard let origin = searchOrigin else { return nil }
        return distanceFormatter.string(fromDistance: event.distance(from: origin))
    }

    // MARK: - Sync

    func syncEvents(force: Bool = false) {
        guard SupabaseService.shared.isConfigured else { return }
        guard !isLoadingEvents else { return }
        if !force, let lastEventsSyncedAt,
           Date().timeIntervalSince(lastEventsSyncedAt) < 60 {
            return
        }

        isLoadingEvents = true
        eventsError = nil

        Task { @MainActor [weak self] in
            do {
                let remote = try await SupabaseService.shared.fetchEvents()
                guard let self else { return }
                self.events = remote
                    .map { ShopEvent(remote: $0) }
                    .filter { !$0.hasEnded }
                    .sorted { $0.startDate < $1.startDate }
                self.lastEventsSyncedAt = Date()
                self.eventsError = nil
                self.isLoadingEvents = false
                self.persistEvents()
            } catch {
                guard let self else { return }
                self.isLoadingEvents = false
                self.eventsError = error.localizedDescription
            }
        }
    }

    func pruneExpiredEvents() {
        let active = events.filter { !$0.hasEnded }
        guard active.count != events.count else { return }
        events = active
        persistEvents()
    }

    // MARK: - Writing events

    @MainActor
    func addEvent(title: String,
                  details: String?,
                  kind: ShopEventKind,
                  coordinate: CLLocationCoordinate2D,
                  locationName: String,
                  address: String?,
                  startDate: Date,
                  endDate: Date,
                  shop: Shop?) async -> Bool {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else {
            eventsError = "Give the event a title."
            return false
        }
        guard endDate > startDate else {
            eventsError = "The end time must be after the start time."
            return false
        }
        guard endDate > Date() else {
            eventsError = "This event has already ended."
            return false
        }

        let trimmedDetails = details?.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedLocation = locationName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedAddress = address?.trimmingCharacters(in: .whitespacesAndNewlines)

        let event = ShopEvent(
            id: UUID().uuidString.lowercased(),
            userID: AuthTokenStore.shared.userID?.uuidString.lowercased(),
            title: trimmedTitle,
            details: (trimmedDetails?.isEmpty ?? true) ? nil : trimmedDetails,
            kind: kind,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            locationName: trimmedLocation.isEmpty ? "Pinned location" : trimmedLocation,
            address: (trimmedAddress?.isEmpty ?? true) ? nil : trimmedAddress,
            startDate: startDate,
            endDate: endDate,
            shopID: shop?.id,
            shopName: shop?.name,
            createdAt: Date()
        )

        do {
            _ = try await SupabaseService.shared.createEvent(event)
            events.removeAll { $0.id == event.id }
            events.insert(event, at: 0)
            eventsError = nil
            persistEvents()
            Haptics.success()
            return true
        } catch {
            eventsError = error.localizedDescription
            return false
        }
    }

    @MainActor
    func deleteEvent(_ event: ShopEvent) async -> Bool {
        do {
            try await SupabaseService.shared.deleteEvent(id: event.id)
            events.removeAll { $0.id == event.id }
            persistEvents()
            Haptics.success()
            return true
        } catch {
            eventsError = error.localizedDescription
            return false
        }
    }
}
