import SwiftUI

struct FriendsLeaderboardView: View {
    private enum LeaderboardWindow: String, CaseIterable, Identifiable {
        case allTime = "All time"
        case last30 = "30 days"

        var id: String { rawValue }

        var days: Int? {
            switch self {
            case .allTime: return nil
            case .last30: return 30
            }
        }
    }

    private enum LeaderboardSort: String, CaseIterable, Identifiable {
        case points = "Points"
        case shops = "Shops"
        case photos = "Photos"

        var id: String { rawValue }
    }

    @State private var entries: [FriendLeaderboardEntry] = []
    @State private var timeWindow: LeaderboardWindow = .allTime
    @State private var sort: LeaderboardSort = .points
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            TTSegmentedControl(items: LeaderboardWindow.allCases,
                               selection: $timeWindow,
                               title: { $0.rawValue })

            HStack {
                TTSectionHeader(title: "Leaderboard",
                                subtitle: "\(sortedEntries.count) thrifters")
                Spacer()
                Button {
                    Task { await load() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(TTTheme.accent)
                }
                .buttonStyle(.plain)
                .disabled(isLoading)
                .accessibilityLabel("Refresh leaderboard")
            }

            TTSegmentedControl(items: LeaderboardSort.allCases,
                               selection: $sort,
                               title: { $0.rawValue })

            if isLoading {
                TTLoadingView(message: "Loading leaderboard…")
            } else if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
            } else if entries.isEmpty {
                TTEmptyState(icon: "trophy",
                             title: "No one on the board yet",
                             message: "Add shops or photos, and mutual friends will show up here.")
                    .padding(.top, 8)
            } else {
                if entries.count == 1 {
                    Text("Only you so far. Mutual follows appear here once both sides accept.")
                        .font(.caption)
                        .foregroundStyle(TTTheme.subtleInk)
                }

                VStack(spacing: 10) {
                    ForEach(Array(sortedEntries.enumerated()), id: \.element.id) { index, entry in
                        leaderboardRow(entry, rank: index + 1)
                    }
                }
            }
        }
        .task(id: timeWindow) {
            await load()
        }
    }

    private var sortedEntries: [FriendLeaderboardEntry] {
        entries.sorted { lhs, rhs in
            switch sort {
            case .points:
                if lhs.points != rhs.points { return lhs.points > rhs.points }
                if lhs.shopsAdded != rhs.shopsAdded { return lhs.shopsAdded > rhs.shopsAdded }
                if lhs.photosUploaded != rhs.photosUploaded { return lhs.photosUploaded > rhs.photosUploaded }
            case .shops:
                if lhs.shopsAdded != rhs.shopsAdded { return lhs.shopsAdded > rhs.shopsAdded }
                if lhs.points != rhs.points { return lhs.points > rhs.points }
                if lhs.photosUploaded != rhs.photosUploaded { return lhs.photosUploaded > rhs.photosUploaded }
            case .photos:
                if lhs.photosUploaded != rhs.photosUploaded { return lhs.photosUploaded > rhs.photosUploaded }
                if lhs.points != rhs.points { return lhs.points > rhs.points }
                if lhs.shopsAdded != rhs.shopsAdded { return lhs.shopsAdded > rhs.shopsAdded }
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    private func leaderboardRow(_ entry: FriendLeaderboardEntry, rank: Int) -> some View {
        TTCard(padding: 14) {
            HStack(alignment: .top, spacing: 12) {
                Text("\(rank)")
                    .font(.headline)
                    .foregroundStyle(rank <= 3 ? TTTheme.accent : TTTheme.subtleInk)
                    .frame(width: 24, alignment: .center)

                ZStack {
                    Circle()
                        .fill(TTTheme.accentSoft)
                        .frame(width: 42, height: 42)
                    Text(initials(for: entry.name))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(TTTheme.accent)
                }

                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 6) {
                        Text(entry.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(TTTheme.ink)
                            .lineLimit(1)

                        if entry.isMe {
                            Text("You")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(TTTheme.accent)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(TTTheme.accentSoft, in: Capsule(style: .continuous))
                        }
                    }

                    HStack(spacing: 12) {
                        stat(icon: "storefront.fill",
                             value: entry.shopsAdded,
                             label: "shops")
                        stat(icon: "photo.fill",
                             value: entry.photosUploaded,
                             label: "photos")
                    }
                }

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(entry.points)")
                        .font(.headline)
                        .foregroundStyle(TTTheme.ink)
                    Text("points")
                        .font(.caption2)
                        .foregroundStyle(TTTheme.subtleInk)
                }
            }
        }
    }

    private func stat(icon: String, value: Int, label: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.caption2)
                .foregroundStyle(TTTheme.accent)
            Text("\(value)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(TTTheme.ink)
            Text(label)
                .font(.caption2)
                .foregroundStyle(TTTheme.subtleInk)
        }
    }

    private func initials(for name: String) -> String {
        let letters = name.split(separator: " ").prefix(2).compactMap { $0.first }
        return letters.isEmpty ? "T" : String(letters).uppercased()
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }

        do {
            entries = try await SupabaseService.shared.fetchFriendLeaderboard(
                windowDays: timeWindow.days
            )
            errorMessage = nil
        } catch {
            entries = []
            errorMessage = error.localizedDescription
        }
    }
}
