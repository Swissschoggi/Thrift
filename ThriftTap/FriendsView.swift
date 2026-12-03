import SwiftUI

struct FriendsView: View {
    @EnvironmentObject private var session: UserSession
    @Environment(\.dismiss) private var dismiss

    private enum FriendsTab: String, CaseIterable, Identifiable {
        case following = "Following"
        case followers = "Followers"
        case requests = "Requests"
        case find = "Find"
        case leaderboard = "Ranks"

        var id: String { rawValue }
    }

    @State private var tab: FriendsTab = .following
    @State private var query = ""
    @State private var results: [ProfileSummary] = []
    @State private var following: [ProfileSummary] = []
    @State private var followers: [ProfileSummary] = []
    @State private var requests: [ProfileSummary] = []
    @State private var pendingFollowing: [ProfileSummary] = []
    @State private var followingIDs: Set<String> = []
    @State private var followerIDs: Set<String> = []
    @State private var requestIDs: Set<String> = []
    @State private var pendingFollowingIDs: Set<String> = []
    @State private var isLoading = false
    @State private var isSearching = false
    @State private var errorMessage: String?
    @State private var showingLogin = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if session.isLoggedIn {
                        TTSegmentedControl(items: FriendsTab.allCases,
                                           selection: $tab,
                                           title: { $0.rawValue })

                        switch tab {
                        case .following:
                            followingContent
                        case .followers:
                            followersContent
                        case .requests:
                            requestsContent
                        case .find:
                            findContent
                        case .leaderboard:
                            FriendsLeaderboardView()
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
            .refreshable {
                await loadAll()
            }
            .task(id: session.isLoggedIn) {
                if session.isLoggedIn {
                    await loadAll()
                } else {
                    reset()
                }
            }
            .task(id: "\(tab.rawValue)|\(query)") {
                guard session.isLoggedIn else { return }
                guard tab == .find else {
                    isSearching = false
                    return
                }

                let trimmed = query.trimmed
                guard trimmed.count >= 2 else {
                    results = []
                    isSearching = false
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

    private var followingContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader(title: "Following", subtitle: "\(following.count)")

            if following.isEmpty && pendingFollowing.isEmpty {
                TTEmptyState(icon: "person.2",
                             title: "No one followed yet",
                             message: "Find thrifters you know and send them a follow request.") {
                    Button("Find People") {
                        tab = .find
                    }
                    .buttonStyle(TTPrimaryButtonStyle())
                    .padding(.top, 4)
                }
                .padding(.top, 8)
            } else {
                ForEach(following) { profile in
                    friendRow(profile)
                }

                if !pendingFollowing.isEmpty {
                    TTSectionHeader(title: "Requested", subtitle: "\(pendingFollowing.count)")
                        .padding(.top, 8)

                    ForEach(pendingFollowing) { profile in
                        friendRow(profile)
                    }
                }
            }
        }
    }

    private var followersContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader(title: "Followers", subtitle: "\(followers.count)")

            if followers.isEmpty {
                TTEmptyState(icon: "person.crop.circle.badge.questionmark",
                             title: "No followers yet",
                             message: "When someone asks to follow you, their request will appear in Requests.")
                    .padding(.top, 8)
            } else {
                ForEach(followers) { profile in
                    friendRow(profile)
                }
            }
        }
    }

    private var requestsContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader(title: "Requests", subtitle: "\(requests.count)")

