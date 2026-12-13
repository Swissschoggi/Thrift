import SwiftUI

enum AddTarget {
    case shop
    case event
}

struct AddChooserView: View {
    let onSelect: (AddTarget) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                TTBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        header

                        choiceCard(
                            target: .shop,
                            icon: "bag.fill",
                            title: "A Shop",
                            subtitle: "A thrift store, flea market or charity shop that stays on the map.",
                            tag: "Stays on the map",
                            tagIcon: "mappin.and.ellipse"
                        )

                        choiceCard(
                            target: .event,
                            icon: "calendar.badge.plus",
                            title: "A Pop-up",
                            subtitle: "A sale, market or one-day event that disappears when it ends.",
                            tag: "Temporary",
                            tagIcon: "clock"
                        )

                        Text("Pop-ups disappear automatically after their end time.")
                            .font(.caption)
                            .foregroundStyle(TTTheme.subtleInk)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.top, 2)
                    }
                    .padding(20)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(TTTheme.accent)
                }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("ADD TO THE MAP")
                .font(.caption.weight(.bold))
                .tracking(1.8)
                .foregroundStyle(TTTheme.accent)

            Text("What are you adding?")
                .font(.system(.title2, design: .rounded).weight(.bold))
                .foregroundStyle(TTTheme.ink)

            Text("Choose one and we'll show the right form.")
                .font(.subheadline)
                .foregroundStyle(TTTheme.subtleInk)
        }
        .padding(.top, 6)
    }

    private func choiceCard(target: AddTarget,
                            icon: String,
                            title: String,
                            subtitle: String,
                            tag: String,
                            tagIcon: String) -> some View {
        Button {
            Haptics.tap()
            onSelect(target)
            dismiss()
        } label: {
            HStack(alignment: .top, spacing: 14) {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(colors: [TTTheme.accent, TTTheme.accentDeep],
                                       startPoint: .topLeading,
                                       endPoint: .bottomTrailing)
                    )
                    .frame(width: 54, height: 54)
                    .overlay(
                        Image(systemName: icon)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.white)
                    )
                    .shadow(color: TTTheme.accent.opacity(0.3), radius: 10, x: 0, y: 5)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(title)
                            .font(.headline)
                            .foregroundStyle(TTTheme.ink)

                        Label(tag, systemImage: tagIcon)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(TTTheme.accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(TTTheme.accentSoft, in: Capsule(style: .continuous))
                    }

                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(TTTheme.subtleInk)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                }

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(TTTheme.subtleInk)
                    .padding(.top, 4)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(TTTheme.paper, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(TTTheme.stroke, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.07), radius: 16, x: 0, y: 9)
        }
        .buttonStyle(TTPressableStyle(scale: 0.98))
        .accessibilityLabel("\(title). \(subtitle)")
    }
}
