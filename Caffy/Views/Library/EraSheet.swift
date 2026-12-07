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

    static let cornerRadius: CGFloat = 40
    /// Half the compact pill's height: how far it rises above the card.
    static let pillOverhang: CGFloat = 22
    /// A pull past this many points at the top of the list closes the card.
    private static let pullToClose: CGFloat = 80
    /// A drag on the top strip past this (or flung past `flingToClose`) closes it.
    private static let dragToClose: CGFloat = 120
    private static let flingToClose: CGFloat = 250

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
        .onScrollPhaseChange { old, new in
            if old == .interacting, new != .interacting, overscroll > Self.pullToClose {
                onClose()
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
                    : nil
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

/// How far an `EraSheet` is dragged down by its top strip.
@Observable
private final class SheetDrag {
    var offset: CGFloat = 0
}

/// Moves the card by the drag. Only this reads `SheetDrag.offset`, so each
/// frame of a drag updates this modifier, not the card's contents.
private struct SheetDragOffset: ViewModifier {
    let drag: SheetDrag

    func body(content: Content) -> some View {
        content.offset(y: drag.offset)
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
