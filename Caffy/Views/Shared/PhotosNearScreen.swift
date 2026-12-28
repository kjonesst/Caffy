import SwiftUI

extension EnvironmentValues {
    /// Whether the photos (`PhotoThumbnail`) and song covers (`SongArtwork`)
    /// here are loaded and held. Off for cards far from the screen (see `photosOnlyNearScreen()`).
    @Entry var loadsPhotos = true
}

extension View {
    /// Loads the photos and song covers in this view only while it's on or
    /// near the screen, and lets go of them once it's scrolled well away.
    ///
    /// Home lays out every card at once, because its scrolling needs to know
    /// where they all are, and Library lays out every print. Without this,
    /// every era's photos and covers would be loaded and held in memory too,
    /// however many there are.
    ///
    /// Put it outside any rotation, which hides the scroll view from it, and
    /// place the result with padding rather than an offset, which doesn't
    /// move the frame it measures.
    func photosOnlyNearScreen() -> some View {
        modifier(PhotosNearScreen())
    }
}

struct PhotosNearScreen: ViewModifier {
    /// How far beyond the screen photos are kept, in screen heights. Enough
    /// that the next card's photos are there before it scrolls in.
    nonisolated static let margin = 1.0

    @State private var isNear = false

    func body(content: Content) -> some View {
        content
            .environment(\.loadsPhotos, isNear)
            // Only a change of the answer updates anything, so scrolling
            // costs no more than working it out.
            .onGeometryChange(for: Bool.self) { proxy in
                Self.isNear(size: proxy.size, visible: proxy.bounds(of: .scrollView))
            } action: { near in
                isNear = near
            }
    }

    /// Whether a view of `size` is within `margin` screen heights of `visible`,
    /// the part of the scroll view on screen in the view's own coordinates.
    /// Outside a scroll view (`nil`) it always is.
    nonisolated static func isNear(size: CGSize, visible: CGRect?, margin: Double = margin) -> Bool {
        guard let visible else { return true }
        let reach = visible.height * margin
        return visible.minY - reach < size.height && visible.maxY + reach > 0
    }
}
