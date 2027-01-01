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
    @State private var timeAway = TimeAway()
    /// How often the user has come back from being away (see `TimeAway`).
    @State private var returns = 0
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

    /// What decides the covers. They're read again when the user comes back
    /// from being away, having perhaps just set one in Apple Music, but not
    /// after a moment's interruption or when the order changes.
    private struct CoverRequest: Equatable {
        let playlistIDs: Set<String>
        let returns: Int
    }

    /// The eras whose photo stands in for a cover: those of playlists with
    /// neither a cover from Apple Music nor a saved cover photo.
    static func erasNeedingPhoto(_ playlists: [PublishedPlaylistRecord], covered: Set<String>) -> [String] {
        playlists.filter { $0.coverPhotoID == nil && !covered.contains($0.playlistID) }.map(\.eraID)
    }

    /// The highlight photos of the eras with these ids, by era id. Reads only
    /// those eras.
    static func highlightPhotos(ofEras eraIDs: [String], in context: ModelContext) -> [String: String] {
        guard !eraIDs.isEmpty else { return [:] }
        let ids = eraIDs.map(Optional.some)
        let eras = (try? context.fetch(FetchDescriptor<Era>(predicate: #Predicate { ids.contains($0.eraID) }))) ?? []
        var photos: [String: String] = [:]
        for era in eras {
            if let eraID = era.eraID { photos[eraID] = era.highlightMoment?.photoAssetIdentifier }
        }
        return photos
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
                            photoID: photoID(for: record),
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
        .onChange(of: scenePhase) { old, phase in
            if timeAway.phaseChanged(from: old, to: phase) { returns += 1 }
        }
        .task(id: CoverRequest(playlistIDs: Set(playlists.map(\.playlistID)), returns: returns)) {
            let loaded = await PlaylistCovers.load(playlistIDs: playlists.map(\.playlistID))
            guard !Task.isCancelled else { return }
            // If they couldn't be read, the covers already showing stay.
            let current = loaded ?? covers ?? [:]
            // Caffy saves a playlist's cover photo only once it's in the
            // cover album, so without that (say, no Photos access then) the
            // era's highlight stands in, as it does in the cover guide.
            eraPhotos = Self.highlightPhotos(
                ofEras: Self.erasNeedingPhoto(playlists, covered: Set(current.keys)), in: modelContext
            )
            covers = current
        }
    }

    /// Caffy's photo for a playlist, or `nil` while it isn't needed: before
    /// the covers are in, so a photo doesn't show for a moment and then
    /// change, and under a cover, where loading it would be wasted.
    private func photoID(for record: PublishedPlaylistRecord) -> String? {
        guard let covers, covers[record.playlistID] == nil else { return nil }
        return record.coverPhotoID ?? eraPhotos[record.eraID]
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
        "Five days in Japan with Bonobo and Khruangbin · Mar 2025", "A beach day in Hobart · 2025"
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
