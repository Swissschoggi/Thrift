import SwiftUI
import UIKit

enum TTTheme {
    static let accent = Color("AccentBrown")
    static let accentDeep = Color(red: 0.42, green: 0.24, blue: 0.14)
    static let accentSoft = Color("AccentBrown").opacity(0.14)

    static let canvas = adaptive(
        light: UIColor(red: 0.98, green: 0.96, blue: 0.92, alpha: 1),
        dark: UIColor(red: 0.09, green: 0.075, blue: 0.06, alpha: 1)
    )
    static let paper = adaptive(
        light: UIColor(red: 1.0, green: 0.99, blue: 0.97, alpha: 1),
        dark: UIColor(red: 0.15, green: 0.12, blue: 0.10, alpha: 1)
    )
    static let ink = adaptive(
        light: UIColor(red: 0.22, green: 0.16, blue: 0.12, alpha: 1),
        dark: UIColor(red: 0.96, green: 0.93, blue: 0.88, alpha: 1)
    )
    static let subtleInk = adaptive(
        light: UIColor(red: 0.42, green: 0.35, blue: 0.29, alpha: 1),
        dark: UIColor(red: 0.72, green: 0.66, blue: 0.60, alpha: 1)
    )
    static let stroke = adaptive(
        light: UIColor(red: 0.82, green: 0.76, blue: 0.67, alpha: 0.65),
        dark: UIColor.white.withAlphaComponent(0.12)
    )

    private static func adaptive(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }
}

struct TTBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [TTTheme.canvas, TTTheme.canvas, TTTheme.accent.opacity(0.08)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [TTTheme.accent.opacity(0.16), .clear],
                center: .topTrailing,
                startRadius: 10,
                endRadius: 520
            )
        }
        .ignoresSafeArea()
    }
}

struct TTCard<Content: View>: View {
    var padding: CGFloat
    var cornerRadius: CGFloat
    let content: Content

    init(padding: CGFloat = 16,
         cornerRadius: CGFloat = 20,
         @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.cornerRadius = cornerRadius
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .background(TTTheme.paper, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(TTTheme.stroke, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.07), radius: 16, x: 0, y: 9)
    }
}

struct TTPressableStyle: ButtonStyle {
    var scale: CGFloat = 0.96

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.86 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.65), value: configuration.isPressed)
    }
}

struct TTPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(
                LinearGradient(colors: [TTTheme.accent, TTTheme.accentDeep],
                               startPoint: .topLeading,
                               endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .shadow(color: TTTheme.accent.opacity(0.32), radius: 14, x: 0, y: 7)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

struct TTSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(TTTheme.ink)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(TTTheme.paper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(TTTheme.stroke, lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

struct TTPill: View {
    let title: String
    var systemImage: String?
    var isSelected: Bool
    var action: () -> Void

    init(_ title: String,
         systemImage: String? = nil,
         isSelected: Bool = false,
         action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.isSelected = isSelected
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.caption.weight(.semibold))
                }
                Text(title)
            }
            .font(.subheadline.weight(isSelected ? .semibold : .regular))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .foregroundStyle(isSelected ? Color.white : TTTheme.ink)
            .background {
                Capsule(style: .continuous)
                    .fill(isSelected ? AnyShapeStyle(TTTheme.accent) : AnyShapeStyle(TTTheme.paper))
            }
            .overlay {
                Capsule(style: .continuous)
                    .strokeBorder(isSelected ? Color.clear : TTTheme.stroke, lineWidth: 1)
            }
            .shadow(color: isSelected ? TTTheme.accent.opacity(0.25) : .clear, radius: 8, y: 4)
        }
        .buttonStyle(TTPressableStyle(scale: 0.94))
        .animation(.spring(response: 0.32, dampingFraction: 0.72), value: isSelected)
    }
}

struct TTSegmentedControl<Item: Hashable>: View {
    let items: [Item]
    @Binding var selection: Item
    let title: (Item) -> String
    @Namespace private var namespace

