import SwiftUI

@main
struct ThriftApp: App {
    @StateObject private var store = ShopStore()
    @StateObject private var session = UserSession()
    @Environment(\.scenePhase) private var scenePhase
    @State private var pendingGoogleMapsURL: String?
    @State private var sharedStorageError: String?

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(store)
                .environmentObject(session)
                .tint(Color("AccentBrown"))
                .task {
                    await session.refreshProfile()
                }
                .onChange(of: scenePhase) { _, phase in
                    guard phase == .active else { return }
                    Task { await session.refreshProfile() }
                }
                .onReceive(session.$currentUser) { user in
                    guard let user else {
                        store.clearPersonalLists()
                        store.setDisplayName("")
                        return
                    }

                    if !user.username.isEmpty {
                        store.setDisplayName(user.username)
                    }

                    Task {
                        await store.loadPersonalLists()
                        await store.loadBoards()
                        await store.refreshPinterestStatus()
                    }
                }
                .onOpenURL { url in
                    if url.host == "google-maps-import" {
                        switch SharedImportStore.consumePendingURL() {
                        case .success(let pendingURL):
                            pendingGoogleMapsURL = pendingURL
                            sharedStorageError = nil
                        case .failure(let error):
                            sharedStorageError = error.localizedDescription
                        }
                        return
                    }

                    Task {
                        if url.host == "auth", url.path == "/confirm" {
                            _ = await session.handleEmailConfirmation(url: url)
                        } else if url.host == "reset-password",
                                  url.fragment?.contains("access_token") == true {
                            _ = await session.handlePasswordReset(url: url)
                        } else if url.host == "auth", url.path == "/callback" {
                            try? await session.signInWithGoogle(callbackURL: url)
                        } else if url.host == "pinterest", url.path == "/connected" {
                            await store.refreshPinterestStatus()
                        }
                    }
                }
                .alert("Shared storage unavailable",
                       isPresented: Binding(
                           get: { sharedStorageError != nil },
                           set: { if !$0 { sharedStorageError = nil } }
                       )) {
                    Button("OK", role: .cancel) {
                        sharedStorageError = nil
                    }
                } message: {
                    Text(sharedStorageError ?? "")
                }
        }
    }
}

struct RootTabView: View {
    @State private var selection: TTAppTab = .discover

    var body: some View {
        TabView(selection: $selection) {
            DiscoverView()
                .tag(TTAppTab.discover)
                .toolbar(.hidden, for: .tabBar)

            MapScreen()
                .tag(TTAppTab.map)
                .toolbar(.hidden, for: .tabBar)

            ListsView(isTab: true)
                .tag(TTAppTab.lists)
                .toolbar(.hidden, for: .tabBar)

            TripView(isTab: true)
                .tag(TTAppTab.trips)
                .toolbar(.hidden, for: .tabBar)

            PassportView()
                .tag(TTAppTab.passport)
                .toolbar(.hidden, for: .tabBar)
        }
        .tint(TTTheme.accent)
        .background(TTBackground())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            TTTabBar(selection: $selection)
        }
    }
}