            if requests.isEmpty {
                TTEmptyState(icon: "person.badge.clock",
                             title: "No pending requests",
                             message: "People who want to follow you will show up here for approval.")
                    .padding(.top, 8)
            } else {
                ForEach(requests) { profile in
                    requestRow(profile)
                }
            }
        }
    }

    private var findContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            TTSearchField(placeholder: "Search display names", text: $query)

            if query.trimmed.isEmpty {
                TTEmptyState(icon: "magnifyingglass",
                             title: "Find thrifters",
                             message: "Search by display name to send a follow request.")
                    .padding(.top, 8)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        TTSectionHeader(title: "Search results")
                        Spacer()
                        if isSearching {
                            ProgressView().controlSize(.small)
                        }
                    }

                    if query.trimmed.count < 2 {
                        Text("Type at least 2 characters.")
                            .font(.subheadline)
                            .foregroundStyle(TTTheme.subtleInk)
                    } else if results.isEmpty && !isSearching {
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
        }
    }

    private func sectionHeader(title: String, subtitle: String) -> some View {
        HStack {
            TTSectionHeader(title: title, subtitle: subtitle)
            Spacer()
            if isLoading {
                ProgressView().controlSize(.small)
            }
        }
    }

    private func friendRow(_ profile: ProfileSummary) -> some View {
        let isFollowing = followingIDs.contains(profile.id)
        let followsYou = followerIDs.contains(profile.id)
        let isPendingOutgoing = pendingFollowingIDs.contains(profile.id)
        let isPendingIncoming = requestIDs.contains(profile.id)

        return TTCard {
            HStack(spacing: 12) {
                avatar(for: profile)

                VStack(alignment: .leading, spacing: 2) {
                    Text(profile.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(TTTheme.ink)

                    Text(relationshipText(isFollowing: isFollowing,
                                          followsYou: followsYou,
                                          isPendingOutgoing: isPendingOutgoing,
                                          isPendingIncoming: isPendingIncoming))
                        .font(.caption2)
                        .foregroundStyle(followsYou || isPendingIncoming ? TTTheme.accent : TTTheme.subtleInk)
                }

                Spacer()

                TTPill(actionTitle(isFollowing: isFollowing,
                                   isPendingOutgoing: isPendingOutgoing,
                                   isPendingIncoming: isPendingIncoming),
                       systemImage: actionIcon(isFollowing: isFollowing,
                                               isPendingOutgoing: isPendingOutgoing,
                                               isPendingIncoming: isPendingIncoming),
                       isSelected: isFollowing || isPendingIncoming) {
                    Task {
                        if isFollowing {
                            await unfollow(profile)
                        } else if isPendingIncoming {
                            await acceptRequest(profile)
                        } else if isPendingOutgoing {
                            await cancelRequest(profile)
                        } else {
                            await sendRequest(profile)
                        }
                    }
                }
            }
        }
    }

    private func requestRow(_ profile: ProfileSummary) -> some View {
        TTCard {
            HStack(spacing: 12) {
                avatar(for: profile)

                VStack(alignment: .leading, spacing: 2) {
                    Text(profile.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(TTTheme.ink)
                    Text("Wants to follow you")
                        .font(.caption2)
                        .foregroundStyle(TTTheme.subtleInk)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 8) {
                    TTPill("Accept",
                           systemImage: "checkmark",
                           isSelected: true) {
                        Task { await acceptRequest(profile) }
                    }
                    TTPill("Decline",
                           systemImage: "xmark") {
                        Task { await declineRequest(profile) }
                    }
                }
            }
        }
    }

    private func avatar(for profile: ProfileSummary) -> some View {
        ZStack {
            Circle()
                .fill(TTTheme.accentSoft)
                .frame(width: 42, height: 42)
            Text(initials(for: profile.name))
                .font(.caption.weight(.bold))
                .foregroundStyle(TTTheme.accent)
        }
    }

    private func relationshipText(isFollowing: Bool,
                                   followsYou: Bool,
                                   isPendingOutgoing: Bool,
                                   isPendingIncoming: Bool) -> String {
        if isFollowing && followsYou { return "Mutual" }
        if isFollowing { return "Following" }
        if isPendingIncoming { return "Wants to follow you" }
        if isPendingOutgoing { return "Requested" }
        if followsYou { return "Follows you" }
        return "Not following"
    }

    private func actionTitle(isFollowing: Bool,
                             isPendingOutgoing: Bool,
                             isPendingIncoming: Bool) -> String {
        if isFollowing { return "Following" }
        if isPendingIncoming { return "Accept" }
        if isPendingOutgoing { return "Requested" }
        return "Request"
    }

    private func actionIcon(isFollowing: Bool,
                            isPendingOutgoing: Bool,
                            isPendingIncoming: Bool) -> String {
        if isFollowing { return "checkmark" }
        if isPendingIncoming { return "checkmark" }
        if isPendingOutgoing { return "clock" }
        return "plus"
    }

    private func initials(for name: String) -> String {
        let letters = name.split(separator: " ").prefix(2).compactMap { $0.first }
        return letters.isEmpty ? "T" : String(letters).uppercased()
    }

    private func loadAll() async {
        guard session.isLoggedIn else { return }

        isLoading = true
        defer { isLoading = false }

        do {
            async let followingIDsResult = SupabaseService.shared.fetchFollowingIDs()
            async let followerIDsResult = SupabaseService.shared.fetchFollowerIDs()
            async let requestIDsResult = SupabaseService.shared.fetchIncomingFollowRequestIDs()
            async let pendingIDsResult = SupabaseService.shared.fetchOutgoingFollowRequestIDs()
            let (followedIDs,
                 followerIDList,
                 requestIDList,
                 pendingIDList) = try await (followingIDsResult,
                                             followerIDsResult,
                                             requestIDsResult,
                                             pendingIDsResult)

            followingIDs = Set(followedIDs)
            followerIDs = Set(followerIDList)
            requestIDs = Set(requestIDList)
            pendingFollowingIDs = Set(pendingIDList)

            async let followingProfiles = SupabaseService.shared.fetchProfiles(ids: followedIDs)
            async let followerProfiles = SupabaseService.shared.fetchProfiles(ids: followerIDList)
            async let requestProfiles = SupabaseService.shared.fetchProfiles(ids: requestIDList)
            async let pendingProfiles = SupabaseService.shared.fetchProfiles(ids: pendingIDList)
            let (followingList,
                 followerList,
                 requestList,
                 pendingList) = try await (followingProfiles,
                                           followerProfiles,
                                           requestProfiles,
                                           pendingProfiles)

            following = sorted(followingList)
            followers = sorted(followerList)
            requests = sorted(requestList)
            pendingFollowing = sorted(pendingList)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func sorted(_ profiles: [ProfileSummary]) -> [ProfileSummary] {
        profiles.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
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

    private func sendRequest(_ profile: ProfileSummary) async {
        do {
            try await SupabaseService.shared.follow(userID: profile.id)
            pendingFollowingIDs.insert(profile.id)
            if !pendingFollowing.contains(where: { $0.id == profile.id }) {
                pendingFollowing = sorted(pendingFollowing + [profile])
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func cancelRequest(_ profile: ProfileSummary) async {
        do {
            try await SupabaseService.shared.unfollow(userID: profile.id)
            pendingFollowingIDs.remove(profile.id)
            pendingFollowing.removeAll { $0.id == profile.id }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func unfollow(_ profile: ProfileSummary) async {
        do {
            try await SupabaseService.shared.unfollow(userID: profile.id)
            followingIDs.remove(profile.id)
            following.removeAll { $0.id == profile.id }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func acceptRequest(_ profile: ProfileSummary) async {
        do {
            try await SupabaseService.shared.acceptFollowRequest(followerID: profile.id)
            requestIDs.remove(profile.id)
            requests.removeAll { $0.id == profile.id }
            followerIDs.insert(profile.id)
            if !followers.contains(where: { $0.id == profile.id }) {
                followers = sorted(followers + [profile])
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func declineRequest(_ profile: ProfileSummary) async {
        do {
            try await SupabaseService.shared.declineFollowRequest(followerID: profile.id)
            requestIDs.remove(profile.id)
            requests.removeAll { $0.id == profile.id }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func reset() {
        tab = .following
        query = ""
        results = []
        following = []
        followers = []
        requests = []
        pendingFollowing = []
        followingIDs = []
        followerIDs = []
        requestIDs = []
        pendingFollowingIDs = []
        errorMessage = nil
    }
}
