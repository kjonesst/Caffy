import SwiftUI

/// Shown once after an era's playlist is first published: the era's
/// highlight photo, and how to make it the playlist's cover.
///
/// Apps can't set a playlist's cover (MusicKit has no way to), so the user
/// does it in Apple Music in a few taps. The photo is normally waiting in
/// the "Caffinated" album (`CoverAlbum`), which the steps point to; if it
/// couldn't be added there, its date and place help find it instead.
struct CoverGuideSheet: View {
    let era: Era
    let playlistURL: URL
    /// The photo to use as the cover (`EraPublisher.ListenResult.coverPhotoID`).
    let photoID: String
    /// The photo is in the cover album.
    let isInAlbum: Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @AppStorage("showsCoverGuide") private var showsCoverGuide = true

    /// Side margins, and the gap between the photo and the walkthrough.
    private static let margin: CGFloat = 18
    private static let gap: CGFloat = 10
    /// The walkthrough's share of the row; the photo takes the rest.
    private static let phoneShare: CGFloat = 0.46
    /// The phone's bezel and shadow need this much beside the screen.
    private static let phoneInset: CGFloat = 24

    @State private var showsAlbum = false

    /// The highlight photo as a taped-in print, `side` points square.
    private func photoPrint(side: CGFloat) -> some View {
        PhotoThumbnail(
            assetIdentifier: photoID,
            seed: era.title,
            size: CGSize(width: side, height: side),
            showsIcon: false
        )
        .frame(width: side, height: side)
        .padding(6)
        .background(Theme.card)
        .overlay { Rectangle().strokeBorder(Theme.line, lineWidth: Theme.Stroke.thin) }
        .stickerShadow()
        .rotationEffect(.degrees(-2))
        .contentShape(.rect)
    }

    var body: some View {
        let palette = era.palette
        let highlight = era.moments.first { $0.photoAssetIdentifier == photoID }

        GeometryReader { proxy in
            // The photo and the phone fill the row: the phone takes its share,
            // the print the rest (less its frame).
            let rowWidth = max(0, proxy.size.width - Self.margin * 2)
            let phoneColumn = (rowWidth * Self.phoneShare).rounded(.down)
            let phoneWidth = min(180, phoneColumn - Self.phoneInset)
            let photoSide = min(240, rowWidth - phoneColumn - Self.gap - 14)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Your playlist is in Apple Music")
                        .font(Theme.text(24, weight: .bold, relativeTo: .title))
                        .accessibilityAddTraits(.isHeader)

                    Text("Give it this era's photo as its cover.")
                        .font(Theme.text(17))

                    // Free space goes above and below the visuals, so on a tall
                    // phone they sit lower, nearer eye level.
                    Spacer(minLength: 8)

                    // The photo, with the steps acted out on a phone beside it.
                    HStack(alignment: .top, spacing: Self.gap) {
                        photoColumn(highlight: highlight, side: photoSide)
                            .frame(maxWidth: .infinity)
                        CoverWalkthrough(era: era, photoID: photoID, isInAlbum: isInAlbum, phoneWidth: phoneWidth)
                            .frame(width: phoneColumn)
                    }

                    Spacer(minLength: 8)

                    if isInAlbum {
                        Label {
                            Text("Caffy keeps every era's cover photo in the \(PhotoKitCoverAlbum.title) album in Photos.")
                                .font(Theme.caption)
                                .fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: "photo.stack")
                        }
                    }

                    Button {
                        dismiss()
                        openURL(playlistURL)
                    } label: {
                        Text("Open in Apple Music")
                            .font(Theme.text(18, weight: .bold))
                            .foregroundStyle(Theme.onRecordRed)
                            .frame(maxWidth: .infinity, minHeight: 56)
                    }
                    .buttonStyle(.sticker(.primary))

                    Button("Not now") { dismiss() }
                        .font(Theme.label)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .buttonStyle(.plain)

                    Toggle("Don't show this again", isOn: Binding(
                        get: { !showsCoverGuide },
                        set: { showsCoverGuide = !$0 }
                    ))
                    .font(Theme.caption)
                    // Teal for a selected state, so it shows on light and dark eras.
                    .tint(Theme.sleeveTeal)
                }
                .padding(.horizontal, Self.margin)
                .padding(.top, 28)
                .padding(.bottom, 20)
                // At least the sheet's height, so the spacers can share the
                // free space; at large text sizes it scrolls instead.
                .frame(minHeight: proxy.size.height, alignment: .top)
                .foregroundStyle(palette.ink)
            }
        }
        .presentationDetents([.large])
        .presentationBackground(palette.paper)
        .sheet(isPresented: $showsAlbum) {
            CoverAlbumSheet(highlightID: photoID, palette: palette)
        }
    }

    /// The print, its date, and (when it's in the album) how to open the album.
    private func photoColumn(highlight: Moment?, side: CGFloat) -> some View {
        VStack(spacing: 8) {
            // In the album, the print opens it; otherwise it's just the photo.
            if isInAlbum {
                Button {
                    showsAlbum = true
                } label: {
                    photoPrint(side: side)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Show the \(PhotoKitCoverAlbum.title) album")
                .accessibilityHint("Shows every era's cover photo")
            } else {
                photoPrint(side: side)
                    .accessibilityHidden(true)
            }

            if let highlight {
                Text(caption(for: highlight))
                    .font(Theme.eraDate(22))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if isInAlbum {
                Text("Tap the photo to see the \(PhotoKitCoverAlbum.title) album")
                    .font(Theme.caption)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .opacity(0.8)
            }
        }
        .padding(.top, 8)
    }

    /// The steps in words, which VoiceOver reads for `CoverWalkthrough`.
    static func writtenSteps(isInAlbum: Bool) -> [String] {
        var steps = [
            String(localized: "1. Tap Open in Apple Music below."),
            String(localized: "2. In the playlist, tap ••• and then Edit.")
        ]
        if isInAlbum {
            steps.append(String(localized: "3. Tap the cover and choose Choose Photo."))
            steps.append(String(localized: "4. Open Collections, then \(PhotoKitCoverAlbum.title), and pick this photo."))
        } else {
            steps.append(String(localized: "3. Tap the cover, choose Choose Photo, and pick this photo."))
        }
        return steps
    }

    /// "Taken 14 Sep 2026 · Fremantle", for spotting it in the photo picker.
    private func caption(for moment: Moment) -> String {
        let date = moment.date.formatted(.dateTime.day().month(.abbreviated).year())
        if let place = moment.place?.name {
            return String(localized: "Taken \(date) · \(place)")
        }
        return String(localized: "Taken \(date)")
    }
}
