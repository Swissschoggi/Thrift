import SwiftUI
import UIKit
import PhotosUI

enum ImageProcessing {
    static func jpegData(from image: UIImage,
                         maxDimension: CGFloat = 1080,
                         quality: CGFloat = 0.65) -> Data? {
        let longestSide = max(image.size.width, image.size.height)
        guard longestSide > 0 else { return nil }

        let scale = min(1, maxDimension / longestSide)
        let target = CGSize(width: image.size.width * scale,
                            height: image.size.height * scale)

        // Force 1x pixels so the encoded JPEG is the actual target size, not
        // 2x/3x the resolution of the device screen.
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }

        var currentQuality = quality
        var data = resized.jpegData(compressionQuality: currentQuality)

        // Keep the upload tiny. Most photos land well under this after the
        // first pass; the loop only catches unusually detailed images.
        while let current = data, current.count > 350_000, currentQuality > 0.4 {
            currentQuality -= 0.08
            data = resized.jpegData(compressionQuality: currentQuality)
        }

        return data
    }
}

struct ShopPhotosSection: View {
    @EnvironmentObject private var store: ShopStore
    @EnvironmentObject private var photos: PhotosStore
    @EnvironmentObject private var session: UserSession

    let shop: Shop

    @State private var showingAddPhoto = false
    @State private var showingLogin = false
    @State private var selectedPhoto: ShopPhoto?

    private var shopPhotos: [ShopPhoto] {
        photos.photos(for: shop)
    }

    var body: some View {
        TTCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    TTSectionHeader(title: "Photos",
                                    subtitle: "Real finds from this shop")

                    Spacer()

                    Button {
                        addPhoto()
                    } label: {
                        Image(systemName: "camera.badge.ellipsis")
                            .font(.title3)
                            .foregroundStyle(TTTheme.accent)
                    }
                    .buttonStyle(TTPressableStyle(scale: 0.88))
                    .accessibilityLabel("Add photo")
                }

                if shopPhotos.isEmpty {
                    Button {
                        addPhoto()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "photo.badge.plus")
                                .foregroundStyle(TTTheme.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Share a find")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(TTTheme.ink)
                                Text("Add a picture so the next thrifter knows what to expect.")
                                    .font(.caption)
                                    .foregroundStyle(TTTheme.subtleInk)
                                    .multilineTextAlignment(.leading)
                            }
                            Spacer()
                        }
                        .padding(10)
                        .background(TTTheme.accentSoft,
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(TTPressableStyle(scale: 0.98))
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(shopPhotos) { photo in
                                Button {
                                    selectedPhoto = photo
                                } label: {
                                    PhotoThumbnail(photo: photo, size: 112)
                                }
                                .buttonStyle(TTPressableStyle(scale: 0.96))
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                if let error = photos.photoError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
        .task {
            photos.loadPhotos(for: shop)
        }
        .sheet(isPresented: $showingAddPhoto) {
            AddShopPhotoView(shop: shop)
                .environmentObject(store)
                .environmentObject(session)
        }
        .sheet(isPresented: $showingLogin) {
            LoginView()
                .environmentObject(session)
        }
        .sheet(item: $selectedPhoto) { photo in
            ShopPhotoViewer(photo: photo)
                .environmentObject(store)
                .environmentObject(session)
        }
    }

    private func addPhoto() {
        guard session.isLoggedIn else {
            Haptics.tap()
            showingLogin = true
            return
        }

        showingAddPhoto = true
    }
}

private struct PhotoThumbnail: View {
    let photo: ShopPhoto
    let size: CGFloat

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

            LinearGradient(colors: [.clear, .black.opacity(0.55)],
                           startPoint: .center,
                           endPoint: .bottom)

            if let caption = photo.caption, !caption.isEmpty {
                Text(caption)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .padding(8)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(TTTheme.stroke, lineWidth: 1)
        )
    }
}

struct AddShopPhotoView: View {
    @EnvironmentObject private var store: ShopStore
    @EnvironmentObject private var photos: PhotosStore
    @Environment(\.dismiss) private var dismiss

    let shop: Shop

