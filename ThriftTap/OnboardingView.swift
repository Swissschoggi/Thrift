import SwiftUI
import UIKit

struct OnboardingView: View {
    let onFinish: () -> Void

    @State private var page = 0

    private struct Page {
        let icon: String
        let title: String
        let body: String
    }

    private let pages: [Page] = [
        Page(icon: "binoculars.fill",
             title: "Find thrift nearby",
             body: "ThriftTap searches the map for thrift, vintage, consignment, and flea markets around you."),
        Page(icon: "tag.fill",
             title: "Make it yours",
             body: "Add shops, create your own categories, save favorites, and keep notes for next time."),
        Page(icon: "map.fill",
             title: "Plan a trip",
             body: "Pick a few stops, plan your route, and check in when you visit.")
    ]

    var body: some View {
        VStack(spacing: 24) {
            TabView(selection: $page) {
                ForEach(pages.indices, id: \.self) { index in
                    let item = pages[index]
                    VStack(spacing: 18) {
                        Image(systemName: item.icon)
                            .font(.system(size: 64))
                            .foregroundStyle(.brown)
                        Text(item.title)
                            .font(.title2.bold())
                        Text(item.body)
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                    }
                    .tag(index)
                }
            }
            .tabViewStyle(.page)
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            Button {
                if page < pages.count - 1 {
                    withAnimation { page += 1 }
                } else {
                    onFinish()
                }
            } label: {
                Text(page < pages.count - 1 ? "Continue" : "Get Started")
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(.brown, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal)
            .padding(.bottom, 24)
        }
        .background(Color(UIColor.systemBackground))
    }
}
