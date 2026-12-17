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
    /// The content's height, so short eras get a short card.
    @State private var contentHeight: CGFloat = 420
    /// The listen bar has reached the top, so the pill is showing instead.
    @State private var isPinned = false
    /// How far the list is pulled down past its top.
    @State private var overscroll: CGFloat = 0
    /// How far the card has been dragged down by its top strip. Kept out of
    /// `body` (only `SheetDragOffset` reads it), so a drag moves the card
    /// without rebuilding its songs on every frame.
    @State private var cardDrag = SheetDrag()
    /// The list is pulled far enough past its bottom that letting go throws
    /// the card away. Only flips at the threshold, for the haptic.
    @State private var throwArmed = false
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
    /// How far a thrown card is tossed up, and how far it turns and shrinks,
    /// before it lands on the page.
    private static let tossHeight: CGFloat = 140
    private static let throwTilt: Double = 12
    private static let throwScale: CGFloat = 0.8
    /// How long a landed card sits before it fades, and how long the fade
    /// takes: it's gone as the dust clears (`DustPuff.duration`).
    private static let landedPause = 0.3
    private static var landedFade: Double { DustPuff.duration - landedPause }

    private var hasPublisher: Bool { publisher != nil }
    /// Only a list that scrolls can bring its bar up to the top.
    private var canPin: Bool { contentHeight > maxHeight }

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
        .frame(height: min(contentHeight, maxHeight))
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
            guard old == .interacting, new != .interacting else { return }
            if overscroll > Self.pullToClose {
                onClose()
            } else if cardDrag.bottomPull > Self.pullToThrow {
                throwAway()
            }
        }
        .background(era.palette.paper)
        .overlay(alignment: .top) {
            grabHandle
        }
        .overlay(alignment: .top) {
            dragStrip
        }
        .clipShape(.rect(cornerRadius: Self.cornerRadius, style: .continuous))
        // After the clip, so the pill can stand over the card's edge.
        .overlay(alignment: .top) {
            if hasPublisher {
                EraListenButton(era: era, style: .compactPill)
                    .modifier(PillPop(isPinned: isPinned))
                    .padding(.horizontal, 28)
                    .offset(y: -Self.pillOverhang)
            }
        }
        .modifier(SheetDragOffset(drag: cardDrag))
        .sensoryFeedback(.impact(weight: .light), trigger: isPinned)
        .sensoryFeedback(.impact(weight: .medium), trigger: throwArmed) { _, armed in armed }
        .onChange(of: canPin) { _, canPin in
            if !canPin { isPinned = false }
        }
    }

    private var content: some View {
        // Worked out once per build: the playlist sorts every moment.
        let songs = era.songs
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(era.whenLabel)
                        .font(Theme.handwritten(28))
                    Text(era.title)
                        .font(Theme.display(44, weight: .heavy, relativeTo: .largeTitle))
                        .tracking(-1.3)
                        .lineHeight(.multiple(factor: 0.95))
                        .accessibilityAddTraits(.isHeader)
                }
                Spacer(minLength: 0)
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(era.palette.paper)
                        .frame(width: 44, height: 44)
                        .background(era.palette.ink)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }

            Text(era.summary)
                .font(Theme.display(17))

            SongList(
                sections: SongSection.groups(of: songs)
                    + [SongSection(title: "You added in Apple Music", songs: era.appleMusicAdditions(besides: songs.map(\.song)))],
                listenButton: hasPublisher && EraPublisher.canListen(to: era, songs: songs)
                    ? AnyView(listenBar)
                    : nil,
                opensSongs: true
            )
        }
        .padding(.horizontal, 16)
        .padding(.top, 20)
        .padding(.bottom, 30)
        .foregroundStyle(era.palette.ink)
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { height in
            contentHeight = height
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

    /// Tracks the pull past the list's bottom, and arms the throw once it's
    /// far enough.
    ///
    /// The card stays put while pulled: moving, turning or scaling it shifts
    /// how much of it overlaps the home indicator, which changes the list's
    /// bottom inset mid-drag and makes the scroll view fight the finger.
    private func pullPastBottom(_ pulled: CGFloat) {
        guard !cardDrag.isThrown else { return }
        cardDrag.bottomPull = pulled
        let armed = pulled > Self.pullToThrow
        if armed != throwArmed { throwArmed = armed }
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
            .modifier(RectTuck(isPinned: isPinned))
            // Where the bar sits in the visible part of the list. It pins as
            // its top meets the card's top, and unpins once it's 2pt clear,
            // so it can't flicker while resting on the line.
            .onGeometryChange(for: CGFloat.self) { geometry in
                geometry.frame(in: .scrollView).minY
            } action: { top in
                if !isPinned, top <= 0, canPin {
                    isPinned = true
                } else if isPinned, top > 2 {
                    isPinned = false
                }
            }
    }

    /// The little bar at the top centre that shows the card can be dragged.
    /// The pinned pill sits right over it, so it fades out while pinned.
    private var grabHandle: some View {
        Capsule()
            .fill(era.palette.ink.opacity(0.3))
            .frame(width: 36, height: 5)
            .padding(.top, 7)
            .opacity(isPinned ? 0 : 1)
            .animation(.easeOut(duration: 0.15), value: isPinned)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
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
    /// When the thrown card landed, which starts its puff of dust.
    var dustStart: Date?

    /// How far the list is pulled past its bottom. Only read in callbacks.
    @ObservationIgnored var bottomPull: CGFloat = 0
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
