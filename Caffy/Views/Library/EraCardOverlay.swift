import SwiftData
import SwiftUI

/// Presents the open era's card (`EraSheet`) over the whole app: it dims
/// what's behind, slides the card up from the bottom, and closes on a tap
/// outside it. Lives in `ContentView`, above the floating tab bar.
///
/// A system sheet would clip the card's pinned listen pill, which stands
/// half above the card's top edge.
struct EraCardOverlay: View {
    @Environment(EraPresenter.self) private var presenter
    /// The overlay's height, from below the status bar to the screen's bottom.
    @State private var available: CGFloat = 800
    /// The card has been thrown off the screen, so it leaves without
    /// sliding down, and the dim fades as it flies.
    @State private var isThrowing = false

    /// The gap between the card and the screen's sides and bottom, so it
    /// floats like an iOS 26 sheet.
    private static let edgeGap: CGFloat = 8
    /// Room kept between the status bar and the pill.
    private static let topGap: CGFloat = 12

    /// The card's tallest: 620, or less where the screen is short.
    private var maxCardHeight: CGFloat {
        let room = available - Self.topGap - EraSheet.pillOverhang - Self.edgeGap
        return max(0, min(620, room))
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            if presenter.era != nil {
                Color.black.opacity(0.3)
                    .opacity(isThrowing ? 0 : 1)
                    .animation(.easeOut(duration: 0.3), value: isThrowing)
                    .ignoresSafeArea()
                    .onTapGesture { presenter.dismiss() }
                    .accessibilityHidden(true)
                    .transition(.opacity)
            }

            if let era = presenter.era {
                EraSheet(era: era, maxHeight: maxCardHeight, onClose: presenter.dismiss, onThrow: { isThrowing = true })
                    // A new era gets a fresh card, with its own scroll and pin state.
                    .id(era.persistentModelID)
                    .padding(.horizontal, Self.edgeGap)
                    .padding(.bottom, Self.edgeGap)
                    .accessibilityAddTraits(.isModal)
                    .accessibilityAction(.escape) { presenter.dismiss() }
                    // Set as the throw starts, so the card has redrawn with
                    // it before it's removed: a slide down would sweep the
                    // thrown card back across the screen.
                    .transition(isThrowing ? AnyTransition.opacity : .move(edge: .bottom))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .ignoresSafeArea(edges: .bottom)
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { height in
            available = height
        }
        .animation(.spring(duration: 0.4, bounce: 0.15), value: presenter.era?.persistentModelID)
        .onChange(of: presenter.era == nil) { _, closed in
            // The thrown card is on its way out; the next one slides up as usual.
            if closed { isThrowing = false }
        }
    }
}
