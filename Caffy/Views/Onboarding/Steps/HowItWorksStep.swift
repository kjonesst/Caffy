import SwiftUI

/// Step 3: connect, match, playlists, and a reminder that you listen in
/// Apple Music.
struct HowItWorksStep: View {
    @Environment(OnboardingModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        OnboardingLayout(
            title: OnboardingCopy.HowItWorks.title,
            message: OnboardingCopy.HowItWorks.message,
            visualMinHeight: 150,
            primary: OnboardingAction(title: OnboardingCopy.Common.next, systemImage: "arrow.right", action: model.next)
        ) {
            MomentEquationVisual()
        } content: {
            HowItWorksStepList(points: OnboardingCopy.HowItWorks.points)
            ListenElsewhereNote()
                .padding(.top, 6)
        }
    }
}

// MARK: - Visual

/// A photo and a song from the same moment add up to a playlist.
/// Decorative: the steps below say the same thing in words.
private struct MomentEquationVisual: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = OnboardingStyle.palette(for: colorScheme)

        // Full size fits a 390 pt screen; smaller phones get the compact row.
        ViewThatFits(in: .horizontal) {
            equation(printWidth: 78, tileWidth: 100, palette: palette)
            equation(printWidth: 62, tileWidth: 84, palette: palette)
        }
        .padding(.horizontal, OnboardingStyle.horizontalPadding)
        // The captions are part of the picture, so they don't grow with text size.
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityHidden(true)
    }

    private func equation(printWidth: Double, tileWidth: Double, palette: OnboardingStyle.Palette) -> some View {
        HStack(spacing: 8) {
            MomentPrint(
                seed: "Bondi Beach",
                icon: "photo",
                caption: OnboardingCopy.HowItWorks.photoTime,
                width: printWidth
            )
            .rotationEffect(.degrees(-5))

            Image(systemName: "plus")
                .font(.system(size: 11, weight: .heavy))
                .foregroundStyle(palette.title)
                .frame(width: 24, height: 24)
                .background(palette.accent.opacity(0.14), in: .circle)

            MomentPrint(
                seed: "Golden Hour",
                icon: "music.note",
                caption: OnboardingCopy.HowItWorks.songTime,
                width: printWidth
            )
            .rotationEffect(.degrees(4))

            Image(systemName: "arrow.right")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(palette.title)

            PlaylistTile(width: tileWidth)
        }
    }
}

/// A cream print with a square picture and a time stamp under it.
private struct MomentPrint: View {
    let seed: String
    let icon: String
    let caption: LocalizedStringResource
    let width: Double

    var body: some View {
        let inner = width - 12

        VStack(spacing: 6) {
            BurstArtworkView(artwork: .placeholder(seed: seed), iconSymbol: icon, iconSize: inner * 0.3)
                .frame(width: inner, height: inner)
                .clipShape(.rect(cornerRadius: 6))
            Text(caption)
                .font(Theme.mono(9))
                .tracking(0.7)
                .foregroundStyle(Theme.softInk)
                .lineLimit(1)
        }
        .padding(EdgeInsets(top: 6, leading: 6, bottom: 8, trailing: 6))
        .background(Theme.cream, in: .rect(cornerRadius: 10))
        .compositingGroup()
        .shadow(color: Theme.shadow.opacity(0.18), radius: 9, y: 8)
    }
}

/// The playlist the moment becomes: a four-up cover, its name and two track lines.
private struct PlaylistTile: View {
    let width: Double

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = OnboardingStyle.palette(for: colorScheme)
        let inner = width - 16

