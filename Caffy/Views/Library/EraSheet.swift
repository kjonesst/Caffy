import SwiftUI

/// The card that rises when an era is opened, from Home or the Library.
/// `EraCardOverlay` presents it.
///
/// Its listen bar pins to the card as a compact pill once it scrolls up to
/// the top: the pill sits over the card's top edge, half outside it, which is
/// why this is a custom overlay rather than a system sheet.
struct EraSheet: View {
    let era: Era
    /// The tallest the card may be. Short eras get a shorter card.
    var maxHeight: CGFloat = 620
    var onClose: () -> Void = {}
    /// Called as the card is thrown away, before `onClose`, so the presenter
    /// can drop its slide-down exit: the card is already off the screen.
    var onThrow: () -> Void = {}

    /// `nil` in previews, which then show no listen button.
    @Environment(EraPublisher.self) private var publisher: EraPublisher?
    /// The content's height, and whether the pill is pinned. Kept out of
    /// `body` (only the modifiers at the end of this file read it), because
    /// redrawing `body` works out the whole playlist again.
    @State private var layout = SheetLayout()
    /// How far the list is pulled down past its top.
    @State private var overscroll: CGFloat = 0
    /// How far the card has been dragged down by its top strip. Kept out of
    /// `body` (only `SheetDragOffset` reads it), so a drag moves the card
    /// without rebuilding its songs on every frame.
    @State private var cardDrag = SheetDrag()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let cornerRadius: CGFloat = 40
    /// Half the compact pill's height: how far it rises above the card.
    static let pillOverhang: CGFloat = 22
    /// A pull past this many points at the top of the list closes the card.
    private static let pullToClose: CGFloat = 80
    /// A drag on the top strip past this (or flung past `flingToClose`) closes it.
    private static let dragToClose: CGFloat = 120
    private static let flingToClose: CGFloat = 250
    /// A pull past this many points at the bottom of the list throws the
    /// card away. Less than `pullToClose`: the list's rubber band is stiff.
    private static let pullToThrow: CGFloat = 70
    /// A drag past this many points at the bottom draws the arrow that hints
    /// at the throw.
    private static let pullToHint: CGFloat = 6
    /// The gap between the playlist and that arrow.
    private static let hintGap: CGFloat = 14
    /// The space under the playlist, inside the list.
    private static let bottomPadding: CGFloat = 30
    /// How far a thrown card is tossed up, and how far it turns and shrinks,
    /// before it lands on the page.
    private static let tossHeight: CGFloat = 140
    private static let throwTilt: Double = 12
    private static let throwScale: CGFloat = 0.8
    /// How long a landed card sits before it fades, and how long the fade
    /// takes: it's gone as the dust clears (`DustPuff.duration`).
    private static let landedPause = 0.3
    private static var landedFade: Double { DustPuff.duration - landedPause }
    /// How long the hint arrow takes to fade once the card has landed.
    private static let hintFade = 0.25

    private var hasPublisher: Bool { publisher != nil }

    var body: some View {
        // A sync can delete this era while it's on screen. Draw nothing for
        // the one redraw before the list drops it (see `isLive`), and close.
        if era.isLive {
            card
        } else {
            Color.clear.onAppear(perform: onClose)
        }
    }

