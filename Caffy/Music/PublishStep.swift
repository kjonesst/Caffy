import Foundation

/// One step of publishing an era's playlist, as the listen button's progress
/// bar shows it.
///
/// No step reports progress partway through, so the bar jumps to a step's
/// `milestone` when the step finishes and creeps toward it while it runs.
/// A step that takes much longer than `expectedDuration` is shown as stalled.
enum PublishStep: Equatable, Sendable, CaseIterable {
    /// Checking the saved playlist is still in the library.
    case checking
    /// Finding the era's songs in the Apple Music catalog.
    case matching
    /// Making a new playlist.
    case creating
    /// Writing new songs or a new name into an existing playlist.
    case updating
    /// Saving the playlist's link.
    case saving
    /// Putting the era's photo in the cover album.
    case cover

    /// About how long the step takes, in seconds.
    var expectedDuration: TimeInterval {
        switch self {
        case .checking: 0.5
        case .matching: 1.5
        case .creating, .updating: 2.5
        case .saving: 0.2
        case .cover: 1.0
        }
    }

    /// How full the bar is once this step finishes, from 0 to 1.
    var milestone: Double {
        switch self {
        case .checking: 0.10
        case .matching: 0.45
        case .creating, .updating: 0.85
        case .saving: 0.90
        case .cover: 1.0
        }
    }

    /// How full the bar is as this step starts: the step before's milestone.
    var startFraction: Double {
        switch self {
        case .checking: 0
        case .matching: PublishStep.checking.milestone
        case .creating, .updating: PublishStep.matching.milestone
        case .saving: PublishStep.creating.milestone
        case .cover: PublishStep.saving.milestone
        }
    }

    /// A step running past this many times `expectedDuration` is stalled.
    static let stallFactor = 2.5

    /// What the listen button says during this step. Saving is too quick to
    /// name, so it keeps the words of the write before it.
    func title(isUpdate: Bool) -> String {
        switch self {
        case .checking, .matching: String(localized: "Finding your songs…")
        case .creating: String(localized: "Making your playlist…")
        case .updating: String(localized: "Updating your playlist…")
        case .saving: isUpdate ? String(localized: "Updating your playlist…") : String(localized: "Making your playlist…")
        case .cover: String(localized: "Adding the cover…")
        }
    }
}

extension Song {
    /// How `PublishedTrack.key` names this song: title and artist.
    var publishedTrackKey: String { "\(title)\u{1F}\(artist)" }
}
