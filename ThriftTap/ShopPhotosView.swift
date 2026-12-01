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
    @EnvironmentObject private var session: UserSession

    let shop: Shop

    @State private var showingAddPhoto = false
    @State private var showingLogin = false
    @State private var selectedPhoto: ShopPhoto?

    private var photos: [ShopPhoto] {
        store.photos(for: shop)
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

                if photos.isEmpty {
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
                            ForEach(photos) { photo in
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

                if let error = store.photoError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
        .task {
            store.loadPhotos(for: shop)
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

        let success = await store.uploadPhoto(image, for: shop, caption: caption)

        isUploading = false

        if success {
            dismiss()
        } else {
            errorMessage = store.photoError ?? "Couldn't upload that photo."
        }
    }
}

struct ShopPhotoViewer: View {
    @EnvironmentObject private var store: ShopStore
    @EnvironmentObject private var session: UserSession
    @Environment(\.dismiss) private var dismiss

    let photo: ShopPhoto

    @State private var showingDeleteConfirmation = false
    @State private var isDeleting = false
    @State private var errorMessage: String?

    private var canDelete: Bool {
        photo.userID.lowercased() == session.currentUser?.id.uuidString.lowercased()
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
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

                    if let caption = photo.caption, !caption.isEmpty {
                        Text(caption)
                            .font(.body)
                            .foregroundStyle(TTTheme.ink)
                    }

                    HStack {
                        Label(photo.shopName ?? "Shop photo", systemImage: "mappin.circle")
                        Spacer()
                        Text(photo.createdAt.formatted(date: .abbreviated, time: .omitted))
                    }
                    .font(.caption)
                    .foregroundStyle(TTTheme.subtleInk)

                    if canDelete {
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
            .confirmationDialog("Delete this photo?",
                                isPresented: $showingDeleteConfirmation,
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    Task {
                        isDeleting = true
                        let success = await store.deletePhoto(photo)
                        isDeleting = false
                        if success {
                            dismiss()
                        } else {
                            errorMessage = store.photoError ?? "Couldn't delete that photo."
                        }
                    }
                }
                Button("Cancel", role: .cancel) { }
            }
        }
    }
}

struct PhotoFeedView: View {
    @EnvironmentObject private var store: ShopStore

    @Environment(\.dismiss) private var dismiss
    @State private var selectedPhoto: ShopPhoto?

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                if store.photoFeed.isEmpty {
                    if store.isLoadingPhotos {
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
                        ForEach(store.photoFeed) { photo in
                            Button {
                                selectedPhoto = photo
                            } label: {
                                PhotoFeedCell(photo: photo)
                            }
                            .buttonStyle(TTPressableStyle(scale: 0.97))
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
                store.loadPhotoFeed(force: true)
            }
            .task {
                store.loadPhotoFeed()
            }
            .sheet(item: $selectedPhoto) { photo in
                ShopPhotoViewer(photo: photo)
            }
        }
    }
}

private struct PhotoFeedCell: View {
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

            LinearGradient(colors: [.clear, .black.opacity(0.62)],
                           startPoint: .center,
                           endPoint: .bottom)

            VStack(alignment: .leading, spacing: 2) {
                Text(photo.shopName ?? "Shop photo")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)

                if let caption = photo.caption, !caption.isEmpty {
                    Text(caption)
                        .font(.caption2)
                        .lineLimit(2)
                        .opacity(0.9)
                }
            }
            .foregroundStyle(.white)
            .padding(9)
        }
        .frame(height: 190)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(TTTheme.stroke, lineWidth: 1)
        )
    }
}
