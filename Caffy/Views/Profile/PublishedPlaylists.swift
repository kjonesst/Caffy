import MusicKit
import SwiftData
import SwiftUI

/// The profile's list of every playlist Caffy has made in Apple Music, the
/// most recently made or updated first. A tap opens the playlist there.
///
/// The list is drawn as a piece of Apple Music, like the era cards' songs
/// (`SongList`); the section's title and empty message stay Caffy's.
///
/// Read from `PublishedPlaylistRecord`, which outlives the eras, so a
/// playlist stays listed even if its era is cut differently later.
struct PublishedPlaylists: View {
    @Query(sort: \PublishedPlaylistRecord.publishedAt, order: .reverse) private var records: [PublishedPlaylistRecord]
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase

    @State private var showsAll = false
    /// Apple Music's covers, by playlist id. `nil` until looked for.
    @State private var covers: [String: Artwork]?
    /// Photos for playlists whose cover photo was never saved, by era id.
    @State private var eraPhotos: [String: String] = [:]

    /// How many show before "See all".
    private static let shortCount = 5

    /// The playlists to list: those a tap can open. One the user deleted in
    /// Apple Music is left out until it's made again.
    static func listed(_ records: [PublishedPlaylistRecord]) -> [PublishedPlaylistRecord] {
        records.filter { $0.isMissingFromAppleMusic != true && $0.url != nil }
    }

    /// What decides the covers. They're read again when the user comes back,
    /// having perhaps just set one in Apple Music.
    private struct CoverRequest: Equatable {
        let playlistIDs: [String]
        let isActive: Bool
    }

