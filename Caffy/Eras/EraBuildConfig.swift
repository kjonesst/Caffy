import Foundation

/// Every tunable threshold in the era pipeline, in one place.
///
/// The pipeline (match → home → segment → palette → title) reads all of its
/// numbers from here, so tuning Caffy against a real library means changing
/// this struct, never the logic. Tests pass custom values to check each rule.
nonisolated struct EraBuildConfig: Sendable, Equatable {
    // MARK: - Match: songs for each moment

    /// How far before a moment's first photo a song still counts as "playing then".
    var matchWindowBefore: TimeInterval = 45 * 60
    /// How far after a moment's last photo a song still counts.
    var matchWindowAfter: TimeInterval = 30 * 60
    /// Plays just outside the window still count, halving in weight every this long.
    var matchDecayHalfLife: TimeInterval = 30 * 60
    /// Plays further than this outside the window don't count at all
    /// (four half-lives, where the weight has dropped to 1/16).
    var matchDecayCutoff: TimeInterval = 2 * 60 * 60
    /// The most songs shown against a single moment. A moment keeps every
    /// song played near it, and they all reach its era's playlist; this only
    /// limits what one photo moment shows.
    var maxSongsPerMoment: Int = 8
    /// When nothing plays near a moment, fall back to songs from the same day,
    /// marked as a loose match.
    var dayFallbackMatching: Bool = true
    /// Recorded plays only known to fall somewhere in a window longer than
    /// this (say, the app wasn't opened for weeks) are too vague to match to
    /// a moment. They still count towards an era's listening.
    var maxEstimatedPlayWindow: TimeInterval = 3 * 24 * 60 * 60

    // MARK: - Home and trips

    /// Photos within this many metres of each other count as the same place
    /// (roughly one city).
    var placeClusterRadius: Double = 25_000
    /// How long, in days, someone has to stay in a place before it counts as home.
    var homeAdoptionDays: Int = 28
    /// A place only counts as home over a stretch if at least this share of
    /// the located days in that stretch were spent there.
    var homeMinShare: Double = 0.5
    /// A photo without a location takes the home-or-away label of the nearest
    /// located photo within this long. Otherwise it counts as home.
    var unlocatedInheritWindow: TimeInterval = 12 * 60 * 60
    /// A run of photos away from home is an overnight trip if it crosses this
    /// local hour (04:00). Runs that don't are day trips.
    var overnightCutoffHour: Int = 4
    /// Two away photos further apart than this, with no home photo between,
    /// belong to separate trips. People photograph a trip at least every few
    /// days, so a longer silence most likely means they went home.
    var maxTripGap: TimeInterval = 4 * 24 * 60 * 60
    /// The same, when both photos are from one place at least
    /// `farTripDistance` from home: going home and back in between is
    /// much less likely than from somewhere nearby.
    var maxFarTripGap: TimeInterval = 10 * 24 * 60 * 60
    /// A trip holding the newest photo is still "now" for this long after it.
    var currentTripWindow: TimeInterval = 24 * 60 * 60
    /// Photos dated more than this after `now` (a wrong camera clock) are ignored.
    var futureTolerance: TimeInterval = 24 * 60 * 60

    // MARK: - Which trips are eras

    /// A stay of at most `familiarMaxNights` somewhere the user has stayed at
    /// least `familiarMinStays` times in the `familiarWindow` before it is
    /// part of life at home, not a trip: a partner's or their parents' place.
    /// A longer one, like Christmas there, is still a trip.
    var familiarMaxNights: Int = 3
    var familiarMinStays: Int = 3
    var familiarWindow: TimeInterval = 120 * 24 * 60 * 60
    /// An overnight stay is an era when its score is at least this. Distance,
    /// nights and novelty each count from 0 to 1, times their weight. See
    /// `PlaceHistory.isTrip(_:)`.
    var minTripScore: Double = 0.3
    var tripDistanceWeight: Double = 0.4
    var tripNightsWeight: Double = 0.3
    var tripNoveltyWeight: Double = 0.3
    /// How far from home counts as fully far, in metres, and how many nights
    /// as fully long.
    var farTripDistance: Double = 300_000
    var longTripNights: Int = 3
    /// Novelty is 1 the first time somewhere within this long, then 1/2, 1/3…
    var noveltyWindow: TimeInterval = 365 * 24 * 60 * 60
    /// A stay is in one place when at least this share of its moments are.
    var onePlaceShare: Double = 0.75

    // MARK: - Outings: a day out as an era of its own

    /// An outing's photos are all more than this many metres from every
    /// everyday spot. There's no upper limit: a day trip is an outing too.
    var outingMinDistance: Double = 3_000
    /// An outing needs this many photos, taken over at least this long, so a
    /// quick errand isn't one.
    var outingMinPhotos: Int = 4
    var outingMinLength: TimeInterval = 45 * 60
    /// And this much music near it: the sum of its plays' weights, as
    /// `MusicMatcher` weighs them. Without music an era is never shown, and
    /// its photos would only go missing from the home era.
    var outingMinPlays: Double = 3
    /// A spot is part of everyday life with photos from this many days in
    /// this long before (about weekly)…
    var everydayMinDays: Int = 6
    var everydayWindow: TimeInterval = 90 * 24 * 60 * 60
    /// …or, for somewhere new, with this share of the days around it.
    var everydayMainShare: Double = 1.0 / 3

    // MARK: - Segment: era boundaries

    /// A gap with no photos at least this long always starts a new era.
    var longGap: TimeInterval = 21 * 24 * 60 * 60
    /// The shortest a home era should be, unless a hard cut forces it.
    var minEraLength: TimeInterval = 30 * 24 * 60 * 60
    /// The length a home era aims for: about a season.
    var targetEraLength: TimeInterval = 75 * 24 * 60 * 60
    /// A home era longer than this is cut at its best candidate point.
    var maxEraLength: TimeInterval = 120 * 24 * 60 * 60
    /// How much listening on each side of a candidate cut is compared to
    /// measure a change in music. Rounded to whole local days.
    var musicWindow: TimeInterval = 21 * 24 * 60 * 60
    /// Each side of a candidate cut needs at least this many plays before a
    /// change in music can count. Below that, music is treated as unchanged.
    var musicMinPlays: Int = 10
    /// How much a change in music counts when scoring a candidate cut.
    var musicChangeWeight: Double = 0.8
    /// How much the length of the photo gap counts when scoring a candidate
    /// cut (a gap of `longGap` counts fully).
    var gapWeight: Double = 0.2
    /// How much a change in everyday places counts when scoring a candidate
    /// cut. Half of life moving (see `PlaceHistory.change`) is enough alone,
    /// and less is when the music changed as well.
    var placeChangeWeight: Double = 1.2
    /// How many days on each side of a candidate cut are compared to measure
    /// a change in places. Longer than `musicWindow`, because there are far
    /// fewer photos than plays.
    var placeWindow: TimeInterval = 42 * 24 * 60 * 60
    /// Each side needs located photos from at least this many days before a
    /// change in places can count.
    var placeChangeMinDays: Int = 8
    /// Photos within this many metres of each other are in the same spot
    /// (about a suburb).
    var spotRadius: Double = 2_000
    /// A spot is a regular one with photos from this many days, and this
    /// share of the days with photos.
    var regularSpotMinDays: Int = 5
    var regularSpotMinShare: Double = 0.25
    /// A regular spot is gone when its share drops to this much of what it was.
    var goneSpotShare: Double = 0.25
    /// A smaller change than this is no change. With few photos, which spots
    /// look regular shifts a little by chance.
    var minPlaceChange: Double = 0.3
    /// A candidate cut scoring at least this much is made even when the era
    /// isn't too long yet. Gaps alone can reach at most `gapWeight`, so only
    /// a clear change in music or places gets here.
    var strongCutScore: Double = 0.6
    /// When an era is too long and must be cut, how much a cut that leaves
    /// the earlier part close to `targetEraLength` is preferred. Without it,
    /// a stretch with steady music would be cut wherever photos happened to
    /// be a few hours further apart.
    var targetLengthWeight: Double = 0.2

    // MARK: - Stability

    /// An era is frozen (never re-cut, and not renamed) this long after it ends.
    var freezeAfter: TimeInterval = 14 * 24 * 60 * 60

    // MARK: - Library additions: era songs from when songs were added

    /// Songs added this long before an era starts still count towards it:
    /// people often add music ahead of a trip.
    var additionLeadIn: TimeInterval = 3 * 24 * 60 * 60
    /// A local day with more additions than this was probably a bulk import
    /// (joining Apple Music, turning on iCloud Music Library), not taste.
    /// Only its `bulkDayKeep` most-played songs count. Binges of up to ~75
    /// songs are real taste (checked against a real library), so they pass.
    var bulkDayThreshold: Int = 75
    /// How many songs a bulk day keeps, most played first.
    var bulkDayKeep: Int = 5
    /// When several tracks from one album were added within
    /// `albumAddWindow`, only this many of the most played count, so one
    /// album added whole doesn't fill an era.
    var maxTracksPerAlbumAdd: Int = 2
    /// Tracks from the same album added within this long of the first one
    /// count as one album add.
    var albumAddWindow: TimeInterval = 24 * 60 * 60
    /// Songs played fewer times than this don't count: adding a song isn't
    /// the same as listening to it.
    var minPlayCountForAddition: Int = 1
    /// Additions during a trip are stronger evidence than additions during a
    /// long home era, so their scores are multiplied by this.
    var tripAdditionBoost: Double = 1.5
    /// Whether songs only played on the same day as a moment (loose matches)
    /// go in the era's playlist too. Off: same-day matches against a single
    /// last-played date put most of the library into the newest era.
    var includeLoosePlaysInEraPlaylist: Bool = false
    /// A seeded-only song added at most this long before its seeded play was
    /// a discovery, and stays in the era it was played in. One added longer
    /// before is an old favourite, and goes back to the era it was added in
    /// (see `SeededSongHomes`).
    var discoveryWindow: TimeInterval = 90 * 24 * 60 * 60

    // MARK: - Palette

    /// How many moments' cover photos are sampled for an era's colours.
    var paletteSampleMoments: Int = 12
    /// How much album art counts next to photos when choosing colours (0–1).
    var albumArtWeight: Double = 0.3
    /// The OKLCH lightness range the paper colour is kept within.
    var paperLightness: ClosedRange<Double> = 0.35...0.75
    /// The OKLCH chroma range the paper colour is kept within.
    var paperChroma: ClosedRange<Double> = 0.06...0.16
    /// The lowest contrast ratio allowed between ink and paper (WCAG AA).
    var minInkContrast: Double = 4.5
    /// Paper darker than this OKLab lightness always takes the light ink, so
    /// darker shades get white text (the paper deepens until it reads).
    var lightInkBelowLightness: Double = 0.66
    /// Neighbouring eras' paper colours must differ by at least this much
    /// (ΔE in OKLab × 100).
    var minNeighbourDeltaE: Double = 12

    // MARK: - Title

    /// The longest a title can be and still fit the card.
    var maxTitleLength: Int = 32
    /// An artist with at least this share of an era's plays can title it
    /// ("Tame Impala on repeat").
    var dominantArtistShare: Double = 0.25
    /// A finished home era with at most this many moments, all in one month,
    /// is "A few days in March" rather than a whole season.
    var fewMoments: Int = 3
    /// A home era at least this long is named after the seasons it starts and
    /// ends in, when they differ ("Spring into summer").
    var longEraLength: TimeInterval = 90 * 24 * 60 * 60
    /// How much of each end of a long era is left out when choosing those
    /// seasons, so a few days of spring don't count as one.
    var longEraEdge: TimeInterval = 14 * 24 * 60 * 60
    /// An era with at most this many times the user's usual plays per day is
    /// "quiet".
    var quietPace: Double = 0.5
    /// An era with at least this many times the user's usual plays per day is
    /// "loud".
    var loudPace: Double = 1.75
    /// An era needs this much recorded time at home before its plays per day
    /// are compared with the usual.
    var paceMinEraTime: TimeInterval = 21 * 24 * 60 * 60
    /// The usual plays per day need this much recorded time at home outside
    /// the era.
    var paceMinUsualTime: TimeInterval = 60 * 24 * 60 * 60
    /// A trip with three or more stops is named from first to last when every
    /// leg is at most this many metres: a drive, not a flight.
    var roadTripMaxLeg: Double = 300_000
    /// The most nights a trip like that can have.
    var roadTripMaxNights: Int = 7
    /// A trip's music is "all new" when at least this share of its plays are
    /// songs added to the library for it or during it.
    var newMusicShare: Double = 0.8
    /// An artist needs at least this many of a one-day era's songs, and
    /// `dayArtistShare` of them, to be in its title. Two of five songs isn't
    /// a day "with" someone.
    var dayArtistMinSongs: Int = 3
    var dayArtistShare: Double = 0.5
    /// How many of a one-day era's photos are looked at to see what they show.
    var dayPhotoSample: Int = 6
    /// The share of those that must show the same scene to title the era.
    var daySceneShare: Double = 0.5
    /// When photos were taken more than this many hours from the iPhone's time
    /// zone, their weekday may be wrong, so a title leaves it out.
    var dayTimeZoneSlack: Double = 3
    /// An artist is in a season's title ("Spring with Bonobo") with at least
    /// this many of its playlist's songs, this share of them, and this many
    /// times as many as the next artist.
    var seasonArtistMinSongs: Int = 5
    var seasonArtistShare: Double = 1.0 / 3
    var seasonArtistLead: Double = 2
    /// A playlist needs this many songs to say anything about genres or songs.
    var seasonMinSongs: Int = 5
    /// A genre is in a season's title ("A folk winter") with at least this
    /// share of its playlist, and this many times its usual share, given this
    /// many other eras to tell what's usual.
    var seasonGenreShare: Double = 0.4
    var seasonGenreLead: Double = 1.75
    var seasonGenreMinEras: Int = 3
    /// A place is in a season's title ("Spring and Wollongong days") when it
    /// has photos from at least this many days.
    var seasonVisitMinDays: Int = 2
    /// Photos within this many metres of each other are in the same spot
    /// (about a suburb). A season's title names it ("Spring in Newtown") when
    /// it has at least this share of the era's located photos, from at least
    /// this many days.
    var seasonSpotRadius: Double = 2_000
    var seasonSpotMinShare: Double = 0.5
    var seasonSpotMinDays: Int = 3
    /// A song is in a season's title with at least this many plays, and this
    /// many times as many as the next song.
    var seasonSongMinPlays: Int = 10
    var seasonSongLead: Double = 1.25
    /// A song with a longer name than this is never in a title: it would take
    /// the title over.
    var seasonSongMaxLength: Int = 12
    /// An era whose title is already another's can use weaker clues (see
    /// `SpareClues`): an artist with this many songs, a song with this many
    /// plays, a genre with this share of the playlist, or a place with photos
    /// from this many days.
    var spareArtistMinSongs: Int = 3
    var spareSongMinPlays: Int = 3
    var spareGenreShare: Double = 0.25
    var spareVisitMinDays: Int = 1
    /// How many artists, and how many songs, it can choose from.
    var spareClueLimit: Int = 3

    static let standard = EraBuildConfig()
}