    private var card: some View {
        ScrollView {
            content
        }
        .modifier(SheetHeight(layout: layout, maxHeight: maxHeight))
        // Always bounces, so even a short era can be pulled down to close.
        .scrollBounceBehavior(.always)
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            max(0, -(geometry.contentOffset.y + geometry.contentInsets.top))
        } action: { _, pulled in
            overscroll = pulled
        }
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            Self.bottomOverscroll(
                offsetY: geometry.contentOffset.y,
                contentHeight: geometry.contentSize.height,
                containerHeight: geometry.containerSize.height,
                insetTop: geometry.contentInsets.top,
                insetBottom: geometry.contentInsets.bottom
            )
        } action: { _, pulled in
            pullPastBottom(pulled)
        }
        .onScrollPhaseChange { old, new in
            cardDrag.isTouched = new == .interacting
            guard old == .interacting, new != .interacting else { return }
            if overscroll > Self.pullToClose {
                onClose()
            } else if cardDrag.bottomPull > Self.pullToThrow {
                throwAway()
            }
            // A thrown card keeps its arrow until it lands (`throwAway`).
            // With Reduce Motion the card only fades, so the arrow goes now.
            if !cardDrag.isThrown || reduceMotion { cardDrag.showsThrowHint = false }
        }
        .background(era.palette.paper)
        .overlay(alignment: .top) {
            GrabHandle(layout: layout, color: era.palette.ink)
        }
        .overlay(alignment: .top) {
            dragStrip
        }
        .clipShape(.rect(cornerRadius: Self.cornerRadius, style: .continuous))
        // After the clip, so the pill can stand over the card's edge.
        .overlay(alignment: .top) {
            if hasPublisher {
                EraListenButton(era: era, style: .compactPill)
                    .modifier(PinnedPill(layout: layout))
                    .padding(.horizontal, 28)
                    .offset(y: -Self.pillOverhang)
            }
        }
        .modifier(SheetDragOffset(drag: cardDrag))
        .modifier(SheetHaptics(layout: layout, drag: cardDrag))
    }

    private var content: some View {
        // Worked out once per build: the playlist sorts every moment.
        let songs = era.songs
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(era.whenLabel)
                        .font(Theme.eraDate(28))
                    Text(era.title)
                        .font(Theme.displayXL)
                        .lineHeight(.multiple(factor: 1.0))
                        .accessibilityAddTraits(.isHeader)
                }
                Spacer(minLength: 0)
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(era.palette.paper)
                        .frame(width: 44, height: 44)
                        .background(era.palette.ink, in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }

            Text(era.summary)
                .font(Theme.text(17))

            SongList(
                sections: SongSection.groups(of: songs)
                    + [SongSection(title: "You added in Apple Music", songs: era.appleMusicAdditions(besides: songs.map(\.song)))],
                listenButton: hasPublisher && EraPublisher.canListen(to: era, songs: songs)
                    ? AnyView(listenBar)
                    : nil,
                opensSongs: true,
                loadsCoversOnScroll: true
            )
        }
        .padding(.horizontal, 16)
        .padding(.top, 20)
        .padding(.bottom, Self.bottomPadding)
        // Under the playlist and moving with it. An overlay, so it doesn't
        // make the list any longer.
        .overlay(alignment: .bottom) {
            ThrowHint(drag: cardDrag, color: era.palette.ink)
                .offset(y: ThrowHintArrow.size.height + Self.hintGap - Self.bottomPadding)
        }
        .foregroundStyle(era.palette.ink)
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { height in
            layout.contentHeight = height
        }
    }

    /// How far the list is pushed up past its bottom, in points: 0 while
    /// it's anywhere within its content. A list shorter than the card
    /// counts from its top, since its top is also its bottom.
    static func bottomOverscroll(
        offsetY: CGFloat,
        contentHeight: CGFloat,
        containerHeight: CGFloat,
        insetTop: CGFloat,
        insetBottom: CGFloat
    ) -> CGFloat {
        let bottomOffset = max(-insetTop, contentHeight + insetBottom - containerHeight)
        return max(0, offsetY - bottomOffset)
    }

    /// Tracks the pull past the list's bottom: draws the hint arrow as it
    /// starts, and arms the throw once it's far enough.
    ///
    /// The card stays put while pulled: moving, turning or scaling it shifts
    /// how much of it overlaps the home indicator, which changes the list's
    /// bottom inset mid-drag and makes the scroll view fight the finger.
    private func pullPastBottom(_ pulled: CGFloat) {
        guard !cardDrag.isThrown else { return }
        cardDrag.bottomPull = pulled
        let armed = pulled > Self.pullToThrow
        if armed != cardDrag.throwArmed { cardDrag.throwArmed = armed }
        // Only under a finger: a flick that bounces off the bottom isn't a
        // pull. Once drawn it stays until the pull is all the way back, so it
        // can't flicker on the line.
        let hints = cardDrag.isTouched && pulled > (cardDrag.showsThrowHint ? 0 : Self.pullToHint)
        if hints != cardDrag.showsThrowHint { cardDrag.showsThrowHint = hints }
    }

    /// Tosses the card up the way the finger was going and lands it on the
    /// page in a puff of dust. It sits while the dust clears, fades, and
    /// closes. With Reduce Motion it just fades away in place.
    private func throwAway() {
        guard !cardDrag.isThrown else { return }
        cardDrag.isThrown = true
        onThrow()
        if reduceMotion {
            withAnimation(.easeOut(duration: 0.25)) {
                cardDrag.opacity = 0
                cardDrag.scale = 0.95
            } completion: {
                onClose()
            }
            return
        }
        // Bouncy, so it overshoots and settles like it has landed.
        withAnimation(.spring(duration: 0.5, bounce: 0.3)) {
            cardDrag.offset = -Self.tossHeight
            // Either way, so it doesn't feel canned.
            cardDrag.tilt = Self.throwTilt * (Bool.random() ? 1 : -1)
            cardDrag.scale = Self.throwScale
        } completion: {
            cardDrag.dustStart = .now
            // Gone before the card starts to fade.
            withAnimation(.easeOut(duration: Self.hintFade)) {
                cardDrag.hintOpacity = 0
            }
            withAnimation(.easeOut(duration: Self.landedFade).delay(Self.landedPause)) {
                cardDrag.opacity = 0
            } completion: {
                onClose()
            }
        }
    }

    /// The plain listen bar, which tucks away as the pill takes its place.
    private var listenBar: some View {
        EraListenButton(era: era, style: .plain)
            .modifier(TuckedBar(layout: layout))
            // Where the bar sits in the visible part of the list. It pins as
            // its top meets the card's top, and unpins once it's 2pt clear,
            // so it can't flicker while resting on the line.
            .onGeometryChange(for: CGFloat.self) { geometry in
                geometry.frame(in: .scrollView).minY
            } action: { top in
                if !layout.isPinned, top <= 0, layout.canPin(under: maxHeight) {
                    layout.isPinned = true
                } else if layout.isPinned, top > 2 {
                    layout.isPinned = false
                }
            }
    }

    /// An invisible strip along the card's top, under the grab handle, that
    /// drags the card down to close it. It stops short of the close button.
    private var dragStrip: some View {
        Color.clear
            .frame(height: 24)
            .contentShape(.rect)
            .padding(.trailing, 72)
            .gesture(
                DragGesture()
                    .onChanged { drag in
                        let down = drag.translation.height
                        // Follows a pull down; resists a push up.
                        cardDrag.offset = down > 0 ? down : -sqrt(-down) * 2
                    }
                    .onEnded { drag in
                        if drag.translation.height > Self.dragToClose
                            || drag.predictedEndTranslation.height > Self.flingToClose {
                            onClose()
                        } else {
                            withAnimation(.spring(duration: 0.35, bounce: 0.2)) {
                                cardDrag.offset = 0
                            }
                        }
                    }
            )
            .accessibilityHidden(true)
    }
}

