import SwiftUI

/// A labelled group of songs in a `SongList`.
struct SongSection: Identifiable {
    /// Shown above the songs, as Apple Music labels its sections. `nil` shows
    /// no label.
    let title: String?
    let songs: [Song]

    var id: String { title ?? "" }
}

/// An era's songs, optionally in labelled groups, drawn as a piece of Apple
/// Music (`Theme.AppleMusic`): its font and its light or dark list colours,
/// cut out as a sticker and placed on the card.
struct SongList: View {
    let sections: [SongSection]
    /// A listen button drawn above the songs (`EraListenButton` in its plain
    /// style). Home leaves this off, because its cards have the pill instead.
    var listenButton: AnyView? = nil
    /// Shows only this many songs, followed by a "See all" row. `nil` shows
    /// every song.
    var limit: Int? = nil
    /// Whether a tap on a song opens it in Apple Music. Only the era sheet
    /// does this; on Home's cards a tap opens the sheet instead.
    var opensSongs = false
    /// Loads each cover as its row nears the screen, for a list long enough
    /// to scroll through. Home leaves this off: its short lists load with
    /// their card (see `photosOnlyNearScreen()`).
    var loadsCoversOnScroll = false
    /// Called by the "See all" row.
    var showAll: () -> Void = {}

    init(
        songs: [Song],
        listenButton: AnyView? = nil,
        limit: Int? = nil,
        opensSongs: Bool = false,
        showAll: @escaping () -> Void = {}
    ) {
        self.init(
            sections: [SongSection(title: nil, songs: songs)],
            listenButton: listenButton, limit: limit, opensSongs: opensSongs, showAll: showAll
        )
    }

    /// Empty sections are left out.
    init(
        sections: [SongSection],
        listenButton: AnyView? = nil,
        limit: Int? = nil,
        opensSongs: Bool = false,
        loadsCoversOnScroll: Bool = false,
        showAll: @escaping () -> Void = {}
    ) {
        self.sections = sections.filter { !$0.songs.isEmpty }
        self.listenButton = listenButton
        self.limit = limit
        self.opensSongs = opensSongs
        self.loadsCoversOnScroll = loadsCoversOnScroll
        self.showAll = showAll
    }

    private var showsListenButton: Bool { listenButton != nil }

    private var songCount: Int {
        sections.reduce(0) { $0 + $1.songs.count }
    }

    /// The sections cut down to `limit` songs in all, in order.
    private var visibleSections: [SongSection] {
        var remaining = limit ?? songCount
        var visible: [SongSection] = []
        for section in sections where remaining > 0 {
            let songs = Array(section.songs.prefix(remaining))
            visible.append(SongSection(title: section.title, songs: songs))
            remaining -= songs.count
        }
        return visible
    }

    var body: some View {
        VStack(spacing: 0) {
            if let listenButton {
                listenButton
                    .padding(.bottom, 4)
            }

            let visible = visibleSections
            ForEach(visible) { section in
                if let title = section.title {
                    Text(title)
                        .font(Theme.AppleMusic.headerFont)
                        .foregroundStyle(Theme.AppleMusic.subtitle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 12)
                        .padding(.bottom, 2)
                        .accessibilityAddTraits(.isHeader)
                }
                ForEach(section.songs) { song in
                    if loadsCoversOnScroll {
                        SongRow(song: song, opensInAppleMusic: opensSongs)
                            .photosOnlyNearScreen()
                    } else {
                        SongRow(song: song, opensInAppleMusic: opensSongs)
                    }
                }
            }

            if visible.reduce(0, { $0 + $1.songs.count }) < songCount {
                Button(action: showAll) {
                    HStack {
                        Text("See all \(songCount) songs")
                            .font(Theme.AppleMusic.titleFont)
                            .foregroundStyle(Theme.AppleMusic.title)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.AppleMusic.accessory)
                    }
                    .frame(minHeight: 48)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, showsListenButton ? 12 : 4)
        .padding(.bottom, showsListenButton ? 4 : 6)
        // A background shape rather than a clip, so the listen button's
        // splash can still reach past the panel. Apple Music's list colour,
        // outlined like the icon.
        .sticker(Theme.AppleMusic.background, radius: Self.cornerRadius)
        // Apple Music's light or dark list, as the phone is set, even on the
        // always-light paper screens.
        .followsDeviceAppearance()
    }

    /// The panel's small rounded corners.
    static let cornerRadius: CGFloat = Theme.Radius.md
}

/// The big listen button on an era's card, printed in the era's colours.
/// It only draws; `EraListenButton` decides what it says and does.
struct ListenPill: View {
    let palette: EraPalette
    var display: ListenDisplay = .ready
    var effects = ListenEffects()
    let action: () -> Void

    var body: some View {
        ListenStateButton(look: ListenButtonLook(kind: .pill, palette: palette), display: display, effects: effects, action: action)
    }
}

/// The plain listen bar above an era's full song list.
struct PlainListenButton: View {
    let palette: EraPalette
    var display: ListenDisplay = .ready
    var effects = ListenEffects()
    let action: () -> Void

