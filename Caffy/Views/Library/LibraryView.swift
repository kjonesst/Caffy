import SwiftData
import SwiftUI

/// The Library tab: how the user's listening has moved, as a river of genres
/// with each era's print sitting on top.
struct LibraryView: View {
    @Query(sort: \Era.startDate, order: .reverse) private var savedEras: [Era]
    @Environment(\.modelContext) private var modelContext
    /// `nil` in previews.
    @Environment(PermissionsManager.self) private var permissions: PermissionsManager?
    /// Rediscover from the river's end switches to Home. `nil` in previews.
    @Environment(Rediscovery.self) private var rediscovery: Rediscovery?

    /// Where each print rests, in turn: its position across the river on a
    /// 390-point width, and its tilt in degrees.
    private static let resting: [(x: Double, tilt: Double)] = [(244, 3), (56, -3), (246, 2), (52, -2)]

    /// The eras the river shows: those with songs (see `Era.hasSongs`).
    private var eras: [Era] { savedEras.filter(\.hasSongs) }

    /// Without Apple Music, skeletons stand in for the prints (see `MusicGate`).
    private var isLocked: Bool { permissions?.isMusicLocked ?? false }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("library")
                        .font(Theme.displayXL)
                        .accessibilityAddTraits(.isHeader)
                    Text("How your listening has moved. Tap an era to open its music, or the river to see its genres.")
                        .font(Theme.callout)
                        .foregroundStyle(Theme.inkSoft)
                }
                .foregroundStyle(Theme.ink)
                .padding(.leading, 18)
                .padding(.trailing, 96)  // clear of the profile button
                .padding(.top, 8)
                .padding(.bottom, 18)
                .dimmedByRiverKey()

                if isLocked {
                    skeletons
                } else if !eras.isEmpty {
                    river

                    EraEndCard(canRediscover: Rediscovery.canRediscover(among: eras)) {
                        rediscovery?.rediscover(among: eras)
                    }
                    .dimmedByRiverKey()
                    .padding(.horizontal, 18)
                }
            }
            .padding(.bottom, 120)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                PaperBackground()
                // Under the river, so it stays bright while the page dims.
                // Runs past both ends as the paper does.
                RiverKeyDim()
                    .padding(.vertical, -400)
            }
            .overlay {
                RiverKeyTapCatcher()
                    .padding(.vertical, -400)
            }
        }
        .closesRiverKeyOnScroll()
        .scrollIndicators(.hidden)
        .background(Theme.paper)
        .overlay {
            if eras.isEmpty && !isLocked {
                ContentUnavailableView(
                    "No Eras Yet",
                    systemImage: "waveform.path",
                    description: Text("Your listening river appears as Caffy finds eras.")
                )
            }
        }
    }

    private var river: some View {
        let eras = eras
        let layout = RiverLayout(eraDates: eras.map(\.startDate), now: .now)
        // Each era's genres were counted when a sync saved its songs, so this
        // reads one small value per era and builds no playlists. The river
        // eases into its new shape whenever a sync changes the counts.
        let genreRiver = GenreRiver(
            eras: eras.map { GenreRiver.EraMix(saved: ($0.isLive ? $0.genreCounts : nil) ?? []) },
            notches: layout.notches,
            height: layout.height
        )
        let uncounted = savedEras.filter(Self.isUncounted).map(\.persistentModelID)

        return GeometryReader { geometry in
            let scale = geometry.size.width / 390

            GenreRiverView(river: genreRiver, layout: layout, stamps: eras.map(stamp)) {
                ForEach(Array(eras.enumerated()), id: \.element.id) { index, era in
                    let resting = Self.resting[index % Self.resting.count]
                    EraPrint(era: era)
                        // A plain rectangle over each square print: cheaper
                        // while scrolling than a colour effect on them all.
                        .overlay { RiverKeyDim() }
                        .modifier(DriftingPrint(tilt: resting.tilt, drift: Self.drift(tilt: resting.tilt)))
                        // Every print is laid out at once, so without this
                        // every era's photo would load too.
                        .photosOnlyNearScreen()
                        // Placed with padding rather than an offset: it looks
                        // the same, but moves the frame measured above too.
                        .padding(.leading, resting.x * scale)
                        .padding(.top, layout.notches[index] - RiverLayout.notchOffset + 14)
                }
            }
        }
        .frame(height: layout.height)
        .task(id: uncounted) {
            await countGenres(of: uncounted)
        }
    }

    /// An era saved before its genres or songs were counted.
    private static func isUncounted(_ era: Era) -> Bool {
        era.isLive && (era.genreCounts == nil || era.songCount == nil)
    }

    /// Counts the genres and songs of eras saved before `genreCounts` and
    /// `songCount` were kept, once, off the main actor, and saves them. A
    /// sync counts them too, but only once something in the library changes.
    /// Uncounted eras show until then (see `Era.hasSongs`), so all eras are
    /// counted here, not only those on the river.
    private func countGenres(of ids: [PersistentIdentifier]) async {
        guard !ids.isEmpty else { return }
        let counts = await Self.songCounts(of: ids, in: modelContext.container)
        guard !Task.isCancelled else { return }
        for era in savedEras where Self.isUncounted(era) {
            if let found = counts[era.persistentModelID] {
                era.assign(found.genres, to: \.genreCounts)
                era.assign(found.songs, to: \.songCount)
            }
        }
    }

    /// Each era's genre and song counts, read in a context of its own.
    @concurrent
    private nonisolated static func songCounts(
        of ids: [PersistentIdentifier],
        in container: ModelContainer
    ) async -> [PersistentIdentifier: (genres: [GenreCount], songs: Int)] {
        let context = ModelContext(container)
        let eras = (try? Era.fetchWhole(where: #Predicate { ids.contains($0.persistentModelID) }, in: context)) ?? []
        return Dictionary(
            eras.map { era in
                let songs = era.songs
                return (era.persistentModelID, (GenreRiver.EraMix(songs: songs).saved, songs.count))
            },
            uniquingKeysWith: { first, _ in first }
        )
    }

    /// Skeleton prints where the eras' prints would rest, one per saved era
    /// (or a few before there are any), with no river under them.
    private var skeletons: some View {
        let count = savedEras.isEmpty ? 3 : savedEras.count
        // Spaced like eras a season apart.
        let dates = (0..<count).map { Calendar.current.date(byAdding: .month, value: -3 * $0, to: .now) ?? .now }
        let layout = RiverLayout(eraDates: dates, now: .now)

        return GeometryReader { geometry in
            let scale = geometry.size.width / 390
            ZStack(alignment: .topLeading) {
                ForEach(0..<count, id: \.self) { index in
                    let resting = Self.resting[index % Self.resting.count]
                    EraPrintSkeleton()
                        .rotationEffect(.degrees(resting.tilt))
                        // Measured outside the tilt, which hides the scroll
                        // view from the shimmer inside it.
                        .shimmersOnlyOnScreen()
                        // Placed with padding rather than an offset: it looks
                        // the same, but moves the frame measured above too.
                        .padding(.leading, resting.x * scale)
                        .padding(.top, layout.notches[index] - RiverLayout.notchOffset + 14)
                }
            }
        }
        .frame(height: layout.height)
    }

    /// How a print sways on scroll, mirroring the design's Library motion.
    private nonisolated static func drift(tilt: Double) -> DriftingPrint.Drift {
        { distance in
            let side: Double = tilt > 0 ? 1 : -1
            return (x: side * distance * 8, y: distance * 26, rotation: tilt + side * distance * 6)
        }
    }

    /// The ruler's date stamp for an era, such as "Apr\n2026".
    private func stamp(for era: Era) -> String {
        let month = era.startDate.formatted(.dateTime.month(.abbreviated))
        let year = era.startDate.formatted(.dateTime.year())
        return "\(month)\n\(year)"
    }
}

#Preview(traits: .sampleData) {
    LibraryView()
}
