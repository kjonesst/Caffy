import SwiftUI

/// One era on Home: its label, title, photo collage, and music.
struct EraCard: View {
    let era: Era
    /// The era's position counting from the oldest, starting at 1.
    let number: Int

    /// How many songs the card lists before "See all".
    private static let songLimit = 10

    @Environment(EraPresenter.self) private var presenter: EraPresenter?

    private var tag: String {
        guard era.isCurrent else { return String(localized: "Era \(number)") }
        let updated = era.playlist?.lastUpdated ?? .now
        if Calendar.current.isDateInToday(updated) {
            return String(localized: "Now · updated today")
        }
        let relative = updated.formatted(.relative(presentation: .named))
        return String(localized: "Now · updated \(relative)")
    }

    var body: some View {
        // A sync can delete this era while it's on screen. Draw nothing for
        // the one redraw before the list drops it (see `isLive`).
        if era.isLive {
            content
        }
    }

    @ViewBuilder
    private var content: some View {
        // Sorted once per update and shared by the collage and the songs.
        let moments = era.momentsNewestFirst

        VStack(alignment: .leading, spacing: 16) {
            Text(tag.uppercased())
                .font(Theme.label)
                .tracking(Theme.labelTracking * 2)
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(era.palette.ink)
                .foregroundStyle(era.palette.paper)

            Text(era.title)
                .font(Theme.displayXL)
                .lineHeight(.multiple(factor: 1.0))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)

            // The first five moments, newest first.
            EraCollage(moments: Array(moments.prefix(5)), tapeColor: era.palette.tape)

            EraListenButton(era: era, style: .pill(era.palette))

            let songs = era.songs(in: moments).map(\.song)
            SongList(songs: songs + era.appleMusicAdditions(besides: songs), limit: Self.songLimit) {
                presenter?.present(era)
            }

            // At the foot of the card, clear of the profile button that
            // floats over its top-right corner.
            Text(era.whenLabel)
                .font(Theme.eraDate(30))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 14)
        .padding(.top, 18)
        .padding(.bottom, 14)
        // Above the glass, below the card's content: the glass blurs away the
        // fine paper grain behind it, so the same grain is drawn again here,
        // and the icon's marker outline sits under the photos, so prints that
        // run past the card's edge stay on top of it. No offset shadow: it
        // would show through the see-through glass.
        .background {
            ZStack {
                Image("PaperGrain")
                    .resizable(resizingMode: .tile)
                    .clipShape(.rect(cornerRadius: Theme.Radius.lg, style: .continuous))
                RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                    .strokeBorder(Theme.line, lineWidth: Theme.Stroke.bold)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        // Tinted Liquid Glass in the era's colour, for the edge highlights and depth.
        .glassEffect(.regular.tint(era.palette.paper.opacity(0.8)), in: .rect(cornerRadius: Theme.Radius.lg, style: .continuous))
        .foregroundStyle(era.palette.ink)
        // A tap anywhere on the card opens its sheet. The listen pill and
        // "See all" are buttons, so they take their own taps first.
        .contentShape(.rect)
        .onTapGesture { presenter?.present(era) }
        .accessibilityAction(named: "Open era") { presenter?.present(era) }
    }
}
