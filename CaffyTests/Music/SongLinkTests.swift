import Foundation
import Testing
@testable import Caffy

/// `SongLink` opens catalog songs in Apple Music, and nothing else.
struct SongLinkTests {
    private func song(_ id: String) -> Song {
        Song(id: id, title: "Title", artist: "Artist")
    }

    @Test func catalogSongsLinkToTheirPageInTheStorefront() {
        #expect(SongLink.url(for: song("1440818839"), storefront: "gb")?.absoluteString
            == "https://music.apple.com/gb/song/1440818839")
    }

    @Test func storefrontsAreWrittenInLowercase() {
        #expect(SongLink.url(for: song("1"), storefront: "AU")?.absoluteString == "https://music.apple.com/au/song/1")
    }

    @Test(arguments: ["library-42", "i.abc123", "fx-bt-1", ""])
    func songsWithoutACatalogIDHaveNoLink(id: String) {
        #expect(SongLink.catalogID(of: song(id)) == nil)
        #expect(SongLink.url(for: song(id), storefront: "us") == nil)
    }

    @Test(arguments: ["419", "usa", "", "u1"])
    func storefrontsMustBeTwoLetters(code: String) {
        #expect(SongLink.storefrontCode(code) == nil)
        #expect(SongLink.url(for: song("1"), storefront: code) == nil)
    }
}
