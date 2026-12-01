import SwiftUI

struct BoardsView: View {
    @EnvironmentObject private var store: ShopStore
    @EnvironmentObject private var session: UserSession
    @Environment(\.dismiss) private var dismiss

    @State private var showingCreateBoard = false
    @State private var showingLogin = false

    var body: some View {
        NavigationStack {
            ScrollView {
                if !session.isLoggedIn {
                    TTEmptyState(icon: "person.crop.circle.badge.exclamationmark",
                                 title: "Sign in for boards",
                                 message: "Boards are saved to your account.") {
                        Button("Sign In") { showingLogin = true }
                            .buttonStyle(TTPrimaryButtonStyle())
                            .padding(.top, 4)
                    }
                    .padding(.top, 24)
                } else if store.boards.isEmpty {
                    if store.isWorkingOnBoard {
                        TTLoadingView(message: "Loading boards…")
                            .frame(height: 320)
                    } else {
                        TTEmptyState(icon: "rectangle.stack",
                                     title: "No boards yet",
                                     message: "Collect photos into boards for a room, an outfit, or anything you're hunting for.") {
                            Button("Create Board") { showingCreateBoard = true }
                                .buttonStyle(TTPrimaryButtonStyle())
                                .padding(.top, 4)
                        }
                        .padding(.top, 24)
                    }
                } else {
                    LazyVStack(spacing: 12) {
                        ForEach(store.boards) { board in
                            NavigationLink {
                                BoardDetailView(board: board)
                            } label: {
                                boardRow(board)
                            }
                            .buttonStyle(TTPressableStyle(scale: 0.98))
                        }
                    }
                    .padding(16)
                }

                if let error = store.boardsError {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding(.horizontal, 16)
                }
            }
            .background(TTBackground())
            .navigationTitle("Boards")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showingCreateBoard = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .disabled(!session.isLoggedIn)
                }
            }
            .sheet(isPresented: $showingCreateBoard) {
                CreateBoardView()
                    .environmentObject(store)
            }
            .sheet(isPresented: $showingLogin) {
                LoginView()
                    .environmentObject(session)
            }
            .task {
                await store.loadBoards()
                await store.refreshPinterestStatus()
            }
        }
    }

    private func boardRow(_ board: Board) -> some View {
        TTCard {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(TTTheme.accentSoft)
                    Image(systemName: board.isPublic ? "globe" : "lock")
                        .font(.title3)
                        .foregroundStyle(TTTheme.accent)
                }
                .frame(width: 52, height: 52)

                VStack(alignment: .leading, spacing: 3) {
                    Text(board.name)
                        .font(.headline)
                        .foregroundStyle(TTTheme.ink)
                    if let description = board.description, !description.isEmpty {
                        Text(description)
                            .font(.caption)
                            .foregroundStyle(TTTheme.subtleInk)
                            .lineLimit(2)
                    }
                    Text(board.isPublic ? "Public board" : "Private board")
                        .font(.caption2)
                        .foregroundStyle(TTTheme.subtleInk)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(TTTheme.subtleInk)
            }
        }
    }
}

private struct CreateBoardView: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var description = ""
    @State private var isPublic = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    TTCard {
                        VStack(alignment: .leading, spacing: 12) {
                            TTSectionHeader(title: "New board",
                                            subtitle: "Give it a name and choose who can see it")

                            TextField("Board name", text: $name)
                                .textInputAutocapitalization(.sentences)
                                .padding(12)
                                .background(TTTheme.canvas.opacity(0.65),
                                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                            TextField("Description (optional)", text: $description, axis: .vertical)
                                .textInputAutocapitalization(.sentences)
                                .padding(12)
                                .background(TTTheme.canvas.opacity(0.65),
                                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                            TTToggleRow(title: "Public board",
                                        systemImage: "globe",
                                        isOn: $isPublic)
                                .font(.subheadline)
                        }
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }

                    Button {
                        Task { await create() }
                    } label: {
                        HStack(spacing: 8) {
                            if isSaving {
                                ProgressView().tint(.white)
                            }
                            Text("Create Board")
                        }
                    }
                    .buttonStyle(TTPrimaryButtonStyle())
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving)
                }
                .padding(18)
            }
            .background(TTBackground())
            .navigationTitle("Create Board")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func create() async {
        isSaving = true
        let board = await store.createBoard(name: name,
                                            description: description,
                                            isPublic: isPublic)
        isSaving = false

        if board != nil {
            dismiss()
        } else {
            errorMessage = store.boardsError ?? "Couldn't create that board."
        }
    }
}

