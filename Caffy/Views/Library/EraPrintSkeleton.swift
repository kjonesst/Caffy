import SwiftUI

/// Stands in for an era's print on the Library river while Apple Music
/// isn't connected (see `MusicGate`). The same size as `EraPrint`.
struct EraPrintSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SkeletonBlock(height: 152, radius: Theme.Radius.photo)
                .padding([.top, .horizontal], 6)

            VStack(alignment: .leading, spacing: 6) {
                SkeletonBlock(width: 100, height: 14)
                SkeletonBlock(width: 56, height: 10)
            }
            .padding(.horizontal, 8)
            .padding(.top, 8)
            .padding(.bottom, 10)
        }
        .skeletonShimmer()
        .frame(width: 132, alignment: .leading)
        .sticker(Theme.card.opacity(0.6), radius: Theme.Radius.photo, line: Theme.line.opacity(0.25), shadow: .clear)
        .accessibilityHidden(true)
    }
}

#Preview {
    EraPrintSkeleton()
        .padding(40)
        .background(Theme.paper)
}
