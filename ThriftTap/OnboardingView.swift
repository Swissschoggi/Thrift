import SwiftUI
import UIKit

struct OnboardingView: View {
    let onFinish: () -> Void

    @State private var page = 0

    private struct Point {
        let icon: String
        let text: String
    }

    private struct Page {
        let icon: String
        let title: String
        let body: String
        let points: [Point]
    }

    private let pages: [Page] = [
        Page(icon: "binoculars.fill",
             title: "Find thrift anywhere",
             body: "Search around you or drop a pin in any city. Thrift pulls thrift stores, vintage shops, consignment and flea markets from OpenStreetMap, then layers in what people report.",
             points: [
                Point(icon: "sparkles", text: "Community ratings, price ranges and amenities"),
                Point(icon: "line.3.horizontal.decrease.circle", text: "Filter by category, open now, saved, visited or trip"),
                Point(icon: "mappin.and.ellipse", text: "Search a different area without moving"),
                Point(icon: "calendar", text: "Temporary pop-ups and sales near you")
             ]),

        Page(icon: "tag.fill",
             title: "Know before you go",
             body: "Every shop page combines map details with reports from people who were actually there.",
             points: [
                Point(icon: "star.fill", text: "Ratings, categories, amenities and price tiers"),
                Point(icon: "clock", text: "Opening hours and special dates"),
                Point(icon: "text.bubble", text: "Photos, captions, likes and comments"),
                Point(icon: "exclamationmark.bubble", text: "Report outdated info so the next person isn't misled")
             ]),

        Page(icon: "heart.fill",
             title: "Save and check in",
             body: "Keep a shortlist for your next outing and a record of the shops you actually visited.",
             points: [
                Point(icon: "heart", text: "Save shops to your favourites"),
                Point(icon: "mappin.circle", text: "Check in when you arrive and add a note"),
                Point(icon: "clock.arrow.circlepath", text: "Revisit your saved shops and visit history")
             ]),

        Page(icon: "list.bullet.rectangle",
             title: "Lists, wishlist and prices",
             body: "Track what you're hunting for, what you need to buy, and what things cost in the wild.",
             points: [
                Point(icon: "sparkles", text: "Wishlist with quantities and estimated prices"),
                Point(icon: "checklist", text: "A shopping list you can tick off inside a shop"),
                Point(icon: "dollarsign.circle", text: "Price tracker so you know a good deal"),
                Point(icon: "chart.pie", text: "A spend summary for the month")
             ]),

        Page(icon: "square.grid.2x2.fill",
             title: "Boards and Pinterest",
             body: "Collect finds into boards for a room, an outfit or a specific hunt. Publish only the photos you choose.",
             points: [
                Point(icon: "rectangle.stack", text: "Group finds into boards"),
                Point(icon: "camera", text: "Add photos to shops and boards"),
                Point(icon: "pin", text: "Publish board photos to your own Pinterest")
             ]),

        Page(icon: "map.fill",
             title: "Plan the whole trip",
             body: "Turn a free afternoon into a route. Choose what matters and Thrift builds a sensible order of stops.",
             points: [
                Point(icon: "slider.horizontal.3", text: "Pick categories, budget, amenities and stop count"),
                Point(icon: "arrow.triangle.swap", text: "Generate an efficient route in your search area"),
                Point(icon: "map", text: "Open it in Maps, then check in along the way")
             ]),

        Page(icon: "rosette",
             title: "Your thrifting passport",
             body: "Every save, visit and find builds a record of your hunting.",
             points: [
                Point(icon: "chart.bar", text: "Stats, levels and achievements"),
                Point(icon: "clock", text: "An activity history you can look back on"),
                Point(icon: "person.2", text: "Follow friends and compare on the leaderboard"),
                Point(icon: "mappin.and.ellipse", text: "Shops you've contributed")
             ]),

        Page(icon: "square.and.arrow.down",
             title: "Bring your data with you",
             body: "Thrift fits around what you already use. An account is only needed to add shops, photos and community reports.",
             points: [
                Point(icon: "map", text: "Import a Google Maps list by link or share sheet"),
                Point(icon: "icloud", text: "Sync shops, lists and boards with an account"),
                Point(icon: "square.and.arrow.up", text: "Export a backup and import it on another device"),
                Point(icon: "hand.raised", text: "Location is used on-device; your data is yours to take")
             ])
    ]