    @State private var pickerItem: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var caption = ""
    @State private var isUploading = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    TTCard {
                        VStack(alignment: .leading, spacing: 12) {
                            TTSectionHeader(title: "Add a photo",
                                            subtitle: shop.name)

                            PhotosPicker(selection: $pickerItem,
                                         matching: .images,
                                         photoLibrary: .shared()) {
                                Label(image == nil ? "Choose Photo" : "Change Photo",
                                      systemImage: "photo.on.rectangle.angled")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(TTSecondaryButtonStyle())

                            if let image {
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(maxHeight: 320)
                                    .frame(maxWidth: .infinity)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .strokeBorder(TTTheme.stroke, lineWidth: 1)
                                    )
                            }

                            TextField("Caption (optional)", text: $caption, axis: .vertical)
                                .textInputAutocapitalization(.sentences)
                                .foregroundStyle(TTTheme.ink)
                                .padding(12)
                                .background(TTTheme.canvas.opacity(0.65),
                                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(TTTheme.stroke, lineWidth: 1)
                                )
                        }
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }

                    Button {
                        Task { await upload() }
                    } label: {
                        HStack(spacing: 8) {
                            if isUploading {
                                ProgressView().tint(.white)
                            }
                            Text(isUploading ? "Uploading…" : "Post Photo")
                        }
                    }
                    .buttonStyle(TTPrimaryButtonStyle())
                    .disabled(image == nil || isUploading)
                }
                .padding(18)
            }
            .background(TTBackground())
            .navigationTitle("New Photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onChange(of: pickerItem) { _, newItem in
                Task {
                    guard let data = try? await newItem?.loadTransferable(type: Data.self),
                          let loaded = UIImage(data: data) else {
                        return
                    }
                    await MainActor.run {
                        image = loaded
                        errorMessage = nil
                    }
                }
            }
        }
    }

    private func upload() async {
        guard let image else {
            errorMessage = "Choose a photo first."
            return
        }

        isUploading = true
        errorMessage = nil

        let success = await photos.uploadPhoto(image, for: shop, caption: caption)

        isUploading = false

        if success {
            dismiss()
        } else {
            errorMessage = photos.photoError ?? "Couldn't upload that photo."
        }
    }
}

struct ShopPhotoViewer: View {
    @EnvironmentObject private var store: ShopStore
    @EnvironmentObject private var photos: PhotosStore
    @EnvironmentObject private var session: UserSession
    @Environment(\.dismiss) private var dismiss

    let photo: ShopPhoto

    @State private var showingDeleteConfirmation = false
    @State private var showingReport = false
    @State private var showingLogin = false
    @State private var showingBoards = false
    @State private var isDeleting = false
    @State private var commentDraft = ""
    @State private var isPostingComment = false
    @State private var errorMessage: String?

    private var canDelete: Bool {
        photo.userID.lowercased() == session.currentUser?.id.uuidString.lowercased()
    }

    private var isAdmin: Bool {
        session.currentUser?.isAdmin == true
    }

    private var storedPhoto: ShopPhoto {
        photos.moderationPhotos[photo.id] ?? photo
    }

    private var isLiked: Bool {
        photos.likedPhotoIDs.contains(photo.id)
    }

    private var likeCount: Int {
        photos.photoLikeCounts[photo.id] ?? 0
    }

