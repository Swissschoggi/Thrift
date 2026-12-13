import Foundation

extension ShopStore {
    // MARK: - Boards

    @MainActor
    func loadBoards() async {
        guard AuthTokenStore.shared.accessToken != nil else { return }
        isWorkingOnBoard = true

        do {
            let remote = try await SupabaseService.shared.fetchBoards()
            boards = remote.map { Board(remote: $0) }
            boardsError = nil
        } catch {
            boardsError = error.localizedDescription
        }

        isWorkingOnBoard = false
    }

    @MainActor
    func createBoard(name: String,
                     description: String?,
                     isPublic: Bool) async -> Board? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            boardsError = "Give the board a name."
            return nil
        }

        if let message = ContentFilter.message(for: [trimmed, description]) {
            boardsError = message
            return nil
        }

        do {
            let remote = try await SupabaseService.shared.createBoard(
                name: trimmed,
                description: description?.trimmingCharacters(in: .whitespacesAndNewlines),
                isPublic: isPublic
            )
            let board = Board(remote: remote)
            boards.insert(board, at: 0)
            boardPhotos[board.id] = []
            boardsError = nil
            return board
        } catch {
            boardsError = error.localizedDescription
            return nil
        }
    }

    @MainActor
    func deleteBoard(_ board: Board) async -> Bool {
        do {
            try await SupabaseService.shared.deleteBoard(id: board.id)
            boards.removeAll { $0.id == board.id }
            boardPhotos[board.id] = nil
            return true
        } catch {
            boardsError = error.localizedDescription
            return false
        }
    }

    @MainActor
    func loadBoardPhotos(_ board: Board, force: Bool = false) async {
        if !force, boardPhotos[board.id] != nil { return }

        do {
            let ids = try await SupabaseService.shared.fetchBoardPhotoIDs(boardID: board.id)
            let remotePhotos = try await SupabaseService.shared.fetchPhotosByIDs(ids)
            boardPhotos[board.id] = remotePhotos.map { ShopPhoto(remote: $0) }
            boardsError = nil
        } catch {
            boardsError = error.localizedDescription
        }
    }

    @MainActor
    func addPhoto(_ photo: ShopPhoto, to board: Board) async -> Bool {
        do {
            try await SupabaseService.shared.addPhotoToBoard(boardID: board.id, photoID: photo.id)
            var photos = boardPhotos[board.id] ?? []
            if !photos.contains(where: { $0.id == photo.id }) {
                photos.insert(photo, at: 0)
            }
            boardPhotos[board.id] = photos
            boardsError = nil
            Haptics.success()
            return true
        } catch {
            boardsError = error.localizedDescription
            return false
        }
    }

    @MainActor
    func removePhoto(_ photo: ShopPhoto, from board: Board) async -> Bool {
        do {
            try await SupabaseService.shared.removePhotoFromBoard(boardID: board.id,
                                                                  photoID: photo.id)
            boardPhotos[board.id]?.removeAll { $0.id == photo.id }
            return true
        } catch {
            boardsError = error.localizedDescription
            return false
        }
    }

    // MARK: - Pinterest

    @MainActor
    func refreshPinterestStatus() async {
        guard AuthTokenStore.shared.accessToken != nil else {
            pinterestConnected = false
            return
        }

        pinterestConnected = (try? await SupabaseService.shared.isPinterestConnected()) ?? false
    }

    @MainActor
    func startPinterestConnection() async -> URL? {
        do {
            return try await SupabaseService.shared.startPinterestOAuth()
        } catch {
            boardsError = error.localizedDescription
            return nil
        }
    }

    @MainActor
    func exportBoard(_ board: Board) async -> PinterestExportResult? {
        let photos = boardPhotos[board.id] ?? []
        guard !photos.isEmpty else {
            boardsError = "Add at least one photo to the board first."
            return nil
        }

        isWorkingOnBoard = true
        defer { isWorkingOnBoard = false }

        do {
            let result = try await SupabaseService.shared.exportBoardToPinterest(
                name: board.name,
                description: board.description,
                photoIDs: photos.map(\.id),
                isPublic: board.isPublic
            )
            boardsError = nil
            return result
        } catch {
            boardsError = error.localizedDescription
            return nil
        }
    }

    @MainActor
    func disconnectPinterest() async {
        do {
            try await SupabaseService.shared.disconnectPinterest()
            pinterestConnected = false
        } catch {
            boardsError = error.localizedDescription
        }
    }
}