    init(items: [Item],
         selection: Binding<Item>,
         title: @escaping (Item) -> String) {
        self.items = items
        self._selection = selection
        self.title = title
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(items, id: \.self) { item in
                Button {
                    Haptics.tap()
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) {
                        selection = item
                    }
                } label: {
                    Text(title(item))
                        .font(.caption.weight(selection == item ? .semibold : .regular))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                        .foregroundStyle(selection == item ? Color.white : TTTheme.ink)
                        .background {
                            if selection == item {
                                Capsule(style: .continuous)
                                    .fill(TTTheme.accent)
                                    .matchedGeometryEffect(id: "segment", in: namespace)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(TTTheme.paper, in: Capsule(style: .continuous))
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(TTTheme.stroke, lineWidth: 1)
        )
    }
}

struct TTSectionHeader: View {
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(.caption.weight(.bold))
                .tracking(1.8)
                .foregroundStyle(TTTheme.accent)
            if let subtitle {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(TTTheme.subtleInk)
            }
        }
    }
}

struct TTConfidenceBar: View {
    let value: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(TTTheme.accentSoft)
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(colors: [TTTheme.accent, TTTheme.accentDeep],
                                       startPoint: .leading,
                                       endPoint: .trailing)
                    )
                    .frame(width: max(6, proxy.size.width * min(max(value, 0), 1)))
            }
        }
        .frame(height: 7)
        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: value)
    }
}

struct TTStarRating: View {
    @Binding var rating: Int

    var body: some View {
        HStack(spacing: 8) {
            ForEach(1...5, id: \.self) { value in
                Button {
                    Haptics.tap()
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.6)) {
                        rating = rating == value ? 0 : value
                    }
                } label: {
                    Image(systemName: value <= rating ? "star.fill" : "star")
                        .font(.title2)
                        .foregroundStyle(value <= rating ? TTTheme.accent : TTTheme.subtleInk.opacity(0.35))
                        .scaleEffect(value <= rating ? 1.08 : 1)
                }
                .buttonStyle(TTPressableStyle(scale: 0.82))
                .accessibilityLabel("\(value) star\(value == 1 ? "" : "s")")
            }
        }
    }
}

struct TTToggleRow: View {
    let title: String
    let systemImage: String
    @Binding var isOn: Bool

    var body: some View {
        Button {
            Haptics.tap()
            withAnimation(.spring(response: 0.35, dampingFraction: 0.72)) {
                isOn.toggle()
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .foregroundStyle(TTTheme.accent)
                    .frame(width: 22)
                Text(title)
                    .foregroundStyle(TTTheme.ink)
                Spacer()
                ZStack(alignment: isOn ? .trailing : .leading) {
                    Capsule(style: .continuous)
                        .fill(isOn ? TTTheme.accent : TTTheme.stroke)
                        .frame(width: 48, height: 28)
                    Circle()
                        .fill(.white)
                        .frame(width: 22, height: 22)
                        .padding(3)
                        .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                }
            }
            .padding(.vertical, 7)
        }
        .buttonStyle(TTPressableStyle(scale: 0.98))
    }
}

struct TTEmptyState<Actions: View>: View {
    let icon: String
    let title: String
    let message: String
    let actions: Actions

    init(icon: String,
         title: String,
         message: String,
         @ViewBuilder actions: () -> Actions) {
        self.icon = icon
        self.title = title
        self.message = message
        self.actions = actions()
    }

    var body: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(TTTheme.accentSoft)
                    .frame(width: 92, height: 92)
                Image(systemName: icon)
                    .font(.system(size: 36, weight: .semibold))
                    .foregroundStyle(TTTheme.accent)
            }

            Text(title)
                .font(.title3.bold())
                .foregroundStyle(TTTheme.ink)
                .multilineTextAlignment(.center)

            Text(message)
                .font(.subheadline)
                .foregroundStyle(TTTheme.subtleInk)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)

            actions
        }
        .frame(maxWidth: .infinity)
        .padding(28)
        .background(TTTheme.paper, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(TTTheme.stroke, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.06), radius: 18, y: 10)
        .padding(.horizontal, 18)
    }
}