    private var comments: [ShopPhotoComment] {
        photos.photoComments[photo.id] ?? []
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    photoImage
                    caption
                    metadata
                    socialActions
                    if session.isLoggedIn {
                        Button {
                            showingBoards = true
                        } label: {
                            Label("Save to Board", systemImage: "rectangle.stack.badge.plus")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(TTSecondaryButtonStyle())
                    }
                    commentsSection
                    if canDelete {
                        deleteButton
                    }
                    if isAdmin {
                        adminButton
                    }
                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                .padding(18)
            }
            .background(TTBackground())
            .navigationTitle("Photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showingLogin) {
                LoginView()
                    .environmentObject(session)
            }
            .sheet(isPresented: $showingReport) {
                PhotoReportSheet(photo: photo)
                    .environmentObject(store)
            }
            .sheet(isPresented: $showingBoards) {
                BoardPickerSheet(photo: photo)
                    .environmentObject(store)
            }
            .confirmationDialog("Delete this photo?",
                                isPresented: $showingDeleteConfirmation,
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    Task {
                        isDeleting = true
                        let success = await photos.deletePhoto(photo)
                        isDeleting = false
                        if success {
                            dismiss()
                        } else {
                            errorMessage = photos.photoError ?? "Couldn't delete that photo."
                        }
                    }
                }
                Button("Cancel", role: .cancel) { }
            }
            .task {
                photos.loadPhotoLikes(for: [photo])
                photos.loadComments(for: photo)
            }
        }
    }

    @ViewBuilder
    private var photoImage: some View {
        if let url = photo.imageURL {
            AsyncImage(url: url) { image in
                image
                    .resizable()
                    .scaledToFit()
            } placeholder: {
                TTLoadingView(message: "Loading photo…")
                    .frame(height: 340)
            }
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    @ViewBuilder
    private var caption: some View {
        if let caption = photo.caption, !caption.isEmpty {
            Text(caption)
                .font(.body)
                .foregroundStyle(TTTheme.ink)
        }
    }

    private var metadata: some View {
        HStack {
            Label(photo.shopName ?? "Shop photo", systemImage: "mappin.circle")
            Spacer()
            Text(photo.createdAt.formatted(date: .abbreviated, time: .omitted))
        }
        .font(.caption)
        .foregroundStyle(TTTheme.subtleInk)
    }

    private var socialActions: some View {
        HStack(spacing: 10) {
            Button {
                guard session.isLoggedIn else {
                    showingLogin = true
                    return
                }
                Task {
                    _ = await photos.togglePhotoLike(photo)
                }
            } label: {
                Label("\(likeCount)", systemImage: isLiked ? "heart.fill" : "heart")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(TTSecondaryButtonStyle())

            if let url = photo.imageURL {
                ShareLink(item: url) {
                    Label("Share", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(TTSecondaryButtonStyle())
            }

            Button {
                guard session.isLoggedIn else {
                    showingLogin = true
                    return
                }
                showingReport = true
            } label: {
                Label("Report", systemImage: "flag")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(TTSecondaryButtonStyle())
        }
    }

    private var commentsSection: some View {
        TTCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    TTSectionHeader(title: "Comments",
                                    subtitle: comments.isEmpty ? "Start the conversation" : "\(comments.count)")
                    Spacer()
                    if photos.isLoadingComments {
                        ProgressView()
                            .controlSize(.small)
                    }
                }

                if comments.isEmpty {
                    Text("No comments yet.")
                        .font(.subheadline)
                        .foregroundStyle(TTTheme.subtleInk)
                } else {
                    ForEach(comments) { comment in
                        commentRow(comment)
                    }
                }

                if session.isLoggedIn {
                    HStack(spacing: 8) {
                        TextField("Add a comment…", text: $commentDraft, axis: .vertical)
                            .lineLimit(1...4)
                            .textInputAutocapitalization(.sentences)
                            .padding(10)
                            .background(TTTheme.canvas.opacity(0.65),
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                        Button {
                            Task { await postComment() }
                        } label: {
                            if isPostingComment {
                                ProgressView()
                            } else {
                                Image(systemName: "paperplane.fill")
                            }
                        }
                        .buttonStyle(TTPressableStyle(scale: 0.9))
                        .disabled(commentDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isPostingComment)
                    }
                } else {
                    Button("Sign in to comment") {
                        showingLogin = true
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(TTTheme.accent)
                }
            }
        }
    }

    private func commentRow(_ comment: ShopPhotoComment) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(comment.authorName ?? "Thrifter")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(TTTheme.ink)
                    Text(comment.createdAt.formatted(.relative(presentation: .named)))
                        .font(.caption2)
                        .foregroundStyle(TTTheme.subtleInk)
                }
                Text(comment.body)
                    .font(.subheadline)
                    .foregroundStyle(TTTheme.ink)
            }

            Spacer()

            if comment.isOwnedByCurrentUser {
                Button {
                    Task {
                        _ = await photos.deleteComment(comment)
                    }
                } label: {
                    Image(systemName: "trash")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
    }

    private var deleteButton: some View {
        Button(role: .destructive) {
            showingDeleteConfirmation = true
        } label: {
            HStack(spacing: 8) {
                if isDeleting {
                    ProgressView()
                }
                Label("Delete Photo", systemImage: "trash")
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(TTSecondaryButtonStyle())
        .disabled(isDeleting)
    }

    private var adminButton: some View {
        Button {
            Task {
                let success = await photos.setPhotoHidden(storedPhoto,
                                                         hidden: !storedPhoto.isHidden)
                if !success {
                    errorMessage = photos.photoError ?? "Couldn't update this photo."
                }
            }
        } label: {
            Label(storedPhoto.isHidden ? "Restore to feed" : "Hide from feed",
                  systemImage: storedPhoto.isHidden ? "eye" : "eye.slash")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(TTSecondaryButtonStyle())
        .foregroundStyle(storedPhoto.isHidden ? TTTheme.accent : .red)
    }

    private func postComment() async {
        isPostingComment = true
        let success = await photos.addComment(to: photo, body: commentDraft)
        isPostingComment = false

        if success {
            commentDraft = ""
            errorMessage = nil
        } else {
            errorMessage = photos.photoError ?? "Couldn't post that comment."
        }
    }
}

private struct PhotoReportSheet: View {
    @EnvironmentObject private var store: ShopStore
    @EnvironmentObject private var photos: PhotosStore
    @Environment(\.dismiss) private var dismiss

    let photo: ShopPhoto

    @State private var reason: PhotoReportReason = .inappropriate
    @State private var note = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    TTCard {
                        VStack(alignment: .leading, spacing: 10) {
                            TTSectionHeader(title: "Why are you reporting this photo?",
                                            subtitle: photo.shopName ?? "Photo")

                            ForEach(PhotoReportReason.allCases) { option in
                                Button {
                                    Haptics.tap()
                                    reason = option
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: reason == option ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(reason == option ? TTTheme.accent : TTTheme.subtleInk)
                                        Text(option.rawValue)
                                            .foregroundStyle(TTTheme.ink)
                                        Spacer()
                                    }
                                    .padding(.vertical, 7)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(TTPressableStyle(scale: 0.98))
                            }
                        }
                    }

                    TTCard {
                        VStack(alignment: .leading, spacing: 10) {
                            TTSectionHeader(title: "Details", subtitle: "Optional")
                            TextField("What should a moderator know?", text: $note, axis: .vertical)
                                .foregroundStyle(TTTheme.ink)
                                .padding(12)
                                .background(TTTheme.canvas.opacity(0.65),
                                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(TTTheme.stroke, lineWidth: 1)
                                )
                        }
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }

                    Button {
                        Task { await submit() }
                    } label: {
                        HStack(spacing: 8) {
                            if isSubmitting {
                                ProgressView().tint(.white)
                            }
                            Text("Send Report")
                        }
                    }
                    .buttonStyle(TTPrimaryButtonStyle())
                    .disabled(isSubmitting)
                }
                .padding(18)
            }
            .background(TTBackground())
            .navigationTitle("Report Photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func submit() async {
        isSubmitting = true
        let success = await photos.reportPhoto(photo, reason: reason, note: note)
        isSubmitting = false

        if success {
            dismiss()
        } else {
            errorMessage = photos.photoError ?? "Couldn't send that report."
        }
    }
}

private struct ModerationGroup: Identifiable {
    let photoID: String
    let reports: [PhotoReport]

    var id: String { photoID }
}

struct PhotoModerationView: View {
    @EnvironmentObject private var store: ShopStore
    @EnvironmentObject private var photos: PhotosStore
    @Environment(\.dismiss) private var dismiss

    private var groupedReports: [ModerationGroup] {
        Dictionary(grouping: photos.photoReports, by: \.photoID)
            .map { ModerationGroup(photoID: $0.key, reports: $0.value) }
            .sorted { ($0.reports.first?.createdAt ?? .distantPast) > ($1.reports.first?.createdAt ?? .distantPast) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if photos.isModerating && photos.photoReports.isEmpty {
                        TTLoadingView(message: "Loading reports…")
                            .frame(height: 300)
                    } else if groupedReports.isEmpty {
                        TTEmptyState(icon: "checkmark.shield",
                                     title: "Nothing to review",
                                     message: "Reported photos will appear here.")
                            .padding(.top, 24)
                    } else {
                        ForEach(groupedReports) { group in
                            if let photo = photos.moderationPhotos[group.photoID] {
                                moderationCard(photo: photo, reports: group.reports)
                            }
                        }
                    }

                    if let error = photos.photoError {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                .padding(18)
            }
            .background(TTBackground())
            .navigationTitle("Photo Moderation")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                await photos.loadPhotoReports()
            }
        }
    }

    private func moderationCard(photo: ShopPhoto, reports: [PhotoReport]) -> some View {
        TTCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    if let url = photo.imageURL {
                        AsyncImage(url: url) { image in
                            image
                                .resizable()
                                .scaledToFill()
                        } placeholder: {
                            TTTheme.accentSoft
                        }
                        .frame(width: 76, height: 76)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(photo.shopName ?? "Shop photo")
                            .font(.headline)
                            .foregroundStyle(TTTheme.ink)
                        if let caption = photo.caption, !caption.isEmpty {
                            Text(caption)
                                .font(.caption)
                                .foregroundStyle(TTTheme.subtleInk)
                                .lineLimit(2)
                        }
                        Text(photo.isHidden ? "Hidden from feed" : "Visible in feed")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(photo.isHidden ? .red : TTTheme.accent)
                    }

                    Spacer()
                }

                ForEach(reports) { report in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(report.reason)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(TTTheme.ink)
                        if let note = report.note, !note.isEmpty {
                            Text(note)
                                .font(.caption)
                                .foregroundStyle(TTTheme.subtleInk)
                        }
                        Text(report.createdAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption2)
                            .foregroundStyle(TTTheme.subtleInk)
                    }
                }

                Button {
                    Task {
                        _ = await photos.setPhotoHidden(photo, hidden: !photo.isHidden)
                    }
                } label: {
                    Label(photo.isHidden ? "Restore to feed" : "Hide from feed",
                          systemImage: photo.isHidden ? "eye" : "eye.slash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(TTSecondaryButtonStyle())
            }
        }
    }
}

struct PhotoFeedView: View {
    @EnvironmentObject private var store: ShopStore
    @EnvironmentObject private var photos: PhotosStore

    @Environment(\.dismiss) private var dismiss
    @State private var selectedPhoto: ShopPhoto?
    @State private var selectedShop: Shop?

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                if photos.photoFeed.isEmpty {
                    if photos.isLoadingPhotos {
                        TTLoadingView(message: "Loading community photos…")
                            .frame(height: 320)
                    } else {
                        TTEmptyState(icon: "photo.on.rectangle.angled",
                                     title: "No photos yet",
                                     message: "Photos added to shops will show up here as they're shared.")
                            .padding(.top, 24)
                    }
                } else {
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(photos.photoFeed) { photo in
                            PhotoFeedCell(
                                photo: photo,
                                likeCount: photos.photoLikeCounts[photo.id] ?? 0,
                                onPhotoTap: { selectedPhoto = photo },
                                onShopTap: {
                                    if let shop = photo.shop ?? store.shop(withID: photo.shopID) {
                                        selectedShop = shop
                                    }
                                }
                            )
                        }
                    }
                    .padding(16)
                }
            }
            .background(TTBackground())
            .navigationTitle("Photo Feed")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .refreshable {
                photos.loadPhotoFeed(force: true)
            }
            .task {
                photos.loadPhotoFeed()
            }
            .sheet(item: $selectedPhoto) { photo in
                ShopPhotoViewer(photo: photo)
            }
            .sheet(item: $selectedShop) { shop in
                ShopDetailView(shop: shop)
            }
        }
    }
}

private struct PhotoFeedCell: View {
    let photo: ShopPhoto
    let likeCount: Int
    let onPhotoTap: () -> Void
    let onShopTap: () -> Void

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Button(action: onPhotoTap) {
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

                    LinearGradient(colors: [.clear, .black.opacity(0.62)],
                                   startPoint: .center,
                                   endPoint: .bottom)

                    if let caption = photo.caption, !caption.isEmpty {
                        Text(caption)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .padding(9)
                    }
                }
                .frame(height: 190)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)

            Button(action: onShopTap) {
                HStack(spacing: 4) {
                    Text(photo.shopName ?? "Shop")
                        .lineLimit(1)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .bold))
                }
                .font(.caption2.weight(.bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(.black.opacity(0.46), in: Capsule(style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(8)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .frame(height: 190)
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(TTTheme.stroke, lineWidth: 1)
        )
        .overlay(alignment: .topTrailing) {
            Label("\(likeCount)", systemImage: "heart.fill")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(.black.opacity(0.42), in: Capsule(style: .continuous))
                .padding(8)
        }
    }
}
