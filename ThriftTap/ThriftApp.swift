import SwiftUI

@main
struct ThriftApp: App {
    @StateObject private var store = ShopStore()
    @StateObject private var session = UserSession()

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(store)
                .environmentObject(session)
                .tint(Color("AccentBrown"))
                .task {
                    await session.refreshProfile()
                }
                .onReceive(session.$currentUser) { user in
                    if let user, !user.username.isEmpty {
                        store.setDisplayName(user.username)
                    }
                }
                .onOpenURL { url in
                    Task {
                        if url.host == "auth", url.path == "/confirm" {
                            _ = await session.handleEmailConfirmation(url: url)
                        } else if url.host == "reset-password",
                                  url.fragment?.contains("access_token") == true {
                            _ = await session.handlePasswordReset(url: url)
                        } else if url.host == "auth", url.path == "/callback" {
                            try? await session.signInWithGoogle(callbackURL: url)
                        }
                    }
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

            PassportView()
                .tag(TTAppTab.passport)
                .toolbar(.hidden, for: .tabBar)

            SavedView()
                .tag(TTAppTab.saved)
                .toolbar(.hidden, for: .tabBar)

            CheckInsView()
                .tag(TTAppTab.checkins)
                .toolbar(.hidden, for: .tabBar)
        }
        .tint(TTTheme.accent)
        .background(TTBackground())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            TTTabBar(selection: $selection)
        }
    }
}