/// Where an `EraSheet` has been moved to: dragged down by its top strip, or
/// thrown away and landed.
@Observable
private final class SheetDrag {
    var offset: CGFloat = 0
    /// Degrees, clockwise.
    var tilt: Double = 0
    var scale: CGFloat = 1
    var opacity: Double = 1
    /// The card has been thrown away, and is landing or fading.
    var isThrown = false
    /// The list is pulled far enough past its bottom that letting go throws
    /// the card away. Only flips at the threshold, for the haptic.
    var throwArmed = false
    /// The list is being pulled past its bottom, so the arrow that hints at
    /// the throw is drawn. Only flips as a pull starts and ends.
    var showsThrowHint = false
    /// Fades the arrow out once a thrown card has landed.
    var hintOpacity: Double = 1
    /// When the thrown card landed, which starts its puff of dust.
    var dustStart: Date?

    /// How far the list is pulled past its bottom. Only read in callbacks.
    @ObservationIgnored var bottomPull: CGFloat = 0
    /// A finger is dragging the list. Only read in callbacks.
    @ObservationIgnored var isTouched = false
}

/// An `EraSheet`'s size and pin state, which change as it opens and scrolls.
/// Each modifier below reads only what it draws, so a change updates that
/// modifier rather than the card and its playlist.
@Observable
private final class SheetLayout {
    /// The content's height, so short eras get a short card.
    var contentHeight: CGFloat = 420
    /// The listen bar has reached the top, so the pill is showing instead.
    var isPinned = false

