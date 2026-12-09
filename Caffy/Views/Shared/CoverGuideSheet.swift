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

    /// Small enough to sit beside the walkthrough, so the Open in Apple
    /// Music button stays on screen without scrolling.
    private static let photoSize = CGSize(width: 150, height: 150)
    private static let phoneWidth: CGFloat = 124

    @State private var showsAlbum = false

    /// The highlight photo as a taped-in print.
    private var photoPrint: some View {
        PhotoThumbnail(
            assetIdentifier: photoID,
            seed: era.title,
            size: Self.photoSize,
            showsIcon: false
        )
        .frame(width: Self.photoSize.width, height: Self.photoSize.height)
        .padding(6)
        .background(.white)
        .rotationEffect(.degrees(-2))
        .shadow(color: .black.opacity(0.18), radius: 10, y: 6)
        .contentShape(.rect)
    }

    var body: some View {
        let palette = era.palette
        let highlight = era.moments.first { $0.photoAssetIdentifier == photoID }

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Your playlist is in Apple Music")
                    .font(Theme.display(28, weight: .heavy, relativeTo: .title))
                    .tracking(-0.6)
                    .accessibilityAddTraits(.isHeader)

                Text("Give it this era's photo as its cover.")
                    .font(Theme.display(17))

                // The photo, with the steps acted out on a small phone beside it.
                HStack(alignment: .top, spacing: 12) {
                    photoColumn(highlight: highlight)
                        .frame(maxWidth: .infinity)
                    CoverWalkthrough(era: era, photoID: photoID, isInAlbum: isInAlbum, phoneWidth: Self.phoneWidth)
                        .frame(width: Self.phoneWidth + 24)
                }
                .padding(.top, 4)

                if isInAlbum {
                    Label {
                        Text("Caffy keeps every era's cover photo in the \(PhotoKitCoverAlbum.title) album in Photos.")
                            .font(Theme.mono(12))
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
                        .font(Theme.display(18, weight: .heavy))
                        .foregroundStyle(palette.paper)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(palette.ink, in: .capsule)
                }
                .buttonStyle(.plain)

                Button("Not now") { dismiss() }
                    .font(Theme.mono(13, medium: true))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .buttonStyle(.plain)

                Toggle("Don't show this again", isOn: Binding(
                    get: { !showsCoverGuide },
                    set: { showsCoverGuide = !$0 }
                ))
                .font(Theme.mono(12))
                .tint(palette.ink)
            }
            .padding(.horizontal, 22)
            .padding(.top, 28)
            .padding(.bottom, 20)
            .foregroundStyle(palette.ink)
        }
        .presentationDetents([.large])
        .presentationBackground(palette.paper)
        .sheet(isPresented: $showsAlbum) {
            CoverAlbumSheet(highlightID: photoID, palette: palette)
        }
    }

    /// The print, its date, and (when it's in the album) how to open the album.
    private func photoColumn(highlight: Moment?) -> some View {
        VStack(spacing: 8) {
            // In the album, the print opens it; otherwise it's just the photo.
            if isInAlbum {
                Button {
                    showsAlbum = true
                } label: {
                    photoPrint
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Show the \(PhotoKitCoverAlbum.title) album")
                .accessibilityHint("Shows every era's cover photo")
            } else {
                photoPrint
                    .accessibilityHidden(true)
            }

            if let highlight {
                Text(caption(for: highlight))
                    .font(Theme.handwritten(22))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if isInAlbum {
                Text("Tap the photo to see the \(PhotoKitCoverAlbum.title) album")
                    .font(Theme.mono(11))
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
