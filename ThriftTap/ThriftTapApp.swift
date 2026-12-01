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
    var body: some View {
        TabView {
            DiscoverView()
                .tabItem { Label("Discover", systemImage: "square.grid.2x2") }

            MapScreen()
                .tabItem { Label("Map", systemImage: "map") }

            PassportView()
                .tabItem { Label("Passport", systemImage: "rosette") }

            SavedView()
                .tabItem { Label("Saved", systemImage: "heart") }

            CheckInsView()
                .tabItem { Label("Check-ins", systemImage: "mappin.circle") }
        }
    }
}