struct BoardDetailView: View {
    @EnvironmentObject private var store: ShopStore
    @EnvironmentObject private var session: UserSession
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    let board: Board

    @State private var selectedPhoto: ShopPhoto?
    @State private var showingDeleteConfirmation = false
    @State private var exportMessage: String?
    @State private var showingExportResult = false
    @State private var isExporting = false

    private var photos: [ShopPhoto] {
        store.boardPhotos[board.id] ?? []
    }

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                pinterestCard

                if photos.isEmpty {
                    TTEmptyState(icon: "photo.on.rectangle.angled",
                                 title: "No photos yet",
                                 message: "Open a photo from any shop and tap Save to Board.")
                        .padding(.top, 8)
                } else {
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(photos) { photo in
                            Button {
                                selectedPhoto = photo
                            } label: {
                                BoardPhotoCell(photo: photo)
                            }
                            .buttonStyle(TTPressableStyle(scale: 0.97))
                            .contextMenu {
                                Button(role: .destructive) {
                                    Task {
                                        _ = await store.removePhoto(photo, from: board)
                                    }
                                } label: {
                                    Label("Remove from Board", systemImage: "trash")
                                }
                            }
                        }
                    }
                }

                if let error = store.boardsError {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
            .padding(16)
        }
        .background(TTBackground())
        .navigationTitle(board.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button(role: .destructive) {
                        showingDeleteConfirmation = true
                    } label: {
                        Label("Delete Board", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .confirmationDialog("Delete this board?",
                            isPresented: $showingDeleteConfirmation,
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                Task {
                    if await store.deleteBoard(board) {
                        dismiss()
                    }
                }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Photos stay in the shop's photo feed; only the board is removed.")
        }
        .sheet(item: $selectedPhoto) { photo in
            ShopPhotoViewer(photo: photo)
        }
        .alert("Pinterest", isPresented: $showingExportResult) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(exportMessage ?? "")
        }
        .task {
            await store.loadBoardPhotos(board)
            await store.refreshPinterestStatus()
        }
    }

    private var header: some View {
        TTCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(board.name)
                        .font(.title3.bold())
                        .foregroundStyle(TTTheme.ink)
                    Spacer()
                    Text(board.isPublic ? "Public" : "Private")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(TTTheme.accent)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(TTTheme.accentSoft, in: Capsule())
                }

                if let description = board.description, !description.isEmpty {
                    Text(description)
                        .font(.subheadline)
                        .foregroundStyle(TTTheme.subtleInk)
                }

                Text("\(photos.count) photo\(photos.count == 1 ? "" : "s")")
                    .font(.caption)
                    .foregroundStyle(TTTheme.subtleInk)
            }
        }
    }

    private var pinterestCard: some View {
        TTCard {
            VStack(alignment: .leading, spacing: 12) {
                TTSectionHeader(title: "Pinterest",
                                subtitle: store.pinterestConnected ? "Connected" : "Publish this board as pins")

                if store.pinterestConnected {
                    Button {
                        Task { await export() }
                    } label: {
                        HStack(spacing: 8) {
                            if isExporting {
                                ProgressView().tint(.white)
                            }
                            Label("Publish to Pinterest", systemImage: "pin")
                        }
                    }
                    .buttonStyle(TTPrimaryButtonStyle())
                    .disabled(photos.isEmpty || isExporting)

                    Button(role: .destructive) {
                        Task { await store.disconnectPinterest() }
                    } label: {
                        Label("Disconnect Pinterest", systemImage: "link.badge.minus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(TTSecondaryButtonStyle())
                } else {
                    Text("Connect your Pinterest account to publish these photos as pins.")
                        .font(.footnote)
                        .foregroundStyle(TTTheme.subtleInk)

                    Button {
                        Task { await connect() }
                    } label: {
                        Label("Connect Pinterest", systemImage: "pin")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(TTSecondaryButtonStyle())
                }
            }
        }
    }

    private func connect() async {
        guard let url = await store.startPinterestConnection() else { return }
        openURL(url)
    }

    private func export() async {
        isExporting = true
        let result = await store.exportBoard(board)
        isExporting = false

        if let result {
            let created = result.created ?? 0
            let failed = result.failed ?? 0
            exportMessage = "Published \(created) pin\(created == 1 ? "" : "s")."
            if failed > 0 {
                exportMessage? += " \(failed) couldn't be published."
            }
        } else {
            exportMessage = store.boardsError ?? "Couldn't publish to Pinterest."
        }

        showingExportResult = true
    }
}

private struct BoardPhotoCell: View {
    let photo: ShopPhoto

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if let url = photo.imageURL {
                AsyncImage(url: url) { image in
                    image
                        .resizable()
                        .scaledToFill()
                } placeholder: {
                    ZStack {
                        TTTheme.accentSoft
                        ProgressView()
                    }
                }
            } else {
                TTTheme.accentSoft
            }

            LinearGradient(colors: [.clear, .black.opacity(0.6)],
                           startPoint: .center,
                           endPoint: .bottom)

            Text(photo.shopName ?? "Shop photo")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(8)
        }
        .frame(height: 180)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(TTTheme.stroke, lineWidth: 1)
        )
    }
}

