import SwiftUI

/// The app's two sections.
enum AppTab: CaseIterable, Identifiable {
    case home
    case library

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .home: "Home"
        case .library: "Library"
        }
    }

    var icon: some View {
        // Drawn from the design rather than SF Symbols.
        Canvas { context, size in
            let scale = size.width / 24
            context.scaleBy(x: scale, y: scale)
            context.stroke(iconPath, with: .foreground, lineWidth: 2)
        }
        .frame(width: 18, height: 18)
        .accessibilityHidden(true)
    }

    private var iconPath: Path {
        var path = Path()
        switch self {
        case .home:
            path.addRect(CGRect(x: 3, y: 3, width: 8, height: 10))
            path.addRect(CGRect(x: 13, y: 3, width: 8, height: 6))
            path.addRect(CGRect(x: 3, y: 15, width: 8, height: 6))
            path.addRect(CGRect(x: 13, y: 11, width: 8, height: 10))
        case .library:
            // Two wavy streams, echoing the genre river.
            for x in [8.0, 16.0] {
                path.move(to: CGPoint(x: x, y: 2))
                path.addCurve(to: CGPoint(x: x + 2, y: 14), control1: CGPoint(x: x + 8, y: 7), control2: CGPoint(x: x - 3, y: 10))
                path.addCurve(to: CGPoint(x: x + 3, y: 22), control1: CGPoint(x: x + 5, y: 16), control2: CGPoint(x: x, y: 20))
            }
        }
        return path
    }
}

/// The floating sticker pill that switches between Home and Library. The
/// teal selector glides to the chosen tab with a small bounce; with Reduce
/// Motion it fades across instead.
struct FloatingTabBar: View {
    @Binding var selection: AppTab

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Lets the one teal selector move between the tabs.
    @Namespace private var selector

    private static let slide = Animation.spring(duration: 0.35, bounce: 0.2)
    private static let fade = Animation.easeInOut(duration: 0.15)

    var body: some View {
        HStack(spacing: 4) {
            ForEach(AppTab.allCases) { tab in
                Button {
                    selection = tab
                } label: {
                    HStack(spacing: 7) {
                        tab.icon
                        Text(tab.title)
                            .font(Theme.text(15, weight: .semibold))
                    }
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 20)
                    .frame(minHeight: 48)
                    // Marks where the selector goes for this tab.
                    .matchedGeometryEffect(id: tab, in: selector)
                    // With Reduce Motion each tab shows its own pill, which
                    // fades in and out instead of travelling.
                    .background {
                        if reduceMotion, tab == selection {
                            selectorPill
                        }
                    }
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(tab == selection ? .isSelected : [])
            }
        }
        // One selector behind both tabs, so it never crosses over a label
        // and stays solid as it moves. It takes the selected tab's frame.
        .background {
            if !reduceMotion {
                selectorPill
                    .matchedGeometryEffect(id: selection, in: selector, isSource: false)
            }
        }
        // Every change of tab animates here, tapped or not (Rediscover
        // switches to Home on its own).
        .animation(reduceMotion ? Self.fade : Self.slide, value: selection)
        .sensoryFeedback(.selection, trigger: selection)
        .padding(5)
        .sticker(Theme.card, radius: 29)
    }

    /// The selected tab is sleeve teal, outlined like the icon.
    private var selectorPill: some View {
        Capsule()
            .fill(Theme.sleeveTeal)
            .overlay { Capsule().strokeBorder(Theme.line, lineWidth: Theme.Stroke.thin) }
    }
}

#Preview("Tab bar") {
    @Previewable @State var selection = AppTab.home
    FloatingTabBar(selection: $selection)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.paper)
}