    var body: some View {
        let playlists = Self.listed(records)
        let shown = showsAll ? playlists : Array(playlists.prefix(Self.shortCount))
        VStack(alignment: .leading, spacing: 8) {
            ProfileSectionTitle("Playlists Created")
            if playlists.isEmpty {
                Text("Playlists you open with Listen in Apple Music are kept here.")
                    .font(Theme.text(16))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                // Not a lazy stack: on a device, one left its rows undrawn
                // after "Show fewer". Photos still load only near the screen.
                VStack(spacing: 0) {
                    ForEach(shown) { record in
                        PublishedPlaylistRow(
                            record: record,
                            cover: covers?[record.playlistID],
                            // Not before the covers are in, so a photo doesn't
                            // show for a moment and then change.
                            photoID: covers == nil ? nil : record.coverPhotoID ?? eraPhotos[record.eraID],
                            // The "See all" row follows the last one.
                            showsSeparator: record !== shown.last || playlists.count > Self.shortCount
                        )
                        .photosOnlyNearScreen()
                    }
                    if playlists.count > Self.shortCount {
                        showAllRow(count: playlists.count)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .sticker(Theme.AppleMusic.background, radius: SongList.cornerRadius)
                .followsDeviceAppearance()
            }
        }
        .task(id: CoverRequest(playlistIDs: playlists.map(\.playlistID), isActive: scenePhase == .active)) {
            guard scenePhase == .active else { return }
            findEraPhotos(for: playlists)
            let loaded = await PlaylistCovers.load(playlistIDs: playlists.map(\.playlistID))
            if !Task.isCancelled { covers = loaded }
        }
    }

    /// Styled as `SongList`'s "See all" row.
    private func showAllRow(count: Int) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.25)) { showsAll.toggle() }
        } label: {
            HStack {
                Text(showsAll ? "Show fewer" : "See all \(count) playlists")
                    .font(Theme.AppleMusic.titleFont)
                    .foregroundStyle(Theme.AppleMusic.title)
                Spacer(minLength: 0)
                Image(systemName: showsAll ? "chevron.up" : "chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.AppleMusic.accessory)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 48)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    /// Caffy saves a playlist's cover photo only once it's in the cover
    /// album, so without that (say, no Photos access then) the era's
    /// highlight stands in, as it does in the cover guide.
    private func findEraPhotos(for playlists: [PublishedPlaylistRecord]) {
        let eraIDs = playlists.filter { $0.coverPhotoID == nil }.map(\.eraID)
        guard !eraIDs.isEmpty else { return }
        let eras = (try? modelContext.fetch(FetchDescriptor<Era>())) ?? []
        for era in eras {
            guard let eraID = era.eraID, eraIDs.contains(eraID) else { continue }
            eraPhotos[eraID] = era.highlightMoment?.photoAssetIdentifier
        }
    }
}

/// One playlist: its cover and title, set as Apple Music sets a list row.
private struct PublishedPlaylistRow: View {
    let record: PublishedPlaylistRecord
    /// Apple Music's cover, when it gives one.
    let cover: Artwork?
    /// Caffy's photo for the playlist, shown when there's no `cover`.
    let photoID: String?
    let showsSeparator: Bool

    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private static let side = Theme.AppleMusic.artworkSide

    var body: some View {
        Button {
            if let url = record.url { openURL(url) }
        } label: {
            HStack(spacing: Theme.AppleMusic.artworkSpacing) {
                PhotoThumbnail(
                    assetIdentifier: photoID,
                    seed: record.name,
                    size: CGSize(width: Self.side, height: Self.side),
                    showsIcon: false
                )
                .overlay {
                    if let cover {
                        ArtworkImage(cover, width: Self.side, height: Self.side)
                    }
                }
                .frame(width: Self.side, height: Self.side)
                .clipShape(.rect(cornerRadius: Theme.AppleMusic.artworkCorner, style: .continuous))
                .accessibilityHidden(true)

                HStack(spacing: Theme.Space.s2) {
                    Text(record.name)
                        .font(Theme.AppleMusic.titleFont)
                        .foregroundStyle(Theme.AppleMusic.title)
                        // The largest text sizes fit too little in two lines.
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                        .multilineTextAlignment(.leading)
                        .padding(.vertical, Theme.Space.s2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.AppleMusic.accessory)
                        .accessibilityHidden(true)
                }
                // The separator starts under the text, as in Apple Music.
                .frame(minHeight: Theme.AppleMusic.rowMinHeight)
                .overlay(alignment: .bottom) {
                    if showsSeparator {
                        Theme.AppleMusic.separator.frame(height: 1 / 3)
                    }
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(DimmingRowButtonStyle())
        .accessibilityHint("Opens in Apple Music")
    }
}

#if DEBUG
/// A database with `count` published playlists, for previews.
@MainActor
private func previewContainer(count: Int) -> ModelContainer {
    Theme.registerFonts()
    let container = try! CaffyStore.makeContainer(inMemory: true)
    let names = [
        "Spring at home · 2026", "Three days in Melbourne · Sep 2026",
        "Home from Japan with Bonobo and Khruangbin · Mar 2025", "A beach day in Hobart · 2025"
    ]
    for index in 0..<count {
        container.mainContext.insert(PublishedPlaylistRecord(eraID: "e\(index)", link: PlaylistLink(
            playlistID: "p.\(index)", url: URL(string: "https://music.apple.com"), name: names[index % names.count],
            songIDs: [], publishedAt: .now.addingTimeInterval(-Double(index) * 86_400)
        )))
    }
    return container
}

#Preview("None") {
    PublishedPlaylists()
        .padding(20)
        .background(Theme.paper)
        .modelContainer(previewContainer(count: 0))
}

#Preview("Many") {
    ScrollView { PublishedPlaylists().padding(20) }
        .background(Theme.paper)
        .modelContainer(previewContainer(count: 12))
}

#Preview("Large text") {
    ScrollView { PublishedPlaylists().padding(20) }
        .background(Theme.paper)
        .modelContainer(previewContainer(count: 5))
        .environment(\.dynamicTypeSize, .accessibility3)
}
#endif