struct BoardPickerSheet: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss

    let photo: ShopPhoto

    @State private var showingCreateBoard = false
    @State private var addedBoardID: String?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if store.boards.isEmpty {
                        TTEmptyState(icon: "rectangle.stack.badge.plus",
                                     title: "No boards yet",
                                     message: "Create a board to save this photo.") {
                            Button("Create Board") { showingCreateBoard = true }
                                .buttonStyle(TTPrimaryButtonStyle())
                                .padding(.top, 4)
                        }
                        .padding(.top, 20)
                    } else {
                        ForEach(store.boards) { board in
                            Button {
                                Task { await add(to: board) }
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: addedBoardID == board.id ? "checkmark.circle.fill" : "rectangle.stack")
                                        .font(.title3)
                                        .foregroundStyle(TTTheme.accent)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(board.name)
                                            .font(.headline)
                                            .foregroundStyle(TTTheme.ink)
                                        Text(board.isPublic ? "Public board" : "Private board")
                                            .font(.caption)
                                            .foregroundStyle(TTTheme.subtleInk)
                                    }
                                    Spacer()
                                }
                                .padding(12)
                                .background(TTTheme.paper,
                                            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(TTTheme.stroke, lineWidth: 1)
                                )
                            }
                            .buttonStyle(TTPressableStyle(scale: 0.98))
                        }
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                .padding(16)
            }
            .background(TTBackground())
            .navigationTitle("Save to Board")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showingCreateBoard = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showingCreateBoard) {
                CreateBoardView()
                    .environmentObject(store)
            }
            .task {
                await store.loadBoards()
            }
        }
    }

    private func add(to board: Board) async {
        if await store.addPhoto(photo, to: board) {
            addedBoardID = board.id
            Haptics.success()
            dismiss()
        } else {
            errorMessage = store.boardsError ?? "Couldn't add that photo."
        }
    }
}
