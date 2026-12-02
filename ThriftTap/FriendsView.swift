import SwiftUI

struct FriendsView: View {
    @EnvironmentObject private var session: UserSession
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var results: [ProfileSummary] = []
    @State private var following: [ProfileSummary] = []
    @State private var followingIDs: Set<String> = []
    @State private var isLoading = false
    @State private var isSearching = false
    @State private var errorMessage: String?
    @State private var showingLogin = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if session.isLoggedIn {
                        searchField

                        if !following.isEmpty && query.trimmed.isEmpty {
                            followingSection
                        }

                        if !query.trimmed.isEmpty {
                            resultsSection
                        }

                        if following.isEmpty && query.trimmed.isEmpty {
                            TTEmptyState(icon: "person.2",
                                         title: "Find your people",
                                         message: "Search by display name and follow friends to see their thrift activity.")
                                .padding(.top, 20)
                        }

                        if let errorMessage {
                            Text(errorMessage)
                                .font(.footnote)
                                .foregroundStyle(.red)
                        }
                    } else {
                        TTEmptyState(icon: "person.crop.circle.badge.exclamationmark",
                                     title: "Sign in to follow friends",
                                     message: "Friends are linked to your Thrift account.") {
                            Button("Sign In") { showingLogin = true }
                                .buttonStyle(TTPrimaryButtonStyle())
                                .padding(.top, 4)
                        }
                        .padding(.top, 24)
                    }
                }
                .padding(18)
            }
            .background(TTBackground())
            .navigationTitle("Friends")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showingLogin) {
                LoginView()
                    .environmentObject(session)
            }
            .task(id: session.isLoggedIn) {
                if session.isLoggedIn {
                    await loadFollowing()
                }
            }
            .task(id: query) {
                let trimmed = query.trimmed
                guard trimmed.count >= 2 else {
                    results = []
                    return
                }

                isSearching = true
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard !Task.isCancelled else { return }
                await search(trimmed)
                isSearching = false
            }
        }
    }

    private var searchField: some View {
        TTSearchField(placeholder: "Search display names", text: $query)
    }

    private var followingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TTSectionHeader(title: "Following", subtitle: "\(following.count)")
                Spacer()
                if isLoading {
                    ProgressView().controlSize(.small)
                }
            }

            ForEach(following) { profile in
                friendRow(profile)
            }
        }
    }

    private var resultsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TTSectionHeader(title: "Search results")
                Spacer()
                if isSearching {
                    ProgressView().controlSize(.small)
                }
            }

            if results.isEmpty && !isSearching {
                Text("No people found.")
                    .font(.subheadline)
                    .foregroundStyle(TTTheme.subtleInk)
            } else {
                ForEach(results) { profile in
                    friendRow(profile)
                }
            }
        }
    }

    private func friendRow(_ profile: ProfileSummary) -> some View {
        TTCard {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(TTTheme.accentSoft)
                        .frame(width: 42, height: 42)
                    Text(initials(for: profile.name))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(TTTheme.accent)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(profile.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(TTTheme.ink)
                    Text(followingIDs.contains(profile.id) ? "Following" : "Not following")
                        .font(.caption2)
                        .foregroundStyle(TTTheme.subtleInk)
                }

                Spacer()

                TTPill(followingIDs.contains(profile.id) ? "Following" : "Follow",
                       systemImage: followingIDs.contains(profile.id) ? "checkmark" : "plus",
                       isSelected: followingIDs.contains(profile.id)) {
                    Task { await toggleFollow(profile) }
                }
            }
        }
    }

    private func initials(for name: String) -> String {
        let letters = name.split(separator: " ").prefix(2).compactMap { $0.first }
        return letters.isEmpty ? "T" : String(letters).uppercased()
    }

    private func loadFollowing() async {
        isLoading = true
        defer { isLoading = false }

        do {
            let ids = try await SupabaseService.shared.fetchFollowingIDs()
            followingIDs = Set(ids)
            following = try await SupabaseService.shared.fetchProfiles(ids: ids)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func search(_ text: String) async {
        do {
            results = try await SupabaseService.shared.searchProfiles(query: text)
            errorMessage = nil
        } catch {
            results = []
            errorMessage = error.localizedDescription
        }
    }

    private func toggleFollow(_ profile: ProfileSummary) async {
        let wasFollowing = followingIDs.contains(profile.id)

        do {
            if wasFollowing {
                try await SupabaseService.shared.unfollow(userID: profile.id)
                followingIDs.remove(profile.id)
                following.removeAll { $0.id == profile.id }
            } else {
                try await SupabaseService.shared.follow(userID: profile.id)
                followingIDs.insert(profile.id)
                if !following.contains(where: { $0.id == profile.id }) {
                    following.insert(profile, at: 0)
                }
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
