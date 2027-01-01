import SwiftUI

extension View {
    /// Puts the view on a ticket stub: a cream sticker with a dashed
    /// perforation inside its outline. Used by the profile's receipt and the
    /// river's genre card.
    func ticketStub() -> some View {
        padding(18)
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.md - 6)
                    .strokeBorder(Theme.inkSoft.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                    .padding(6)
            }
            .sticker(Theme.card, radius: Theme.Radius.md)
    }
}