    var body: some View {
        ListenStateButton(look: ListenButtonLook(kind: .plain, palette: palette), display: display, effects: effects, action: action)
    }
}

/// The small ink pill an era's card pins over its top edge once the plain
/// button scrolls up to it. Says the same things the plain button does.
struct CompactListenPill: View {
    let palette: EraPalette
    var display: ListenDisplay = .ready
    var effects = ListenEffects()
    let action: () -> Void

    var body: some View {
        ListenStateButton(look: ListenButtonLook(kind: .compact, palette: palette), display: display, effects: effects, action: action)
    }
}

/// One song: cover art, title on top, artist underneath. With
/// `opensInAppleMusic`, a tap opens the song in Apple Music, when it's in
/// the catalog.
struct SongRow: View {
    let song: Song
    var opensInAppleMusic = false

    @Environment(\.openURL) private var openURL

    var body: some View {
        if opensInAppleMusic, SongLink.catalogID(of: song) != nil {
            Button(action: open) {
                row
                    .contentShape(.rect)
            }
            .buttonStyle(SongRowButtonStyle())
            .accessibilityHint("Opens in Apple Music")
        } else {
            row
        }
    }

    /// Asks for the storefront (once per launch), then opens the song.
    private func open() {
        Task {
            let storefront = await AppleMusicStorefront.current()
            if let url = SongLink.url(for: song, storefront: storefront) {
                openURL(url)
            }
        }
    }

    private var row: some View {
        let side = Theme.AppleMusic.artworkSide
        return HStack(spacing: Theme.AppleMusic.artworkSpacing) {
            SongArtwork(url: song.artworkURL, seed: song.title, side: side)
                .frame(width: side, height: side)
                .clipShape(.rect(cornerRadius: Theme.AppleMusic.artworkCorner, style: .continuous))

            // Set as Apple Music sets its Songs list: SF Pro, one line each.
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title)
                    .font(Theme.AppleMusic.titleFont)
                    .foregroundStyle(Theme.AppleMusic.title)
                Text(song.artist)
                    .font(Theme.AppleMusic.subtitleFont)
                    .foregroundStyle(Theme.AppleMusic.subtitle)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            // The separator starts under the text, as in Apple Music.
            .frame(minHeight: Theme.AppleMusic.rowMinHeight)
            .overlay(alignment: .bottom) {
                Theme.AppleMusic.separator.frame(height: 1 / 3)
            }
        }
        // Read title and artist together in VoiceOver.
        .accessibilityElement(children: .combine)
    }
}

/// A song row that dims while pressed, and otherwise looks like any other.
private struct SongRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.55 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// A song's cover art, or a placeholder until it loads (and when there's
/// none). Loaded through `ArtworkImageLoader`, at the size it's drawn.
///
/// While `loadsPhotos` is off it loads nothing and lets go of the cover it
/// had, like `PhotoThumbnail`.
struct SongArtwork: View {
    let url: URL?
    /// Picks the placeholder's tone.
    let seed: String
    /// The side of the square it's drawn in, in points.
    let side: CGFloat

    @Environment(\.displayScale) private var displayScale
    @Environment(\.loadsPhotos) private var loadsPhotos
    @State private var image: UIImage?

    /// What decides which cover shows: a change of either loads again.
    private struct Request: Equatable {
        let url: URL?
        let loads: Bool
    }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                PhotoPlaceholder(seed: seed, showsIcon: false)
            }
        }
        .task(id: Request(url: url, loads: loadsPhotos)) {
            guard loadsPhotos else {
                image = nil
                return
            }
            let pixelSide = Int((side * displayScale).rounded(.up))
            if let cached = ArtworkImageLoader.shared.cachedImage(for: url, pixelSide: pixelSide) {
                image = cached
                return
            }
            let loaded = await ArtworkImageLoader.shared.image(for: url, pixelSide: pixelSide)
            guard !Task.isCancelled else { return }
            image = loaded
        }
    }
}

#Preview("Listen buttons") {
    let creeping = EraPublisher.PublishProgress(step: .matching, since: .now, isUpdate: false)
    let stalled = EraPublisher.PublishProgress(step: .creating, since: .now.addingTimeInterval(-10), isUpdate: false)
    let states: [ListenDisplay] = [
        .ready, .visit, .update(count: 2), .loading(creeping), .loading(stalled), .finished,
        .problem("Couldn't reach Apple Music. Tap to try again")
    ]
    ScrollView {
        VStack(spacing: 18) {
            ForEach(Array(states.enumerated()), id: \.offset) { _, display in
                ListenPill(palette: .rust, display: display) {}
                PlainListenButton(palette: .rust, display: display) {}
                CompactListenPill(palette: .rust, display: display) {}
            }
        }
        .padding(.horizontal, 70)
        .padding(.vertical, 40)
    }
    .background(Theme.paper)
}

#Preview {
    VStack {
        SongList(songs: SampleData.previewSongs, listenButton: AnyView(PlainListenButton(palette: .rust) {}))
        SongList(sections: [
            SongSection(title: "Playing at these moments", songs: Array(SampleData.previewSongs.prefix(2))),
            SongSection(title: "Added to your library around this time", songs: Array(SampleData.previewSongs.suffix(2)))
        ])
    }
    .padding()
}