    /// Only a list that scrolls can bring its bar up to the top.
    func canPin(under maxHeight: CGFloat) -> Bool { contentHeight > maxHeight }
}

/// Makes the card as tall as its content, up to `maxHeight`.
private struct SheetHeight: ViewModifier {
    let layout: SheetLayout
    let maxHeight: CGFloat

    func body(content: Content) -> some View {
        content
            .frame(height: min(layout.contentHeight, maxHeight))
            .onChange(of: layout.canPin(under: maxHeight)) { _, canPin in
                if !canPin { layout.isPinned = false }
            }
    }
}

/// Pops the compact pill up while pinned.
private struct PinnedPill: ViewModifier {
    let layout: SheetLayout

    func body(content: Content) -> some View {
        content.modifier(PillPop(isPinned: layout.isPinned))
    }
}

/// Tucks the plain listen bar away while pinned.
private struct TuckedBar: ViewModifier {
    let layout: SheetLayout

    func body(content: Content) -> some View {
        content.modifier(RectTuck(isPinned: layout.isPinned))
    }
}

/// A tap as the pill pins or unpins, and a firmer one as letting go would
/// throw the card away.
private struct SheetHaptics: ViewModifier {
    let layout: SheetLayout
    let drag: SheetDrag

    func body(content: Content) -> some View {
        content
            .sensoryFeedback(.impact(weight: .light), trigger: layout.isPinned)
            .sensoryFeedback(.impact(weight: .medium), trigger: drag.throwArmed) { _, armed in armed }
    }
}

/// Draws the arrow under the playlist while it's pulled past its bottom. Only
/// this reads `showsThrowHint`, so the playlist isn't worked out again.
///
/// The list springs back as the card is thrown, which leaves less room under
/// the playlist, so the arrow shrinks up into it rather than being cut off by
/// the card's edge.
private struct ThrowHint: View {
    let drag: SheetDrag
    let color: Color

    private static let tuckedScale: CGFloat = 0.6
    private static let tuckedRise: CGFloat = 8

    var body: some View {
        ThrowHintArrow(isDrawn: drag.showsThrowHint, color: color)
            .scaleEffect(drag.isThrown ? Self.tuckedScale : 1, anchor: .top)
            .offset(y: drag.isThrown ? -Self.tuckedRise : 0)
            .animation(.easeOut(duration: 0.15), value: drag.isThrown)
            .opacity(drag.hintOpacity)
    }
}

/// The little bar at the top centre that shows the card can be dragged.
/// The pinned pill sits right over it, so it fades out while pinned.
private struct GrabHandle: View {
    let layout: SheetLayout
    let color: Color

    var body: some View {
        Capsule()
            .fill(color.opacity(0.3))
            .frame(width: 36, height: 5)
            .padding(.top, 7)
            .opacity(layout.isPinned ? 0 : 1)
            .animation(.easeOut(duration: 0.15), value: layout.isPinned)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Moves the card by the drag. Only this reads `SheetDrag`, so each frame of
/// a drag or pull updates this modifier, not the card's contents.
private struct SheetDragOffset: ViewModifier {
    let drag: SheetDrag

    func body(content: Content) -> some View {
        content
            // Before the dust, so the card can fade while its dust lingers.
            .opacity(drag.opacity)
            // Behind the card, so the puffs spill out from under its edges.
            // Turns and scales with it.
            .background {
                DustPuff(start: drag.dustStart)
            }
            .scaleEffect(drag.scale)
            .rotationEffect(.degrees(drag.tilt))
            .offset(y: drag.offset)
            .allowsHitTesting(!drag.isThrown)
    }
}

extension SongSection {
    /// An era's playlist split by where each song came from, in playlist
    /// order. Empty groups are dropped by `SongList`.
    static func groups(of songs: [EraSong]) -> [SongSection] {
        SongEvidence.allCases.map { evidence in
            SongSection(title: evidence.groupTitle, songs: songs.filter { $0.evidence == evidence }.map(\.song))
        }
    }
}

extension SongEvidence {
    /// The label above this group of songs in an era's sheet.
    var groupTitle: String {
        switch self {
        case .nearPlay: "Playing at these moments"
        case .libraryAdded: "Added to your library around this time"
        case .loosePlay: "Also that day"
        }
    }
}
