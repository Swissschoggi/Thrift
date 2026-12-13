import SwiftUI
import UIKit

struct PassportView: View {
    @EnvironmentObject var store: ShopStore
    @EnvironmentObject var session: UserSession

    @State private var showingNameEditor = false
    @State private var showingLogin = false
    @State private var showingAccount = false
    @State private var showingSaved = false
    @State private var showingCheckIns = false
    @State private var showingBoards = false
    @State private var showingPhotoFeed = false
    @State private var showingFriends = false
    @State private var showingSpendSummary = false
    @State private var showingSettings = false
    @State private var nameDraft = ""
    @State private var nameError: String?

    private let milestones = [5, 10, 25, 50, 100, 250]

    private var displayName: String {
        if let user = session.currentUser, !user.username.isEmpty {
            return user.username
        }
        return "Thrift Explorer"
    }

    private var stats: ShopStats {
        store.stats
    }

    private var nextMilestone: Int? {
        milestones.first { $0 > stats.distinctVisited }
    }

    private var milestoneProgress: Double {
        guard let next = nextMilestone else { return 1 }
        let previous = milestones.filter { $0 <= stats.distinctVisited }.max() ?? 0
        let span = Double(next - previous)
        guard span > 0 else { return 1 }
        return Double(stats.distinctVisited - previous) / span
    }

    private var shareSummary: String {
        let name = displayName
        return """
        \(name)'s Thrift passport
        Level \(stats.levelIndex + 1) · \(stats.levelName) (\(stats.points) XP)
        \(stats.distinctVisited) shops visited · \(stats.saved) saved · \(stats.added) added
        """
    }

