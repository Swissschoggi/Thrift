import SwiftUI
import Foundation
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject var store: ShopStore
    @EnvironmentObject var location: LocationStore
    @EnvironmentObject var session: UserSession
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var exportURL: URL?
    @State private var showingLogin = false
    @State private var showingAccount = false
    @State private var showingSignOutConfirmation = false
    @State private var showingImporter = false
    @State private var showingResetConfirmation = false
    @State private var showingOnboarding = false
    @State private var showingGoogleMapsImport = false
    @State private var importMessage: String?
    @State private var showingImportResult = false

    private let radiusOptions = [5, 10, 25, 50, 100]

    private var radiusBinding: Binding<Int> {
        Binding(
            get: { store.searchRadiusKm },
            set: { store.updateSearchRadius(km: $0) }
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                accountSection
                searchSection
                if !store.recentSearches.isEmpty {
                    historySection
                }
                communitySection
                fleaIndexSection
                reportsSection
                dataSection
                helpSection
                aboutSection
                resetSection
            }
            .scrollContentBackground(.hidden)
            .background(TTBackground())
            .toolbarBackground(.hidden, for: .navigationBar)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .fileImporter(isPresented: $showingImporter,
                          allowedContentTypes: [.json]) { result in
                handleImport(result)
            }
            .sheet(isPresented: $showingLogin) {
                LoginView()
            }
            .sheet(isPresented: $showingAccount) {
                AccountView()
            }
            .confirmationDialog("Sign out?",
                                isPresented: $showingSignOutConfirmation,
                                titleVisibility: .visible) {
                Button("Sign Out", role: .destructive) {
                    Task { await session.logout() }
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("You’ll need to sign in again to add shops or review finds.")
            }
            .alert("Import", isPresented: $showingImportResult) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(importMessage ?? "")
            }
            .confirmationDialog("Reset App Data?",
                                isPresented: $showingResetConfirmation,
                                titleVisibility: .visible) {
                resetDialogActions
            } message: {
                Text("This removes your saved shops, visits, added shops, notes, trip, and categories. This can't be undone.")
            }
            .sheet(isPresented: $showingOnboarding) {
                OnboardingView { showingOnboarding = false }
            }
            .sheet(isPresented: $showingGoogleMapsImport) {
                GoogleMapsListImportView()
                    .environmentObject(store)
            }
        }
    }

    private var accountSection: some View {
        Section("Account") {
            if let user = session.currentUser {
                HStack {
                    Label(user.username, systemImage: "person.crop.circle.fill")
                    Spacer()
                    Text(user.email)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Button {
                    showingAccount = true
                } label: {
                    Label("Manage Account", systemImage: "gearshape")
                }

                Button(role: .destructive) {
                    showingSignOutConfirmation = true
                } label: {
                    Label("Sign Out", systemImage: "rectangle.portrait.and.arrow.right")
                }
            } else {
                Button {
                    showingLogin = true
                } label: {
                    Label("Sign In or Create Account", systemImage: "person.crop.circle.badge.plus")
                }

                Text("An account is required to add shops and share ratings, categories, and amenities.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var searchSection: some View {
        Section("Search") {
            Picker("Search radius", selection: radiusBinding) {
                ForEach(radiusOptions, id: \.self) { km in
                    Text("\(km) km").tag(km)
                }
            }

            if location.searchCenter != nil {
                HStack {
                    Label(store.searchOriginLabel, systemImage: "mappin.and.ellipse")
                    Spacer()
                    Button("Clear") { store.clearSearchCenter() }
                        .font(.caption)
                }
            }
        }
    }

    private var historySection: some View {
        Section("Search History") {
            Button(role: .destructive) {
                store.clearRecentSearches()
            } label: {
                Label("Clear Recent Searches", systemImage: "clock.arrow.circlepath")
            }
        }
    }

    private var communitySection: some View {
        Section("Community") {
            if SupabaseConfig.isConfigured {
                HStack {
                    Label(store.isSyncing ? "Syncing…" : "Connected", systemImage: "cloud")
                    Spacer()
                    if let lastSyncedAt = store.lastSyncedAt {
                        Text(lastSyncedAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if let syncError = store.syncError {
                    Text(syncError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                Button {
                    store.syncCommunity()
                } label: {
                    Label("Sync Community", systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(store.isSyncing)
            } else {
                Text("Add your new Supabase project URL and anon key in SupabaseConfig.swift.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var fleaIndexSection: some View {
        Section("Flea Market Index") {
            HStack {
                Label("OpenStreetMap", systemImage: "globe")
                Spacer()
                Text(store.isLoadingExternal ? "Indexing…" : "On")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text("Flea markets and second-hand shops are indexed from OpenStreetMap with each search.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var reportsSection: some View {
        Section("Community Reports") {
            HStack {
                Label(store.isLoadingReports ? "Loading reports…" : "Reports",
                      systemImage: "text.bubble")
                Spacer()
                Text(store.reportSyncError == nil ? "Synced" : "Error")
                    .font(.caption)
                    .foregroundStyle(store.reportSyncError == nil ? TTTheme.subtleInk : Color.red)
            }

            if let reportSyncError = store.reportSyncError {
                Text(reportSyncError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            Text("Your tags, amenities, rating, and price are shared anonymously to build community consensus. Filters use what most people report.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var dataSection: some View {
        Section("Data") {
            if let exportURL {
                ShareLink(item: exportURL) {
                    Label("Export Backup", systemImage: "square.and.arrow.up")
                }
            } else {
                Button {
                    exportURL = store.exportBackupFileURL()
                } label: {
                    Label("Prepare Backup", systemImage: "square.and.arrow.up")
                }
            }

            Button {
                showingImporter = true
            } label: {
                Label("Import Backup", systemImage: "square.and.arrow.down")
            }

            Button {
                if session.isLoggedIn {
                    showingGoogleMapsImport = true
                } else {
                    showingLogin = true
                }
            } label: {
                Label("Import Google Maps List", systemImage: "map")
            }

            Text("Saved shops, check-ins, tags, ratings, trips, and activity live on this device. Export a backup before reinstalling.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var helpSection: some View {
        Section("Help") {
            Button {
                showingOnboarding = true
            } label: {
                Label("Show Welcome Screens", systemImage: "sparkles")
            }
        }
    }

    private var aboutSection: some View {
        Section("About") {
            Button {
                open("https://thriftapp.info/privacy.html")
            } label: {
                Label("Privacy Policy", systemImage: "hand.raised")
            }

            Button {
                open("https://thriftapp.info/terms.html")
            } label: {
                Label("Terms of Use", systemImage: "doc.text")
            }

            Button {
                open("mailto:support@thriftapp.info")
            } label: {
                Label("Contact Support", systemImage: "envelope")
            }

            HStack {
                Label("Version", systemImage: "info.circle")
                Spacer()
                Text(versionText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var versionText: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
        return "\(version) (\(build))"
    }

    private func open(_ string: String) {
        guard let url = URL(string: string) else { return }
        Haptics.tap()
        openURL(url)
    }

    private var resetSection: some View {
        Section {
            Button(role: .destructive) {
                showingResetConfirmation = true
            } label: {
                Label("Reset App Data", systemImage: "trash")
            }
        }
    }

    @ViewBuilder
    private var resetDialogActions: some View {
        Button("Reset", role: .destructive) {
            store.resetAllData()
            dismiss()
        }
        Button("Cancel", role: .cancel) { }
    }

    private func handleImport(_ result: Result<URL, any Error>) {
        switch result {
        case .success(let url):
            do {
                try store.importBackup(from: url)
                importMessage = "Backup imported."
            } catch {
                importMessage = "Couldn't import that backup."
            }
        case .failure:
            importMessage = "Couldn't import that backup."
        }
        showingImportResult = true
    }
}
