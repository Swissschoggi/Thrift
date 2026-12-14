import SwiftUI

@main
struct ThriftApp: App {
    @StateObject private var store = ShopStore()
    @StateObject private var session = UserSession()
    @Environment(\.scenePhase) private var scenePhase
    @State private var googleMapsImportResult: GoogleMapsImportResult?
    @State private var googleMapsImportAlert: GoogleMapsImportAlert?
    @State private var sharedStorageError: String?
    @State private var deepLinkedShop: Shop?

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(store)
                .environmentObject(store.location)
                .environmentObject(store.trips)
                .environmentObject(store.photos)
                .environmentObject(session)
                .tint(Color("AccentBrown"))
                .task {
                    store.syncSharedImportIndex()
                    await session.refreshProfile()
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active || phase == .background {
                        store.syncSharedImportIndex()
                    }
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
                    if url.host == "shop" {
                        let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                            .queryItems?
                            .first(where: { $0.name == "id" })?
                            .value ?? ""
                        if let shop = store.shop(withID: id)
                            ?? store.tripShopCache.first(where: { $0.id == id }) {
                            deepLinkedShop = shop
                        }
                        return
                    }

                    if url.host == "google-maps-import" {
                        switch SharedImportStore.consumePendingURL() {
                        case .success(let pendingURL):
                            sharedStorageError = nil
                            Task {
                                do {
                                    let result = try await SupabaseService.shared
                                        .fetchGoogleMapsList(url: pendingURL)
                                    await MainActor.run {
                                        googleMapsImportResult = result
                                        googleMapsImportAlert = nil
                                    }
                                } catch {
                                    await MainActor.run {
                                        googleMapsImportResult = nil
                                        googleMapsImportAlert = GoogleMapsImportAlert(
                                            title: "Couldn't import list",
                                            message: error.localizedDescription
                                        )
                                    }
                                }
                            }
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
                .alert(item: $googleMapsImportAlert) { alert in
                    Alert(title: Text(alert.title),
                          message: Text(alert.message),
                          dismissButton: .default(Text("OK")))
                }
                .sheet(item: $googleMapsImportResult) { result in
                    ImportListReviewView(result: result)
                        .environmentObject(store)
                }
                .sheet(item: $deepLinkedShop) { shop in
                    ShopDetailView(shop: shop)
                }
        }
    }
}

private struct GoogleMapsImportAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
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
