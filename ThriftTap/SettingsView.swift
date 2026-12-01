import SwiftUI
import Foundation
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject var store: ShopStore
    @Environment(\.dismiss) private var dismiss

    @State private var exportURL: URL?
    @State private var showingImporter = false
    @State private var showingResetConfirmation = false
    @State private var showingOnboarding = false
    @State private var importMessage: String?
    @State private var showingImportResult = false

    private let radiusOptions = [5, 10, 25, 50, 100]

    var body: some View {
        NavigationStack {
            Form {
                Section("Search") {
                    Picker("Search radius", selection: Binding(
                        get: { store.searchRadiusKm },
                        set: { store.updateSearchRadius(km: $0) }
                    )) {
                        ForEach(radiusOptions, id: \.self) { km in
                            Text("\(km) km").tag(km)
                        }
                    }

                    if store.searchCenter != nil {
                        HStack {
                            Label(store.searchOriginLabel, systemImage: "mappin.and.ellipse")
                            Spacer()
                            Button("Clear") { store.clearSearchCenter() }
                                .font(.caption)
                        }
                    }
                }

                if !store.recentSearches.isEmpty {
                    Section("Search History") {
                        Button(role: .destructive) {
                            store.clearRecentSearches()
                        } label: {
                            Label("Clear Recent Searches", systemImage: "clock.arrow.circlepath")
                        }
                    }
                }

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

                Section("Community Reports") {
                    HStack {
                        Label(store.isLoadingReports ? "Loading reports…" : "Reports", systemImage: "text.bubble")
                        Spacer()
                        Text(store.reportSyncError == nil ? "Synced" : "Error")
                            .font(.caption)
                            .foregroundStyle(store.reportSyncError == nil ? .secondary : .red)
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
                }

                Section("Help") {
                    Button {
                        showingOnboarding = true
                    } label: {
                        Label("Show Welcome Screens", systemImage: "sparkles")
                    }
                }

                Section {
                    Button(role: .destructive) {
                        showingResetConfirmation = true
                    } label: {
                        Label("Reset App Data", systemImage: "trash")
                    }
                }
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
            .alert("Import", isPresented: $showingImportResult) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(importMessage ?? "")
            }
            .confirmationDialog("Reset App Data?",
                                isPresented: $showingResetConfirmation,
                                titleVisibility: .visible) {
                Button("Reset", role: .destructive) {
                    store.resetAllData()
                    dismiss()
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("This removes your saved shops, visits, added shops, notes, trip, and categories. This can't be undone.")
            }
            .sheet(isPresented: $showingOnboarding) {
                OnboardingView { showingOnboarding = false }
            }
        }
    }
}