    var body: some View {
        VStack(spacing: 0) {
            header

            TabView(selection: $page) {
                ForEach(pages.indices, id: \.self) { index in
                    pageView(pages[index])
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            footer
        }
        .background(TTBackground())
    }

    private var header: some View {
        HStack {
            Button {
                Haptics.tap()
                withAnimation(.spring(response: 0.4, dampingFraction: 0.82)) {
                    page = max(page - 1, 0)
                }
            } label: {
                Label("Back", systemImage: "chevron.left")
                    .labelStyle(.titleAndIcon)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(TTTheme.subtleInk)
            .opacity(page > 0 ? 1 : 0)
            .disabled(page == 0)
            .accessibilityHidden(page == 0)

            Spacer()

            Button("Skip") {
                Haptics.tap()
                onFinish()
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(TTTheme.subtleInk)
            .accessibilityLabel("Skip onboarding")
        }
        .padding(.horizontal)
        .padding(.top, 12)
        .padding(.bottom, 4)
    }

    private func pageView(_ item: Page) -> some View {
        ScrollView {
            VStack(spacing: 22) {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [TTTheme.accent.opacity(0.24), TTTheme.accent.opacity(0.04)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 116, height: 116)
                    Circle()
                        .strokeBorder(TTTheme.accent.opacity(0.22), lineWidth: 1)
                        .frame(width: 116, height: 116)
                    Image(systemName: item.icon)
                        .font(.system(size: 46, weight: .semibold))
                        .foregroundStyle(TTTheme.accent)
                        .accessibilityHidden(true)
                }
                .padding(.top, 12)

                VStack(spacing: 10) {
                    Text(item.title)
                        .font(.title.bold())
                        .foregroundStyle(TTTheme.ink)
                        .multilineTextAlignment(.center)
                    Text(item.body)
                        .font(.callout)
                        .foregroundStyle(TTTheme.subtleInk)
                        .multilineTextAlignment(.center)
                }

                VStack(spacing: 10) {
                    ForEach(item.points, id: \.text) { point in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: point.icon)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(TTTheme.accent)
                                .frame(width: 24)
                                .accessibilityHidden(true)
                            Text(point.text)
                                .font(.subheadline)
                                .foregroundStyle(TTTheme.ink)
                            Spacer(minLength: 0)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(TTTheme.paper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(TTTheme.stroke, lineWidth: 1)
                        )
                    }
                }
                .padding(.top, 2)
            }
            .frame(maxWidth: 560)
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity)
        }
        .accessibilityElement(children: .contain)
    }

    private var footer: some View {
        VStack(spacing: 16) {
            HStack(spacing: 7) {
                ForEach(pages.indices, id: \.self) { index in
                    Capsule(style: .continuous)
                        .fill(index == page ? TTTheme.accent : TTTheme.stroke)
                        .frame(width: index == page ? 22 : 7, height: 7)
                }
            }
            .animation(.spring(response: 0.38, dampingFraction: 0.8), value: page)
            .accessibilityElement()
            .accessibilityLabel("Page \(page + 1) of \(pages.count)")

            Button {
                if page < pages.count - 1 {
                    Haptics.tap()
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) {
                        page += 1
                    }
                } else {
                    Haptics.success()
                    onFinish()
                }
            } label: {
                Text(page < pages.count - 1 ? "Continue" : "Get Started")
            }
            .buttonStyle(TTPrimaryButtonStyle())
        }
        .padding(.horizontal)
        .padding(.top, 8)
        .padding(.bottom, 24)
    }
}
