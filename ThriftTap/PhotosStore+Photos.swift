import Foundation
import UIKit

extension PhotosStore {
    // MARK: - Photos

    func photos(for shop: Shop) -> [ShopPhoto] {
        photosByShop[shop.id] ?? []
    }

    func loadPhotos(for shop: Shop, force: Bool = false) {
        guard SupabaseService.shared.isConfigured else { return }
        if !force, photosByShop[shop.id] != nil { return }

        isLoadingPhotos = true

        Task { @MainActor [weak self] in
            do {
                let remote = try await SupabaseService.shared.fetchPhotos(shopID: shop.id)
                guard let self else { return }
                let photos = remote.map { ShopPhoto(remote: $0) }
                self.photosByShop[shop.id] = photos
                self.isLoadingPhotos = false
                self.photoError = nil
                self.loadPhotoLikes(for: photos)
            } catch {
                guard let self else { return }
                self.isLoadingPhotos = false
                self.photoError = "Couldn't load photos right now."
            }
        }
    }

    func loadPhotoFeed(force: Bool = false) {
        guard SupabaseService.shared.isConfigured else { return }
        if !force, !photoFeed.isEmpty { return }

        isLoadingPhotos = true

        Task { @MainActor [weak self] in
            do {
                let remote = try await SupabaseService.shared.fetchRecentPhotos()
                guard let self else { return }
                let photos = remote.map { ShopPhoto(remote: $0) }
                self.photoFeed = photos
                self.isLoadingPhotos = false
                self.photoError = nil
                self.loadPhotoLikes(for: photos)
            } catch {
                guard let self else { return }
                self.isLoadingPhotos = false
                self.photoError = "Couldn't load photos right now."
            }
        }
    }

    func photoFailureMessage(_ error: Error) -> String {
        let text = error.localizedDescription.lowercased()
        if text.contains("jwt") || text.contains("access denied") || text.contains("unauthorized") {
            return "Your session expired. Sign in again and try once more."
        }
        if text.contains("not signed in") {
            return "Sign in to post photos."
        }
        if text.contains("too large") || text.contains("payload") {
            return "That photo is too large."
        }
        return "Couldn't upload that photo. Please try again."
    }

    @MainActor
    func uploadPhoto(_ image: UIImage,
                     for shop: Shop,
                     caption: String?) async -> Bool {
        guard AuthTokenStore.shared.accessToken != nil else {
            photoError = SupabaseError.notSignedIn.localizedDescription
            return false
        }

        guard let data = ImageProcessing.jpegData(from: image) else {
            photoError = "That photo couldn't be prepared for upload."
            return false
        }

        if let message = ContentFilter.message(for: [caption]) {
            photoError = message
            return false
        }

        do {
            let remote = try await SupabaseService.shared.uploadShopPhoto(
                shop: shop,
                jpegData: data,
                caption: caption
            )
            let photo = ShopPhoto(remote: remote)
            photosByShop[shop.id, default: []].insert(photo, at: 0)
            photoFeed.insert(photo, at: 0)
            if photoFeed.count > 100 {
                photoFeed = Array(photoFeed.prefix(100))
            }
            photoError = nil
            Haptics.success()
            return true
        } catch {
            photoError = photoFailureMessage(error)
            return false
        }
    }

    @MainActor
    func deletePhoto(_ photo: ShopPhoto) async -> Bool {
        do {
            try await SupabaseService.shared.deleteShopPhoto(photo)
            photosByShop[photo.shopID]?.removeAll { $0.id == photo.id }
            photoFeed.removeAll { $0.id == photo.id }
            photoError = nil
            Haptics.tap()
            return true
        } catch {
            photoError = photoFailureMessage(error)
            return false
        }
    }

    // MARK: - Photo social

    func loadPhotoLikes(for photos: [ShopPhoto]) {
        guard SupabaseService.shared.isConfigured, !photos.isEmpty else { return }
        let ids = photos.map(\.id)

        Task { @MainActor [weak self] in
            guard let likes = try? await SupabaseService.shared.fetchPhotoLikes(photoIDs: ids) else {
                return
            }

            let currentUserID = AuthTokenStore.shared.userID?.uuidString.lowercased()
            guard let self else { return }

            for id in ids {
                self.photoLikeCounts[id] = 0
                self.likedPhotoIDs.remove(id)
            }
            for like in likes {
                self.photoLikeCounts[like.photoID, default: 0] += 1
                if let currentUserID,
                   like.userID.lowercased() == currentUserID {
                    self.likedPhotoIDs.insert(like.photoID)
                }
            }
        }
    }

