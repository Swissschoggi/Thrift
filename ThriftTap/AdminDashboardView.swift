import SwiftUI

struct AdminDashboardView: View {
    @EnvironmentObject private var session: UserSession
    @Environment(\.dismiss) private var dismiss

    @State private var stats: AdminDashboardStats?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showingEditSuggestions = false
    @State private var showingIssueReports = false
    @State private var showingPhotoModeration = false

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if isLoading && stats == nil {
                        TTLoadingView(message: "Loading dashboard…")
                            .frame(height: 320)
                    } else {
                        analyticsSection
                    }

                    moderationSection

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                .padding(18)
            }
            .background(TTBackground())
            .navigationTitle("Admin")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showingEditSuggestions) {
                EditSuggestionsView()
            }
            .sheet(isPresented: $showingIssueReports) {
                IssueReportsView()
            }
            .sheet(isPresented: $showingPhotoModeration) {
                PhotoModerationView()
            }
            .task {
                await load()
            }
        }
    }

    private var analyticsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            TTSectionHeader(title: "Analytics",
                            subtitle: "Community and moderation overview")

            LazyVGrid(columns: columns, spacing: 10) {
                statCard("Pending edits", stats?.pendingEditSuggestions)
                statCard("Shop reports", stats?.pendingIssueReports)
                statCard("Photo reports", stats?.photoReports)
                statCard("Hidden photos", stats?.hiddenPhotos)
                statCard("Profiles", stats?.profiles)
                statCard("Shops", stats?.shops)
                statCard("Photos", stats?.photos)
                statCard("Boards visible", stats?.boardsVisible)
            }
        }
    }

    private func statCard(_ title: String, _ value: Int?) -> some View {
        TTCard {
            VStack(alignment: .leading, spacing: 4) {
                Text(value.map(String.init) ?? "—")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(TTTheme.ink)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(TTTheme.subtleInk)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var moderationSection: some View {
        TTCard {
            VStack(alignment: .leading, spacing: 12) {
                TTSectionHeader(title: "Moderation",
                                subtitle: "Review and action reports")

                Button {
                    showingEditSuggestions = true
                } label: {
                    Label("Edit Suggestions", systemImage: "pencil.and.list.clipboard")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(TTSecondaryButtonStyle())

                Button {
                    showingIssueReports = true
                } label: {
                    Label("Shop Reports", systemImage: "exclamationmark.bubble")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(TTSecondaryButtonStyle())

                Button {
                    showingPhotoModeration = true
                } label: {
                    Label("Photo Moderation", systemImage: "checkmark.shield")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(TTSecondaryButtonStyle())
            }
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }

        do {
            stats = try await SupabaseService.shared.fetchAdminStats()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
