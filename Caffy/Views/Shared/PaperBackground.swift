import SwiftUI

/// Warm paper with a fine grain, tiled so it scrolls with the content.
struct PaperBackground: View {
    var body: some View {
        Theme.paper
            .overlay {
                Image("PaperGrain")
                    .resizable(resizingMode: .tile)
            }
            // Runs past both ends so the grain continues under the status bar
            // and when the content is pulled past its edge.
            .padding(.vertical, -400)
            .accessibilityHidden(true)
    }
}

/// Black card stock: the icon's vinyl black with light mottling, specks and
/// short fibres (`PaperGrainDark`, a seamless tile), for the night look.
struct NightPaperBackground: View {
    var body: some View {
        Theme.Night.paper
            .overlay {
                Image("PaperGrainDark")
                    .resizable(resizingMode: .tile)
            }
            .padding(.vertical, -400)
            .accessibilityHidden(true)
    }
}
