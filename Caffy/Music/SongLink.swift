import Foundation
import MusicKit

/// Links that open one song in Apple Music.
///
/// Only songs with a catalog id get a link. Songs that are only in the
/// library (`library-…`) and tracks read back from a playlist (`i.…`) have
/// no catalog page, so their rows stay plain.
nonisolated enum SongLink {
    /// The storefront used when the account's own can't be found out.
    static let fallbackStorefront = "us"

    /// The song's page in the Apple Music catalog, such as
    /// `https://music.apple.com/gb/song/1440818839`. Apple Music opens it
    /// on iPhone. `nil` for songs with no catalog id.
    static func url(for song: Song, storefront: String) -> URL? {
        guard let id = catalogID(of: song), let code = storefrontCode(storefront) else { return nil }
        return URL(string: "https://music.apple.com/\(code)/song/\(id)")
    }

    /// A two-letter country code in lowercase, as storefronts are written in
    /// links. `nil` for anything else, such as a numeric region like "419".
    static func storefrontCode(_ code: String?) -> String? {
        guard let code = code?.lowercased(), code.count == 2,
              code.allSatisfy({ $0.isASCII && $0.isLetter })
        else { return nil }
        return code
    }

    /// The song's catalog id, if it has one. Catalog ids are all digits.
    static func catalogID(of song: Song) -> String? {
        guard let id = PlaylistSongMatcher.catalogID(of: song),
              id.allSatisfy({ $0.isASCII && $0.isNumber })
        else { return nil }
        return id
    }
}

/// The Apple Music storefront (the account's country) for song links.
///
/// The account's storefront is asked for once per launch. Without Apple Music
/// access (or if asking fails) it falls back to the iPhone's region, then to
/// `SongLink.fallbackStorefront`, and asks again next time.
enum AppleMusicStorefront {
    private static var cached: String?

    static func current() async -> String {
        if let cached { return cached }
        if MusicAuthorization.currentStatus == .authorized,
           let account = try? await MusicDataRequest.currentCountryCode,
           let code = SongLink.storefrontCode(account) {
            cached = code
            return code
        }
        return SongLink.storefrontCode(Locale.current.region?.identifier) ?? SongLink.fallbackStorefront
    }
}
