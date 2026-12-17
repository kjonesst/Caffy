import Lottie
import SwiftData
import SwiftUI
import UIKit

/// A small phone that acts out setting a playlist's cover in Apple Music:
/// ••• → Edit → the cover → Choose Photo → Collections → Caffinated → the
/// photo → Choose → ✓. Shown in `CoverGuideSheet` instead of written steps.
///
/// The animation is `CoverWalkthrough.json`, made by
/// `tools/cover-walkthrough/generate.py`. It plays one step (a marker) at a
/// time, in a loop, with that step's caption underneath. The era's own photo
/// is the one picked, its title is the playlist's, and its tape colour marks
/// each tap. A dot jumps to its step and stops there; a tap on the phone
/// carries on. With Reduce Motion, each step is a still frame instead.
struct CoverWalkthrough: View {
    let era: Era
    let photoID: String
    /// The photo is in the cover album, so the walkthrough goes through it.
    /// Otherwise it shows finding the photo in the whole library.
    let isInAlbum: Bool
    /// The phone's width; it's twice as tall.
    var phoneWidth: CGFloat = 150

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var stepIndex = 0
    /// A dot was tapped: stay on its step rather than moving on.
    @State private var isHeld = false
    @State private var isOnScreen = false
    @State private var photo: CGImage?

    private static let animation = LottieAnimation.named("CoverWalkthrough")

    /// The markers the animation file has, so tests can check every step's
    /// marker exists. Empty if the file is missing or won't load.
    static var markerNames: [String] { animation?.markerNames ?? [] }
    private static let bezel: CGFloat = 4
    private static let screenCorner: CGFloat = 20

    /// One step of the walkthrough: the marker that plays it, the still frame
    /// shown with Reduce Motion, and its caption.
    struct Step: Equatable {
        let marker: String
        let stillMarker: String
        let caption: String
    }

    static func steps(isInAlbum: Bool) -> [Step] {
        let openMenu = Step(marker: "step1", stillMarker: "step1Key", caption: String(localized: "Tap ••• then Edit"))
        let choosePhoto = Step(
            marker: "step2", stillMarker: "step2Key", caption: String(localized: "Tap the cover, then Choose Photo")
        )
        guard isInAlbum else {
            return [
                openMenu,
                choosePhoto,
                Step(marker: "noAlbum", stillMarker: "noAlbumKey", caption: String(localized: "Find this photo by its date, and tap it")),
                Step(marker: "step4Choose", stillMarker: "step4Key", caption: String(localized: "Tap Choose, then ✓"))
            ]
        }
        return [
            openMenu,
            choosePhoto,
            Step(marker: "step3", stillMarker: "step3Key", caption: String(localized: "Open Collections, then \(PhotoKitCoverAlbum.title)")),
            Step(marker: "step4", stillMarker: "step4Key", caption: String(localized: "Pick this photo, Choose, then ✓"))
        ]
    }

    private var steps: [Step] { Self.steps(isInAlbum: isInAlbum) }
    private var step: Step { steps[stepIndex] }

    private var playbackMode: LottiePlaybackMode {
        if reduceMotion {
            return .paused(at: .marker(step.stillMarker))
        }
        guard isOnScreen, scenePhase == .active else { return .paused(at: .currentFrame) }
        return .playing(.marker(step.marker, loopMode: .playOnce))
    }

