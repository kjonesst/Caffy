import Observation
import SwiftUI

/// The open genre card, which says which genre each of the river's colours
/// is. Shared from `ContentView`, so the card can sit above the tab bar.
@Observable
final class RiverKeyPresenter {
    /// The river's bands while the card is open, biggest first with "Other"
    /// last. Empty while it's closed.
    private(set) var bands: [GenreRiver.Band] = []
    /// How far down the screen the river was tapped. `nil` puts the card in
    /// the middle, for VoiceOver.
    private(set) var tapY: Double?

    /// Kept apart from `bands`, so views that only dim aren't redrawn when a
    /// sync changes the genres.
    private(set) var isOpen = false

    func open(_ bands: [GenreRiver.Band], tapY: Double?) {
        guard !bands.isEmpty else { return }
        self.bands = bands
        self.tapY = tapY
        isOpen = true
    }

    /// Keeps an open card in step with the river when a sync changes it.
    func update(_ bands: [GenreRiver.Band]) {
        guard isOpen else { return }
        if bands.isEmpty {
            dismiss()
        } else {
            self.bands = bands
        }
    }

    func dismiss() {
        // Checked first, as this is called whenever the river goes away.
        guard isOpen else { return }
        isOpen = false
    }
}

// MARK: - Dimming

/// A light black wash while the genre card is open. Put over everything but
/// the river, which stays bright so its colours match the card's.
struct RiverKeyDim: View {
    /// `nil` in previews.
    @Environment(RiverKeyPresenter.self) private var key: RiverKeyPresenter?

    fileprivate static let strength = 0.15
    fileprivate static let animation = Animation.easeOut(duration: 0.3)

    var body: some View {
        let isOpen = key?.isOpen ?? false
        Color.black
            .opacity(isOpen ? Self.strength : 0)
            .animation(Self.animation, value: isOpen)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The same wash for views that aren't plain rectangles: it darkens only what
/// they draw.
private struct DimmedByRiverKey: ViewModifier {
    @Environment(RiverKeyPresenter.self) private var key: RiverKeyPresenter?

    func body(content: Content) -> some View {
        let isOpen = key?.isOpen ?? false
        content
            .colorMultiply(Color(white: isOpen ? 1 - RiverKeyDim.strength : 1))
            .animation(RiverKeyDim.animation, value: isOpen)
    }
}

// MARK: - Closing

/// Covers a scrolling page while the genre card is open, so a tap closes the
/// card rather than opening whatever is under it. It goes inside the scroll
/// view, so a swipe still scrolls the page (see `closesRiverKeyOnScroll()`).
///
/// Always there, and only takes touches while the card is open. When it was
/// removed instead, a swipe that closed the card left it catching the next
/// tap, so the river seemed not to respond.
struct RiverKeyTapCatcher: View {
    /// `nil` in previews.
    @Environment(RiverKeyPresenter.self) private var key: RiverKeyPresenter?

    var body: some View {
        Color.clear
            .contentShape(.rect)
            .onTapGesture { key?.dismiss() }
            .allowsHitTesting(key?.isOpen ?? false)
            .accessibilityHidden(true)
    }
}

/// Closes the genre card as soon as the scroll view is touched or scrolled.
private struct ClosesRiverKeyOnScroll: ViewModifier {
    @Environment(RiverKeyPresenter.self) private var key: RiverKeyPresenter?

    func body(content: Content) -> some View {
        content.onScrollPhaseChange { _, phase in
            switch phase {
            // `animating` is a tap on the status bar, which scrolls to the top.
            case .tracking, .interacting, .animating: key?.dismiss()
            // Slowing to a stop is the end of an earlier scroll.
            case .idle, .decelerating: break
            @unknown default: break
            }
        }
    }
}

/// The dimming, plus letting touches through to the page while the card is
/// open, for controls that float above it. The page then closes the card.
private struct ControlUnderRiverKey: ViewModifier {
    @Environment(RiverKeyPresenter.self) private var key: RiverKeyPresenter?

    func body(content: Content) -> some View {
        content
            .dimmedByRiverKey()
            .allowsHitTesting(!(key?.isOpen ?? false))
    }
}

extension View {
    /// Darkens the view a little while the river's genre card is open.
    func dimmedByRiverKey() -> some View {
        modifier(DimmedByRiverKey())
    }

    /// Closes the river's genre card when this scroll view is scrolled.
    func closesRiverKeyOnScroll() -> some View {
        modifier(ClosesRiverKeyOnScroll())
    }

    /// For the floating controls: darkens them while the river's genre card is
    /// open, and makes the first touch close it instead of pressing them.
    func controlUnderRiverKey() -> some View {
        modifier(ControlUnderRiverKey())
    }
}