    private var initials: String {
        let name = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return "TE" }
        let letters = name.split(separator: " ").prefix(2).compactMap { $0.first }
        return String(letters).uppercased()
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    profileCard
                    librarySection
                    heroCard
                    statsGrid
                    levelCard
                    achievementsSection
                    activitySection
                    contributionsSection
                }
                .padding()
            }
            .background(TTBackground())
            .toolbarBackground(.hidden, for: .navigationBar)
            .navigationTitle("You")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: shareSummary) {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Settings")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        if session.isLoggedIn {
                            showingAccount = true
                        } else {
                            showingLogin = true
                        }
                    } label: {
                        Image(systemName: "person.crop.circle")
                    }
                    .accessibilityLabel("Account")
                }
            }
            .sheet(isPresented: $showingLogin) {
                LoginView()
            }
            .sheet(isPresented: $showingAccount) {
                AccountView()
            }
            .sheet(isPresented: $showingSaved) {
                SavedView()
            }
            .sheet(isPresented: $showingCheckIns) {
                CheckInsView()
            }
            .sheet(isPresented: $showingBoards) {
                BoardsView()
            }
            .sheet(isPresented: $showingPhotoFeed) {
                PhotoFeedView()
            }
            .sheet(isPresented: $showingFriends) {
                FriendsView()
            }
            .sheet(isPresented: $showingSpendSummary) {
                SpendSummaryView()
            }
            .sheet(isPresented: $showingSettings) {
                SettingsView()
            }
            .alert("Your Name", isPresented: $showingNameEditor) {
                TextField("Name", text: $nameDraft)
                Button("Save") { saveName() }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text(session.isLoggedIn
                     ? "This name is saved to your account and shown on your passport."
                     : "This name shows on your passport.")
            }
            .alert("Name not allowed",
                   isPresented: Binding(
                    get: { nameError != nil },
                    set: { if !$0 { nameError = nil } }
                   )) {
                Button("OK", role: .cancel) { nameError = nil }
            } message: {
                Text(nameError ?? "")
            }
        }
    }

    private func saveName() {
        let trimmed = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let message = ContentFilter.message(for: [trimmed]) {
            nameError = message
            return
        }

        if session.isLoggedIn {
            Task {
                try? await session.updateUsername(trimmed)
                store.setDisplayName(trimmed)
            }
        } else {
            store.setDisplayName(trimmed)
        }
    }

    private var librarySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Your library")
                    .font(.title3.bold())
                Spacer()
                Text("\(store.savedShops.count) saved · \(store.visits.count) check-ins")
                    .font(.caption)
                    .foregroundStyle(TTTheme.subtleInk)
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                libraryTile("Saved", icon: "heart.fill") { showingSaved = true }
                libraryTile("Check-ins", icon: "mappin.circle.fill") { showingCheckIns = true }
                libraryTile("Boards", icon: "rectangle.stack.fill") { showingBoards = true }
                libraryTile("Photo Feed", icon: "photo.on.rectangle.angled") { showingPhotoFeed = true }
                libraryTile("Friends", icon: "person.2.fill") { showingFriends = true }
                libraryTile("Spending", icon: "dollarsign.circle.fill") { showingSpendSummary = true }
            }
        }
    }

    private func libraryTile(_ title: String,
                             icon: String,
                             action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .foregroundStyle(TTTheme.accent)
                    .frame(width: 24)

                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(TTTheme.ink)
                    .lineLimit(1)

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(TTTheme.subtleInk)
            }
            .padding(12)
            .background(TTTheme.paper,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(TTTheme.stroke, lineWidth: 1)
            )
        }
        .buttonStyle(TTPressableStyle(scale: 0.97))
    }

    private var profileCard: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(TTTheme.accentSoft)
                    .frame(width: 54, height: 54)
                Text(initials)
                    .font(.headline)
                    .foregroundStyle(.brown)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(displayName)
                    .font(.headline)
                Text(session.currentUser?.email ?? "Level \(stats.levelIndex + 1) · \(stats.levelName)")
                    .font(.caption)
                    .foregroundStyle(TTTheme.subtleInk)
                    .lineLimit(1)
            }

            Spacer()

            if session.isLoggedIn {
                Button {
                    nameDraft = displayName
                    showingNameEditor = true
                } label: {
                    Image(systemName: "pencil.circle")
                        .font(.title3)
                        .foregroundStyle(.brown)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Edit name")
            } else {
                Button("Sign In") {
                    showingLogin = true
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(TTTheme.accent)
            }
        }
        .padding()
        .background(TTTheme.paper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(TTTheme.stroke, lineWidth: 1)
        )
    }

    private var heroCard: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("PASSPORT")
                    .font(.caption.weight(.bold))
                    .tracking(2)
                    .foregroundStyle(TTTheme.subtleInk)

                Text("\(stats.distinctVisited)")
                    .font(.system(size: 52, weight: .bold, design: .rounded))

                Text(stats.distinctVisited == 1 ? "shop visited" : "shops visited")
                    .font(.subheadline)
                    .foregroundStyle(TTTheme.subtleInk)

                if let next = nextMilestone {
                    Text("\(next - stats.distinctVisited) to go for \(next)")
                        .font(.caption)
                        .foregroundStyle(TTTheme.subtleInk)
                }
            }

            Spacer()

            ZStack {
                Circle()
                    .stroke(TTTheme.accentSoft, lineWidth: 8)
                Circle()
                    .trim(from: 0, to: CGFloat(milestoneProgress))
                    .stroke(TTTheme.accent, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(Int(milestoneProgress * 100))%")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.brown)
            }
            .frame(width: 84, height: 84)
        }
        .padding()
        .background(TTTheme.accentSoft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var statsGrid: some View {
        LazyVGrid(columns: [
            GridItem(.flexible()),
            GridItem(.flexible()),
            GridItem(.flexible())
        ], spacing: 10) {
            statCell(value: stats.totalVisits, label: "Visits", icon: "mappin.circle.fill")
            statCell(value: stats.saved, label: "Saved", icon: "heart.fill")
            statCell(value: stats.added, label: "Added", icon: "plus.circle.fill")
            statCell(value: stats.rated, label: "Rated", icon: "star.fill")
            statCell(value: stats.tagged, label: "Tags", icon: "tag.fill")
            statCell(value: stats.tripStops, label: "Trip", icon: "map.fill")
        }
    }

    private func statCell(value: Int, label: String, icon: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .foregroundStyle(.brown)
            Text("\(value)")
                .font(.headline)
            Text(label)
                .font(.caption2)
                .foregroundStyle(TTTheme.subtleInk)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(TTTheme.paper, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(TTTheme.stroke, lineWidth: 1)
        )
    }

    private var levelCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(stats.levelName)
                    .font(.headline)
                Spacer()
                Text("\(stats.points) XP")
                    .font(.caption)
                    .foregroundStyle(TTTheme.subtleInk)
            }

            ProgressView(value: stats.progressToNextLevel)
                .tint(.brown)

            if let next = stats.nextLevelThreshold {
                Text("\(next - stats.points) XP to next level")
                    .font(.caption)
                    .foregroundStyle(TTTheme.subtleInk)
            } else {
                Text("Max level reached")
                    .font(.caption)
                    .foregroundStyle(TTTheme.subtleInk)
            }
        }
        .padding()
        .background(TTTheme.paper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(TTTheme.stroke, lineWidth: 1)
        )
    }

    private var achievementsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Achievements")
                    .font(.title3.bold())
                Spacer()
                Text("\(store.achievements.filter { $0.isEarned }.count)/\(store.achievements.count)")
                    .font(.caption)
                    .foregroundStyle(TTTheme.subtleInk)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
                ForEach(store.achievements) { achievement in
                    VStack(spacing: 6) {
                        Image(systemName: achievement.icon)
                            .font(.title3)
                            .foregroundStyle(achievement.isEarned ? TTTheme.accent : Color.secondary)

                        Text(achievement.name)
                            .font(.caption.weight(.semibold))
                            .multilineTextAlignment(.center)

                        Text(achievement.detail)
                            .font(.caption2)
                            .foregroundStyle(TTTheme.subtleInk)
                            .multilineTextAlignment(.center)

                        ProgressView(value: achievement.progress)
                            .tint(achievement.isEarned ? TTTheme.accent : Color.secondary)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, minHeight: 118)
                    .background(achievement.isEarned ? TTTheme.accentSoft : Color.secondary.opacity(0.06),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .opacity(achievement.isEarned ? 1 : 0.7)
                }
            }
        }
    }

    private var activitySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Activity")
                .font(.title3.bold())

            if store.activity.isEmpty {
                Text("No activity yet. Save a shop or check in to get started.")
                    .font(.subheadline)
                    .foregroundStyle(TTTheme.subtleInk)
            } else {
                ForEach(store.activity.prefix(15)) { item in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: item.kind.icon)
                            .foregroundStyle(.brown)
                            .frame(width: 22)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.shopName)
                                .font(.subheadline.weight(.medium))
                            Text(item.detail.map { "\(item.kind.title) · \($0)" } ?? item.kind.title)
                                .font(.caption)
                                .foregroundStyle(TTTheme.subtleInk)
                        }

                        Spacer()

                        Text(item.date.formatted(.relative(presentation: .named)))
                            .font(.caption2)
                            .foregroundStyle(TTTheme.subtleInk)
                    }
                }
            }
        }
    }

    private var contributionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("My Contributions")
                    .font(.title3.bold())
                Spacer()
                Text("\(store.customShops.count)")
                    .font(.caption)
                    .foregroundStyle(TTTheme.subtleInk)
            }

            if store.customShops.isEmpty {
                Text("Shops you add will appear here.")
                    .font(.subheadline)
                    .foregroundStyle(TTTheme.subtleInk)
            } else {
                ForEach(store.customShops.prefix(5)) { shop in
                    HStack(spacing: 10) {
                        Image(systemName: "mappin.circle.fill")
                            .foregroundStyle(.brown)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(shop.name)
                                .font(.subheadline.weight(.medium))
                            if !shop.address.isEmpty {
                                Text(shop.address)
                                    .font(.caption)
                                    .foregroundStyle(TTTheme.subtleInk)
                                    .lineLimit(1)
                            }
                        }
                        Spacer()
                    }
                }
            }
        }
    }
}