    func loadComments(for photo: ShopPhoto, force: Bool = false) {
        if !force, photoComments[photo.id] != nil { return }
        isLoadingComments = true

        Task { @MainActor [weak self] in
            do {
                let remote = try await SupabaseService.shared.fetchPhotoComments(photoID: photo.id)
                guard let self else { return }
                self.photoComments[photo.id] = remote.map { ShopPhotoComment(remote: $0) }
                self.isLoadingComments = false
            } catch {
                guard let self else { return }
                self.isLoadingComments = false
            }
        }
    }

    @MainActor
    func togglePhotoLike(_ photo: ShopPhoto) async -> Bool {
        guard AuthTokenStore.shared.accessToken != nil else {
            photoError = "Sign in to like photos."
            return false
        }

        let wasLiked = likedPhotoIDs.contains(photo.id)

        do {
            if wasLiked {
                try await SupabaseService.shared.removePhotoLike(photoID: photo.id)
                likedPhotoIDs.remove(photo.id)
                photoLikeCounts[photo.id] = max((photoLikeCounts[photo.id] ?? 1) - 1, 0)
            } else {
                try await SupabaseService.shared.addPhotoLike(photoID: photo.id)
                likedPhotoIDs.insert(photo.id)
                photoLikeCounts[photo.id] = (photoLikeCounts[photo.id] ?? 0) + 1
            }
            photoError = nil
            Haptics.tap()
            return true
        } catch {
            photoError = photoFailureMessage(error)
            return false
        }
    }

    @MainActor
    func addComment(to photo: ShopPhoto, body: String) async -> Bool {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        guard trimmed.count <= 500 else {
            photoError = "Comments are limited to 500 characters."
            return false
        }
        if let message = ContentFilter.message(for: [trimmed]) {
            photoError = message
            return false
        }

        let name = displayNameProvider()
        let author = name.isEmpty ? "Thrifter" : name

        do {
            let remote = try await SupabaseService.shared.addPhotoComment(
                photoID: photo.id,
                body: trimmed,
                authorName: author
            )
            let comment = ShopPhotoComment(remote: remote)
            photoComments[photo.id, default: []].append(comment)
            photoError = nil
            return true
        } catch {
            photoError = photoFailureMessage(error)
            return false
        }
    }

    @MainActor
    func deleteComment(_ comment: ShopPhotoComment) async -> Bool {
        do {
            try await SupabaseService.shared.deletePhotoComment(id: comment.id)
            photoComments[comment.photoID]?.removeAll { $0.id == comment.id }
            return true
        } catch {
            photoError = photoFailureMessage(error)
            return false
        }
    }

    @MainActor
    func reportPhoto(_ photo: ShopPhoto,
                     reason: PhotoReportReason,
                     note: String?) async -> Bool {
        if let message = ContentFilter.message(for: [note]) {
            photoError = message
            return false
        }

        do {
            try await SupabaseService.shared.submitPhotoReport(
                photoID: photo.id,
                reason: reason.rawValue,
                note: note
            )
            photoError = nil
            return true
        } catch {
            photoError = photoFailureMessage(error)
            return false
        }
    }

    @MainActor
    func loadPhotoReports() async {
        guard AuthTokenStore.shared.accessToken != nil else { return }
        isModerating = true

        do {
            let remote = try await SupabaseService.shared.fetchPhotoReports()
            let reports = remote.map { PhotoReport(remote: $0) }
            let photos = try await SupabaseService.shared.fetchPhotosByIDs(
                Array(Set(reports.map(\.photoID)))
            )

            var byID: [String: ShopPhoto] = [:]
            for remotePhoto in photos {
                let photo = ShopPhoto(remote: remotePhoto)
                byID[photo.id] = photo
            }

            photoReports = reports
            moderationPhotos = byID
            isModerating = false
        } catch {
            photoError = photoFailureMessage(error)
            isModerating = false
        }
    }

    @MainActor
    func setPhotoHidden(_ photo: ShopPhoto, hidden: Bool) async -> Bool {
        do {
            try await SupabaseService.shared.setPhotoHidden(photoID: photo.id, hidden: hidden)
            if hidden {
                photosByShop[photo.shopID]?.removeAll { $0.id == photo.id }
                photoFeed.removeAll { $0.id == photo.id }
            }
            var stored = moderationPhotos[photo.id] ?? photo
            stored.isHidden = hidden
            moderationPhotos[photo.id] = stored
            return true
        } catch {
            photoError = photoFailureMessage(error)
            return false
        }
    }
}
