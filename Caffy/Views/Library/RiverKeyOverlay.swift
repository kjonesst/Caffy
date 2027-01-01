import SwiftData
import SwiftUI

/// Presents the river's genre card (`RiverKeyCard`) over the app: it slides
/// in from the left, level with the tap, and closes on any touch or scroll.
/// Lives in `ContentView`, above the floating tab bar.
///
/// Only the card itself takes touches here. The rest pass through, so a swipe
/// that closes the card scrolls the page too (see `RiverKeyTapCatcher`).
///
/// It draws no dimming of its own, because the river has to stay bright: the
/// views around the river dim themselves (see `RiverKeyDim`).
struct RiverKeyOverlay: View {
    let selectedTab: AppTab

    @Environment(RiverKeyPresenter.self) private var key
    @Environment(EraPresenter.self) private var eraPresenter
    @Environment(PermissionsManager.self) private var permissions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The card's widest, so the river still shows beside it. Grows with the
    /// text size.
    @ScaledMetric(relativeTo: .footnote) private var maxWidth = 210.0

    private static let edgeGap = 14.0
    /// Room for the sticker's hard shadow, so it slides away with the card.
    private static let shadowRoom = 4.0
    /// How long the ripple has the screen to itself before the card arrives.
    private static let rippleLead = 0.25

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                RiverKeyPlacement(
                    tapY: key.tapY.map { $0 - geometry.frame(in: .global).minY },
                    maxWidth: min(maxWidth, geometry.size.width - Self.edgeGap * 2) + Self.edgeGap + Self.shadowRoom
                ) {
                    if key.isOpen {
                        RiverKeyCard(bands: key.bands)
                            // Inside the transition, so the card slides all
                            // the way past the edge.
                            .padding(.leading, Self.edgeGap)
                            .padding(.trailing, Self.shadowRoom)
                            // Moves the card as one piece. Without it the
                            // rows appear in place before the card arrives.
                            .geometryGroup()
                            // Fades it as one picture too, so its black
                            // shadow doesn't show through on the way.
                            .compositingGroup()
                            .accessibilityAddTraits(.isModal)
                            .accessibilityAction(.escape) { key.dismiss() }
                            .transition(reduceMotion ? .opacity : .move(edge: .leading))
                    }
                }
                // Only the card takes these touches. They're on the placement
                // because the card leaves partway through a swipe. With text
                // large enough that the list scrolls, a swipe on it scrolls
                // the list instead.
                .onTapGesture { key.dismiss() }
                .gesture(DragGesture().onChanged { _ in key.dismiss() })
            }
            .animation(animation, value: key.isOpen)
        }
        // The card belongs to the Library's river, so it closes when
        // something else takes over.
        .onChange(of: selectedTab) { key.dismiss() }
        .onChange(of: eraPresenter.era?.persistentModelID) { key.dismiss() }
        .onChange(of: permissions.isMusicLocked) { key.dismiss() }
    }

    private var animation: Animation {
        guard !reduceMotion else { return .easeInOut(duration: 0.2) }
        let spring = Animation.spring(duration: 0.4, bounce: 0.15)
        return key.isOpen ? spring.delay(Self.rippleLead) : spring
    }
}

/// Places the card at the left edge, centred on the tap but never off the
/// screen or over the tab bar.
struct RiverKeyPlacement: Layout {
    /// The tap, from the top of the layout. `nil` centres the card.
    let tapY: Double?
    let maxWidth: Double

    nonisolated static let topGap = 8.0
    /// Clears the floating tab bar.
    nonisolated static let bottomGap = 78.0

    /// The card's top edge.
    nonisolated static func top(tapY: Double?, cardHeight: Double, available: Double) -> Double {
        let lowest = available - bottomGap - cardHeight
        let wanted = (tapY ?? available / 2) - cardHeight / 2
        return max(topGap, min(lowest, wanted))
    }

    nonisolated func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    nonisolated func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let room = max(0, bounds.height - Self.topGap - Self.bottomGap)
        let offer = ProposedViewSize(width: maxWidth, height: room)
        for card in subviews {
            let height = card.sizeThatFits(offer).height
            let top = Self.top(tapY: tapY, cardHeight: height, available: bounds.height)
            card.place(at: CGPoint(x: bounds.minX, y: bounds.minY + top), proposal: offer)
        }
    }
}
