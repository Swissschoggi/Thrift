import SwiftUI

@main
struct ThriftTapApp: App {
    @StateObject private var store = ShopStore()

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(store)
                .tint(Color("AccentBrown"))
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
