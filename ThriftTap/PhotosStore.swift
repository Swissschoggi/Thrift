import Foundation

/// Owns photo browsing, likes, comments, and photo moderation state.
/// Extracted from `ShopStore` so photo changes no longer invalidate every
/// view that observes core shop data.
final class PhotosStore: ObservableObject, @unchecked Sendable {
    @Published internal(set) var photosByShop: [String: [ShopPhoto]] = [:]
    @Published internal(set) var photoFeed: [ShopPhoto] = []
    @Published internal(set) var isLoadingPhotos = false
    @Published internal(set) var photoError: String?

    @Published internal(set) var photoLikeCounts: [String: Int] = [:]
    @Published internal(set) var likedPhotoIDs: Set<String> = []
    @Published internal(set) var photoComments: [String: [ShopPhotoComment]] = [:]
    @Published internal(set) var isLoadingComments = false
    @Published internal(set) var photoReports: [PhotoReport] = []
    @Published internal(set) var moderationPhotos: [String: ShopPhoto] = [:]
    @Published internal(set) var isModerating = false

    /// Supplies the author name for new comments. `ShopStore` wires this to the
    /// signed-in profile so `PhotosStore` does not depend on profile state.
    var displayNameProvider: () -> String = { "" }

    func reset() {
        photosByShop = [:]
        photoFeed = []
        photoError = nil
        isLoadingPhotos = false
        photoLikeCounts = [:]
        likedPhotoIDs = []
        photoComments = [:]
        photoReports = []
        moderationPhotos = [:]
        isModerating = false
    }
}
