import SwiftUI

/// Step 2: one idea. Your photos and your music live in separate apps.
///
/// The headline leads. Then the two cards are dealt in under it, one from each
/// side, and the broken link shows between them. Coming back with Back shows
/// them already in place.
struct ProblemStep: View {
    @Environment(OnboardingModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var cardsLanded = 0
    @State private var linkShown = false

    var body: some View {
        OnboardingLayout(
            title: OnboardingCopy.Problem.title,
            message: OnboardingCopy.Problem.message,
            visualStyle: .belowTitle,
            primary: OnboardingAction(title: OnboardingCopy.Common.next, systemImage: "arrow.right", action: model.next)
        ) {
            SeparateAppsVisual(cardsLanded: cardsLanded, linkShown: linkShown)
        }
        .onAppear {
            guard model.direction == .backward else { return }
            cardsLanded = 2
            linkShown = true
        }
        .task { await dealCards() }
    }

    private func dealCards() async {
        guard !linkShown else { return }
        if reduceMotion {
            withAnimation(.easeOut(duration: 0.3)) {
                cardsLanded = 2
                linkShown = true
            }
            return
        }
        do {
            // The step slides in first, and the headline gets a moment alone.
            try await Task.sleep(for: .seconds(0.55))
            withAnimation(OnboardingStyle.throwAnimation) { cardsLanded = 1 }
            try await Task.sleep(for: .seconds(0.18))
            withAnimation(OnboardingStyle.throwAnimation) { cardsLanded = 2 }
            try await Task.sleep(for: .seconds(0.4))
            withAnimation(.easeOut(duration: 0.3)) { linkShown = true }
        } catch {
            // Left the step partway through.
        }
    }
}

// MARK: - Visual

/// Sizes for the two app cards.
private enum SeparateAppsStyle {
    static let maxWidth = 360.0
    static let cardCorner = 18.0
    static let cardPadding = 12.0
    static let photosTilt = -4.0
    static let musicTilt = 3.0
    static let gapWidth = 40.0
    static let thumbCorner = 6.0
    static let coverSize = 40.0
    static let rowSpacing = 6.0
    /// The system font at the sizes of Apple Music's own lists, so the card
    /// reads as that app and not as Caffy.
    static let titleFont = Font.system(size: 17)
    static let artistFont = Font.system(size: 13)
    static let captionFont = Font.custom(Theme.Weight.medium.rawValue, fixedSize: 11)
    static let photos = [StarterPhoto.noodles, StarterPhoto.latte, StarterPhoto.cake, StarterPhoto.window]
    static let songCount = 3
}

/// A Photos card and a Music card, with a broken link between them. The
/// cards are decorative, so their sizes stay fixed at every text size.
private struct SeparateAppsVisual: View {
    let cardsLanded: Int
    let linkShown: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.topCovers) private var topCovers

    var body: some View {
        let palette = OnboardingStyle.palette(for: colorScheme)

        HStack(spacing: 0) {
            AppCard(app: .photos) {
                Grid(horizontalSpacing: 5, verticalSpacing: 5) {
                    GridRow { thumb(0); thumb(1) }
                    GridRow { thumb(2); thumb(3) }
                }
                caption(OnboardingCopy.Problem.photosCaption, symbol: "mappin.circle.fill")
            }
            .thrown(isLanded: cardsLanded >= 1, restingAngle: SeparateAppsStyle.photosTilt)

            BrokenLink(color: palette.accent)
                .frame(width: SeparateAppsStyle.gapWidth)
                .opacity(linkShown ? 1 : 0)

            AppCard(app: .music) {
                VStack(alignment: .leading, spacing: SeparateAppsStyle.rowSpacing) {
                    ForEach(0..<SeparateAppsStyle.songCount, id: \.self) { index in
                        albumRow(topCovers[index])
                    }
                }
                caption(OnboardingCopy.Problem.musicCaption, symbol: "clock")
            }
            .thrown(isLanded: cardsLanded >= 2, restingAngle: SeparateAppsStyle.musicTilt, from: .trailing)
        }
        .frame(maxWidth: SeparateAppsStyle.maxWidth)
        .padding(.horizontal, OnboardingStyle.horizontalPadding)
        .padding(.vertical, 16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(OnboardingCopy.Problem.visualLabel))
        .accessibilityAddTraits(.isImage)
    }

    private func thumb(_ index: Int) -> some View {
        StarterPicture(image: SeparateAppsStyle.photos[index])
            .aspectRatio(1, contentMode: .fit)
            .clipShape(.rect(cornerRadius: SeparateAppsStyle.thumbCorner))
    }

    /// An album with its real title and artist. The made-up covers, which only
    /// show until Apple's chart arrives, have lines in their place.
    private func albumRow(_ cover: AlbumCover) -> some View {
        HStack(spacing: 8) {
            StarterPicture(image: cover.image)
                .frame(width: SeparateAppsStyle.coverSize, height: SeparateAppsStyle.coverSize)
                .clipShape(.rect(cornerRadius: 4))
            if let names = cover.names {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: names.title)
                        .font(SeparateAppsStyle.titleFont)
                        .foregroundStyle(Theme.ink)
                    Text(verbatim: names.artist)
                        .font(SeparateAppsStyle.artistFont)
                        .foregroundStyle(Theme.inkSoft)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 7) {
                    Capsule().fill(Theme.ink.opacity(0.7)).frame(height: 6)
                    Capsule().fill(Theme.ink.opacity(0.25)).frame(height: 5).padding(.trailing, 24)
                }
            }
        }
        // The same height either way, so the card doesn't move when names arrive.
        .frame(height: SeparateAppsStyle.coverSize)
    }

    private func caption(_ text: LocalizedStringResource, symbol: String) -> some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: symbol)
        }
        .font(SeparateAppsStyle.captionFont)
        .foregroundStyle(Theme.inkSoft)
        .lineLimit(1)
    }
}

/// A printed card standing in for an app.
private struct AppCard<Content: View>: View {
    let app: StarterApp
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            StarterAppLabel(app: app)
            content
        }
        .padding(SeparateAppsStyle.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sticker(Theme.card, radius: SeparateAppsStyle.cardCorner)
    }
}

/// A dashed line with a gap in the middle: the missing connection.
private struct BrokenLink: View {
    let color: Color

    var body: some View {
        HStack(spacing: 8) {
            dashes
            dashes
        }
        .frame(maxWidth: .infinity)
    }

    private var dashes: some View {
        HStack(spacing: 3) {
            ForEach(0..<2, id: \.self) { _ in
                Capsule().fill(color).frame(width: 5, height: 2)
            }
        }
    }
}

#Preview("Light", traits: .onboarding) {
    OnboardingView(startingAt: .problem)
}

#Preview("Dark", traits: .onboarding) {
    OnboardingView(startingAt: .problem)
        .preferredColorScheme(.dark)
}

#Preview("Largest text", traits: .onboarding) {
    OnboardingView(startingAt: .problem)
        .dynamicTypeSize(.accessibility3)
}