        VStack(alignment: .leading, spacing: 6) {
            Grid(horizontalSpacing: 3, verticalSpacing: 3) {
                GridRow {
                    cover("Lisbon Tram")
                    cover("Alfama")
                }
                GridRow {
                    cover("Sintra")
                    cover("Belém")
                }
            }
            .frame(width: inner, height: inner * 0.64)

            Text(OnboardingCopy.HowItWorks.playlistName)
                .font(Theme.display(11, weight: .heavy))
                .tracking(-0.1)
                .foregroundStyle(palette.title)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            Capsule()
                .fill(palette.title.opacity(0.4))
                .frame(width: inner * 0.8, height: 5)
            Capsule()
                .fill(palette.title.opacity(0.2))
                .frame(width: inner * 0.56, height: 5)
        }
        .padding(8)
        .background {
            RoundedRectangle(cornerRadius: 18)
                .fill(palette.base)
                .overlay {
                    RoundedRectangle(cornerRadius: 18).fill(palette.accent.opacity(0.14))
                }
                .shadow(color: Theme.shadow.opacity(0.18), radius: 12, y: 10)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 18).strokeBorder(palette.faint, lineWidth: 1)
        }
    }

    private func cover(_ seed: String) -> some View {
        BurstArtworkView(artwork: .placeholder(seed: seed))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(.rect(cornerRadius: 6))
    }
}

// MARK: - Steps

/// The three points as numbered steps, joined by a dashed line.
private struct HowItWorksStepList: View {
    let points: [OnboardingPointContent]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(points.enumerated()), id: \.element.id) { index, point in
                HowItWorksStepRow(
                    number: index + 1,
                    content: point,
                    isFirst: index == 0,
                    isLast: index == points.count - 1
                )
            }
        }
    }
}

private struct HowItWorksStepRow: View {
    let number: Int
    let content: OnboardingPointContent
    let isFirst: Bool
    let isLast: Bool

    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .body) private var badgeSize = 36.0
    @ScaledMetric(relativeTo: .body) private var textTop = 6.0

    var body: some View {
        let palette = OnboardingStyle.palette(for: colorScheme)

        HStack(alignment: .top, spacing: 14) {
            badge(palette: palette)

            VStack(alignment: .leading, spacing: 3) {
                Text(content.title)
                    .font(Theme.display(OnboardingStyle.pointTitleSize, weight: .bold, relativeTo: .headline))
                    .tracking(-0.2)
                    .foregroundStyle(palette.title)
                Text(content.detail)
                    .font(Theme.display(OnboardingStyle.pointDetailSize, relativeTo: .subheadline))
                    .foregroundStyle(palette.body)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, textTop)
            .padding(.bottom, isLast ? 0 : OnboardingStyle.pointSpacing)
        }
        // The line runs from under this badge to the top of the next one.
        .background(alignment: .topLeading) {
            if !isLast {
                DashedLine()
                    .stroke(palette.title.opacity(0.25), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [3, 3]))
                    .frame(width: 1.5)
                    .padding(.top, badgeSize + 4)
                    .padding(.bottom, 4)
                    .padding(.leading, badgeSize / 2 - 0.75)
            }
        }
        // VoiceOver reads the title and detail together; the list order gives the number.
        .accessibilityElement(children: .combine)
    }

    private func badge(palette: OnboardingStyle.Palette) -> some View {
        Text(verbatim: String(format: "%02d", number))
            .font(Theme.mono(12, medium: true))
            .foregroundStyle(isFirst ? palette.buttonLabel : palette.title)
            .frame(width: badgeSize, height: badgeSize)
            .background {
                if isFirst {
                    Circle().fill(palette.buttonFill)
                } else {
                    Circle().strokeBorder(palette.title, lineWidth: 1.5)
                }
            }
            .accessibilityHidden(true)
    }
}

private struct DashedLine: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        }
    }
}

// MARK: - Footnote

/// A soft card reminding you that listening happens in Apple Music.
private struct ListenElsewhereNote: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = OnboardingStyle.palette(for: colorScheme)

        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "arrow.up.forward.app")
                .accessibilityHidden(true)
            Text(OnboardingCopy.HowItWorks.footnote)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(Theme.display(14, relativeTo: .footnote))
        .foregroundStyle(palette.body)
        .padding(.vertical, 12)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.card, in: .rect(cornerRadius: OnboardingStyle.statusCardCorner))
        .accessibilityElement(children: .combine)
    }
}

#Preview("Light", traits: .onboarding) {
    OnboardingView(startingAt: .howItWorks)
}

#Preview("Dark", traits: .onboarding) {
    OnboardingView(startingAt: .howItWorks)
        .preferredColorScheme(.dark)
}

#Preview("Largest text", traits: .onboarding) {
    OnboardingView(startingAt: .howItWorks)
        .dynamicTypeSize(.accessibility3)
}
