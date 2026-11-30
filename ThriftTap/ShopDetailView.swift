import SwiftUI
import MapKit

struct ShopDetailView: View {
    @EnvironmentObject var store: ShopStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let shop: Shop

    @State private var showingEdit = false
    @State private var showingDeleteConfirmation = false

    private var current: Shop {
        store.shop(withID: shop.id) ?? shop
    }

    private var distanceText: String {
        store.distanceText(for: current)
    }

    private var phoneURL: URL? {
        guard let phone = current.phoneNumber else { return nil }
        let digits = phone.filter { $0.isNumber || $0 == "+" }
        guard !digits.isEmpty else { return nil }
        return URL(string: "tel://\(digits)")
    }

    private var websiteURL: URL? {
        guard let raw = current.websiteURLString else { return nil }
        return URL(string: raw)
    }

    private var websiteHost: String? {
        guard let url = websiteURL, let host = url.host else { return nil }
        return host.replacingOccurrences(of: "www.", with: "")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    Divider()
                    info
                    Divider()
                    actions
                }
                .padding()
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showingEdit) {
                AddShopView(shopToEdit: current)
            }
            .confirmationDialog("Remove this shop?",
                                isPresented: $showingDeleteConfirmation,
                                titleVisibility: .visible) {
                Button("Remove Shop", role: .destructive) {
                    store.deleteCustomShop(current)
                    dismiss()
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("This removes \(current.name) from the shops you added.")
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(current.name)
                .font(.title2.bold())
            if !distanceText.isEmpty {
                Text(distanceText)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !current.address.isEmpty {
                Label(current.address, systemImage: "mappin.and.ellipse")
            }
            if let phone = current.phoneNumber, !phone.isEmpty {
                Label(phone, systemImage: "phone")
            }
            if let host = websiteHost {
                Label(host, systemImage: "globe")
            }
            if store.isCheckedIn(current) {
                Label("You checked in here", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.brown)
            }
            if store.isCustomShop(current) {
                Label("Added by you", systemImage: "person.crop.circle")
                    .foregroundStyle(.brown)
            }
        }
        .font(.subheadline)
    }

    private var actions: some View {
        VStack(spacing: 12) {
            Button {
                openDirections()
            } label: {
                Label("Directions", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.brown)

            HStack(spacing: 10) {
                Button {
                    store.toggleSaved(current)
                } label: {
                    Label(store.isSaved(current) ? "Saved" : "Save",
                          systemImage: store.isSaved(current) ? "heart.fill" : "heart")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                Button {
                    store.checkIn(current)
                } label: {
                    Label(store.isCheckedIn(current) ? "Checked in" : "Check In",
                          systemImage: store.isCheckedIn(current) ? "checkmark.circle.fill" : "mappin.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(store.isCheckedIn(current))
            }

            HStack(spacing: 10) {
                if let phoneURL {
                    Button {
                        openURL(phoneURL)
                    } label: {
                        Label("Call", systemImage: "phone.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }

                if let websiteURL {
                    Link(destination: websiteURL) {
                        Label("Website", systemImage: "safari")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }

            if store.isCustomShop(current) {
                HStack(spacing: 10) {
                    Button {
                        showingEdit = true
                    } label: {
                        Label("Edit", systemImage: "pencil")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button(role: .destructive) {
                        showingDeleteConfirmation = true
                    } label: {
                        Label("Remove", systemImage: "trash")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    private func openDirections() {
        let placemark = MKPlacemark(coordinate: current.coordinate)
        let item = MKMapItem(placemark: placemark)
        item.name = current.name
        _ = item.openInMaps(launchOptions: [
            MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving
        ])
    }
}
