import SwiftUI

/// Stands in for an era card on Home while Apple Music isn't connected: the
/// card's outline with grey blocks where its label, title, photos, listen
/// button and songs would be (see `MusicGate`).
struct EraCardSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SkeletonBlock(width: 92, height: 20, radius: 0)

            VStack(alignment: .leading, spacing: 10) {
                SkeletonBlock(width: 260, height: 34)
                SkeletonBlock(width: 170, height: 34)
            }

            SkeletonBlock(height: 300, radius: Theme.Radius.photo)

            SkeletonBlock(width: 150, height: 48, radius: 24)

            VStack(alignment: .leading, spacing: 14) {
                ForEach(0..<4, id: \.self) { _ in
                    HStack(spacing: Theme.AppleMusic.artworkSpacing) {
                        SkeletonBlock(
                            width: Theme.AppleMusic.artworkSide,
                            height: Theme.AppleMusic.artworkSide,
                            radius: Theme.AppleMusic.artworkCorner
                        )
                        VStack(alignment: .leading, spacing: 8) {
                            SkeletonBlock(width: 180, height: 14)
                            SkeletonBlock(width: 110, height: 12)
                        }
                    }
                }
            }

            SkeletonBlock(width: 120, height: 26)
                .frame(maxWidth: .infinity)
        }
        .skeletonShimmer()
        .padding(.horizontal, 14)
        .padding(.top, 18)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                    .fill(Theme.card.opacity(0.6))
                RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                    .strokeBorder(Theme.line.opacity(0.25), lineWidth: Theme.Stroke.bold)
            }
        }
        .accessibilityHidden(true)
    }
}

#Preview {
    ScrollView {
        EraCardSkeleton()
            .padding(12)
    }
    .background(Theme.paper)
}