    var body: some View {
        VStack(spacing: 8) {
            phone
            // Room for two lines, so the dots don't jump as captions change.
            Text(step.caption)
                .font(Theme.display(phoneWidth < 150 ? 14 : 16))
                .multilineTextAlignment(.center)
                .lineLimit(2, reservesSpace: true)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, alignment: .top)
                .id(step.caption)
                .transition(.opacity)
                .animation(.easeInOut(duration: 0.2), value: stepIndex)
            dots
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(CoverGuideSheet.writtenSteps(isInAlbum: isInAlbum).joined(separator: " "))
        .accessibilityValue(String(localized: "Showing step \(stepIndex + 1) of \(steps.count): \(step.caption)"))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: show(stepIndex + 1)
            case .decrement: show(stepIndex - 1)
            @unknown default: break
            }
        }
        .onAppear { isOnScreen = true }
        .onDisappear { isOnScreen = false }
        .task(id: photoID) {
            photo = await Self.squarePhoto(photoID)
        }
    }

    private var phone: some View {
        LottieView(animation: Self.animation)
            .imageProvider(CoverImageProvider(image: photo ?? Self.placeholder(era.palette)))
            .textProvider(WalkthroughText(playlistTitle: era.title, albumTitle: PhotoKitCoverAlbum.title))
            .fontProvider(WalkthroughFonts())
            .valueProvider(ColorValueProvider(era.palette.solidTape.lottieColor), for: AnimationKeypath(keypath: "**.AccentFill.Color"))
            .valueProvider(ColorValueProvider(era.palette.solidTape.lottieColor), for: AnimationKeypath(keypath: "**.AccentStroke.Color"))
            // Reduce Motion is handled here, with still frames per step.
            .configuration(LottieConfiguration(reducedMotionOption: .standardMotion))
            .playbackMode(playbackMode)
            .animationDidFinish { completed in
                guard completed, !isHeld, !reduceMotion else { return }
                stepIndex = (stepIndex + 1) % steps.count
            }
            .resizable()
            .frame(width: phoneWidth, height: phoneWidth * 2)
            .clipShape(.rect(cornerRadius: Self.screenCorner, style: .continuous))
            .padding(Self.bezel)
            .background(era.palette.ink, in: .rect(cornerRadius: Self.screenCorner + Self.bezel, style: .continuous))
            .shadow(color: .black.opacity(0.18), radius: 10, y: 6)
            .contentShape(.rect)
            .onTapGesture {
                // Carry on from a held step.
                guard isHeld else { return }
                isHeld = false
                stepIndex = (stepIndex + 1) % steps.count
            }
            .frame(maxWidth: .infinity)
    }

    private var dots: some View {
        HStack(spacing: 0) {
            ForEach(steps.indices, id: \.self) { index in
                Button {
                    show(index)
                } label: {
                    Circle()
                        .fill(era.palette.ink.opacity(index == stepIndex ? 1 : 0.25))
                        .frame(width: 8, height: 8)
                        .frame(width: 28, height: 28)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .animation(.easeOut(duration: 0.2), value: stepIndex)
    }

    /// Jumps to a step and stays there until the phone is tapped.
    private func show(_ index: Int) {
        guard steps.indices.contains(index) else { return }
        isHeld = true
        stepIndex = index
    }

    // MARK: - The photo

    /// The era's photo, cropped square to fit the animation's photo tiles.
    private static func squarePhoto(_ photoID: String) async -> CGImage? {
        let pixels = CGSize(width: 300, height: 300)
        guard let image = await PhotoThumbnailLoader.shared.image(for: photoID, pixelSize: pixels)?.cgImage else {
            return nil
        }
        let side = min(image.width, image.height)
        let crop = CGRect(x: (image.width - side) / 2, y: (image.height - side) / 2, width: side, height: side)
        return image.cropping(to: crop) ?? image
    }

    /// A plain tile in the era's tape colour, until (or if) the photo loads.
    private static func placeholder(_ palette: EraPalette) -> CGImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8), format: format).image { context in
            UIColor(palette.solidTape).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }.cgImage
    }
}

// MARK: - Lottie providers

/// Gives every photo in the animation the era's photo.
private struct CoverImageProvider: AnimationImageProvider, Equatable {
    let image: CGImage?

    var cacheEligible: Bool { false }

    func imageForAsset(asset: ImageAsset) -> CGImage? {
        image
    }
}

/// Puts the era's title on the playlist (without the date its real name ends
/// with, which wouldn't fit), and the cover album's name on its tile.
private final class WalkthroughText: AnimationKeypathTextProvider, Equatable {
    let playlistTitle: String
    let albumTitle: String

    init(playlistTitle: String, albumTitle: String) {
        self.playlistTitle = playlistTitle
        self.albumTitle = albumTitle
    }

    func text(for keypath: AnimationKeypath, sourceText: String) -> String? {
        switch keypath.keys.last {
        case "PlaylistTitle": playlistTitle
        case "AlbumTitle": albumTitle
        default: sourceText
        }
    }

    static func == (lhs: WalkthroughText, rhs: WalkthroughText) -> Bool {
        lhs.playlistTitle == rhs.playlistTitle && lhs.albumTitle == rhs.albumTitle
    }
}

/// The animation's two fonts, "CaffyDisplay" and "CaffyDisplayBold", as
/// Bricolage Grotesque (registered by `Theme.registerFonts()`).
private struct WalkthroughFonts: AnimationFontProvider, Equatable {
    func fontFor(family: String, size: CGFloat) -> CTFont? {
        let weight: UIFont.Weight = family.hasSuffix("Bold") ? .bold : .medium
        let descriptor = UIFontDescriptor(fontAttributes: [.family: "Bricolage Grotesque"])
            .addingAttributes([.traits: [UIFontDescriptor.TraitKey.weight: weight]])
        let font = UIFont(descriptor: descriptor, size: size)
        // Falls back to the system font if Bricolage isn't registered.
        let resolved = font.familyName == "Bricolage Grotesque" ? font : UIFont.systemFont(ofSize: size, weight: weight)
        return resolved as CTFont
    }
}

private extension Color {
    var lottieColor: LottieColor {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        UIColor(self).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return LottieColor(r: red, g: green, b: blue, a: alpha)
    }
}

#Preview("In the album", traits: .sampleData) {
    @Previewable @Query var eras: [Era]
    if let era = eras.first {
        CoverWalkthrough(era: era, photoID: "", isInAlbum: true)
            .padding()
            .background(era.palette.paper)
    }
}

#Preview("Not in the album", traits: .sampleData) {
    @Previewable @Query var eras: [Era]
    if let era = eras.first {
        CoverWalkthrough(era: era, photoID: "", isInAlbum: false)
            .padding()
            .background(era.palette.paper)
    }
}
