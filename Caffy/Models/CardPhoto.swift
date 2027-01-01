import Foundation

/// One photo in an era's collage: what it takes to draw it, copied from its
/// moment (see `Era.cardPhotos`).
///
/// Saved inside `Era`, like `Song` in `Moment`. New fields must be optional,
/// or eras already saved can't be read.
nonisolated struct CardPhoto: Codable, Hashable, Sendable {
    /// `Moment.photoAssetIdentifier`: `nil` shows a placeholder.
    var assetIdentifier: String?
    /// When its moment began. Also picks the placeholder's colour.
    var date: Date
    /// Width divided by height.
    var aspectRatio: Double
}
