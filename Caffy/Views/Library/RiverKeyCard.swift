import SwiftUI

/// Which genre each of the river's colours is, on a ticket stub like the
/// profile's receipt.
struct RiverKeyCard: View {
    /// The river's bands, biggest first with "Other" last.
    let bands: [GenreRiver.Band]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("CAFFY · YOUR RIVER")
                .font(Theme.caption)
                .tracking(0.8)
                .foregroundStyle(Theme.inkSoft)
                .accessibilityLabel("Your river's genres")
                .accessibilityAddTraits(.isHeader)

            // Scrolls only when large text makes the list too tall.
            ViewThatFits(in: .vertical) {
                rows
                ScrollView { rows }
                    .scrollBounceBehavior(.basedOnSize)
            }
        }
        .ticketStub()
        .accessibilityElement(children: .contain)
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(bands, id: \.name) { band in
                RiverKeyRow(name: band.name, colour: band.fill)
            }
        }
    }
}

/// One line of the card: a colour swatch and its genre.
private struct RiverKeyRow: View {
    let name: String
    let colour: Color

    @ScaledMetric(relativeTo: .footnote) private var swatchSide = 20.0

    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 5)
                .fill(colour)
                .strokeBorder(Theme.line, lineWidth: Theme.Stroke.thin)
                .frame(width: swatchSide, height: swatchSide)
            Text(name.uppercased())
                .font(Theme.label)
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
    }
}

#Preview {
    let mix = GenreRiver.EraMix(genreCounts: [
        "Trance": 9, "Chillout": 8, "Drum & bass": 7, "Singer/Songwriter": 6, "Folk": 5,
        "Pop rock": 4, "Progressive": 3, "Psychedelic": 2, "Jazz": 1
    ])
    RiverKeyCard(bands: GenreRiver(eras: [mix], notches: [200], height: 800).bands)
        .frame(maxWidth: 210)
        .padding()
        .background(Theme.paper)
}
