import SwiftUI

/// "Listen in Apple Music" for one era: publishes its playlist on the first
/// tap (through `EraPublisher`), then opens it.
///
/// After an era's first publish, it shows `CoverGuideSheet` so the user can
/// set the era's highlight photo as the cover, since apps can't. Later taps
/// go straight to Apple Music. Draws nothing for eras with no songs, sample
/// eras, or where there's no publisher (previews).
///
/// The button says where things are: "Listen in Apple Music" before the
/// playlist exists, each step with a progress bar while it's made, "Playlist
/// ready" for a moment, then "Visit my playlist", or "N new songs in your
/// playlist" when the user added songs to it in Apple Music.
struct EraListenButton: View {
    enum Style {
        /// The big pill on a Home card.
        case pill(EraPalette)
        /// The plain bar above an era's full song list.
        case plain
        /// The small pill an era's card pins over its top edge on scroll.
        case compactPill
    }

    let era: Era
    let style: Style

    @Environment(EraPublisher.self) private var publisher: EraPublisher?
    @Environment(PermissionsManager.self) private var permissions: PermissionsManager?
    @Environment(\.openURL) private var openURL
    @AppStorage("showsCoverGuide") private var showsCoverGuide = true
    @State private var coverGuide: CoverGuide?
    /// Shows "Playlist ready" for a moment after a write, before opening.
    @State private var showsFinished = false
    /// A check on an existing playlist has taken over 0.3s, so the spinner shows.
    @State private var checkingIsSlow = false
    @State private var effects = ListenEffects()

    /// How long "Playlist ready" shows before Apple Music opens.
    private static let finishedHold = Duration.seconds(0.8)
    /// Long enough for the arrow's dash before Apple Music opens.
    private static let arrowLead = Duration.seconds(0.35)
    /// A quick check shows nothing; one longer than this shows a spinner.
    private static let slowCheck = Duration.seconds(0.3)

    private struct CoverGuide: Identifiable {
        let url: URL
        let photoID: String
        let isInAlbum: Bool
        var id: URL { url }
    }

    var body: some View {
        if let publisher, EraPublisher.canListen(to: era) {
            let state = publisher.state(for: era)
            let display = Self.display(
                for: state,
                hasPlaylist: era.playlist?.isInAppleMusic ?? false,
                newAdditions: publisher.newAdditions(for: era),
                showsFinished: showsFinished,
                checkingIsSlow: checkingIsSlow
            )
            VStack(spacing: 6) {
                switch style {
                case .pill(let palette): ListenPill(palette: palette, display: display, effects: effects, action: tap)
                case .plain: PlainListenButton(palette: era.palette, display: display, effects: effects, action: tap)
                case .compactPill: CompactListenPill(palette: era.palette, display: display, effects: effects, action: tap)
                }
                #if DEBUG
                // Debug builds only: why the last publish failed, to screenshot.
                if display.isProblem, let detail = era.eraID.flatMap({ publisher.failureDetails[$0] }) {
                    Text(detail)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                #endif
            }
            .sheet(item: $coverGuide) { guide in
                CoverGuideSheet(era: era, playlistURL: guide.url, photoID: guide.photoID, isInAlbum: guide.isInAlbum)
            }
            // Only a check that drags on shows a spinner.
            .task(id: state) {
                checkingIsSlow = false
                guard case .checking = state else { return }
                try? await Task.sleep(for: Self.slowCheck)
                if !Task.isCancelled { checkingIsSlow = true }
            }
        }
    }

    private func tap() {
        guard let publisher, !publisher.state(for: era).isBusy, !showsFinished else { return }
        effects.press += 1
        // Where the fix is in Settings, the button takes the user there.
        if case .failed(let failure) = publisher.state(for: era), Self.opensSettings(failure) {
            openURL(PermissionsManager.settingsURL)
            return
        }
        Task {
            if let permissions, permissions.music == .notDetermined {
                await permissions.requestMusic()
            }
            guard let result = await publisher.listen(
                to: era,
                music: permissions?.music ?? .notDetermined,
                library: permissions?.library ?? .unknown
            ) else { return }
            // The first listen sets up asking for notifications, once the
            // user is back from Apple Music.
            EraNotifications.listened()
            // Made or changed: "Playlist ready" for a moment first.
            if result.didWrite {
                showsFinished = true
                try? await Task.sleep(for: Self.finishedHold)
            }
            effects.arrow += 1
            try? await Task.sleep(for: Self.arrowLead)
            if result.isFirstPublish && showsCoverGuide, let photoID = result.coverPhotoID {
                coverGuide = CoverGuide(url: result.url, photoID: photoID, isInAlbum: result.coverIsInAlbum)
            } else {
                openURL(result.url)
            }
            publisher.markAdditionsSeen(for: era)
            showsFinished = false
        }
    }

    static func opensSettings(_ failure: EraPublisher.Failure) -> Bool {
        switch failure {
        case .musicAccess(.denied), .libraryAccess(.syncLibraryOff): true
        default: false
        }
    }

    /// What the button says in each state.
    /// What the button says. `hasPlaylist`: the era's playlist exists.
    /// `newAdditions`: songs added in Apple Music not yet announced.
    /// `showsFinished`: just made or updated, before opening.
    /// `checkingIsSlow`: a check on the playlist has run past 0.3s.
    static func display(
        for state: EraPublisher.State,
        hasPlaylist: Bool = false,
        newAdditions: Int = 0,
        showsFinished: Bool = false,
        checkingIsSlow: Bool = false
    ) -> ListenDisplay {
        if showsFinished { return .finished }
        let resting: ListenDisplay = if !hasPlaylist {
            .ready
        } else if newAdditions > 0 {
            .update(count: newAdditions)
        } else {
            .visit
        }
        switch state {
        case .idle:
            return resting
        case .checking:
            // Keeps its words, so a quick check shows no change at all.
            return checkingIsSlow ? ListenDisplay(phase: .checking, title: resting.title) : resting
        case .publishing(let progress):
            return .loading(progress)
        case .failed(let failure):
            let title: String = switch failure {
            case .musicAccess(.denied): String(localized: "Allow Apple Music in Settings")
            case .musicAccess(.restricted): String(localized: "Apple Music is restricted on this iPhone")
            case .musicAccess: String(localized: "Connect Apple Music to listen")
            case .libraryAccess(.syncLibraryOff): String(localized: "Turn on Sync Library in Settings")
            case .libraryAccess: String(localized: "Needs an Apple Music subscription")
            case .nothingPublishable: String(localized: "None of these songs are in Apple Music")
            case .couldNotReach: String(localized: "Couldn't reach Apple Music. Tap to try again")
            }
            return .problem(title)
        }
    }
}