extension TTEmptyState where Actions == EmptyView {
    init(icon: String, title: String, message: String) {
        self.init(icon: icon, title: title, message: message) { EmptyView() }
    }
}

struct TTFlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize,
                      subviews: Subviews,
                      cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 320
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + spacing + size.width > maxWidth {
                x = 0
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            x += (x > 0 ? spacing : 0) + size.width
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect,
                       proposal: ProposedViewSize,
                       subviews: Subviews,
                       cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y),
                          anchor: .topLeading,
                          proposal: ProposedViewSize(width: size.width, height: size.height))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

enum TTAppTab: String, CaseIterable, Identifiable {
    case discover
    case map
    case lists
    case trips
    case passport

    var id: String { rawValue }

    var title: String {
        switch self {
        case .discover: return "Discover"
        case .map: return "Map"
        case .lists: return "Lists"
        case .trips: return "Trips"
        case .passport: return "You"
        }
    }

    var icon: String {
        switch self {
        case .discover: return "square.grid.2x2"
        case .map: return "map"
        case .lists: return "list.bullet.rectangle"
        case .trips: return "suitcase"
        case .passport: return "person.crop.circle"
        }
    }

    var selectedIcon: String {
        switch self {
        case .discover: return "square.grid.2x2.fill"
        case .map: return "map.fill"
        case .lists: return "list.bullet.rectangle.fill"
        case .trips: return "suitcase.fill"
        case .passport: return "person.crop.circle.fill"
        }
    }
}

struct TTTabBar: View {
    @Binding var selection: TTAppTab
    @Namespace private var namespace

    init(selection: Binding<TTAppTab>) {
        self._selection = selection
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(TTAppTab.allCases) { tab in
                Button {
                    guard selection != tab else { return }
                    Haptics.tap()
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.72)) {
                        selection = tab
                    }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: selection == tab ? tab.selectedIcon : tab.icon)
                            .font(.system(size: 18, weight: .semibold))
                        Text(tab.title)
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .foregroundStyle(selection == tab ? TTTheme.accent : TTTheme.subtleInk)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background {
                        if selection == tab {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(TTTheme.accentSoft)
                                .matchedGeometryEffect(id: "tabSelection", in: namespace)
                        }
                    }
                }
                .buttonStyle(TTPressableStyle(scale: 0.92))
                .accessibilityLabel(Text(tab.title))
                .accessibilityAddTraits(selection == tab ? .isSelected : [])
            }
        }
        .padding(6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(TTTheme.stroke, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.14), radius: 20, x: 0, y: 8)
        .padding(.horizontal, 18)
        .padding(.bottom, 6)
    }
}

struct TTLoadingView: View {
    let message: String
    @State private var spinning = false

    init(message: String) {
        self.message = message
    }

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .stroke(TTTheme.accentSoft, lineWidth: 5)
                    .frame(width: 46, height: 46)
                Circle()
                    .trim(from: 0, to: 0.3)
                    .stroke(TTTheme.accent,
                            style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .frame(width: 46, height: 46)
                    .rotationEffect(.degrees(spinning ? 360 : 0))
            }
            Text(message)
                .font(.subheadline)
                .foregroundStyle(TTTheme.subtleInk)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) {
                spinning = true
            }
        }
    }
}

struct TTSearchField: View {
    let placeholder: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(TTTheme.accent)
            TextField(placeholder, text: $text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .foregroundStyle(TTTheme.ink)
            if !text.isEmpty {
                Button {
                    Haptics.tap()
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(TTTheme.subtleInk)
                }
                .buttonStyle(TTPressableStyle(scale: 0.85))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(TTTheme.paper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(TTTheme.stroke, lineWidth: 1)
        )
    }
}
