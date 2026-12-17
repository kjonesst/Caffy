import SwiftUI

/// What sits below the oldest era, on Home and at the foot of the Library
/// river: a face-down print to tap for Rediscover, and a note that this is
/// where the photos begin. With only some photos shared, it offers more.
struct EraEndCard: View {
    /// Whether there's another era to jump to. Without one, only the note shows.
    let canRediscover: Bool
    let rediscover: () -> Void

    /// `nil` in previews.
    @Environment(PermissionsManager.self) private var permissions: PermissionsManager?
    @Environment(\.openURL) private var openURL

    /// The print's tilt, in degrees, like a loose print on the page.
    private static let tilt = -3.0

    var body: some View {
        VStack(spacing: 22) {
            if canRediscover {
                Button(action: rediscover) {
                    print
                }
                .buttonStyle(PrintPressStyle(tilt: Self.tilt))
                .accessibilityLabel("Rediscover an era")
                .accessibilityHint("Jumps to a random era from your past")
            }

            VStack(spacing: 10) {
                Text("That's where your photos begin.")
                    .font(Theme.mono(12))
                    .foregroundStyle(Theme.softInk)
                    .multilineTextAlignment(.center)

                if permissions?.photos == .limited {
                    Button {
                        openURL(PermissionsManager.settingsURL)
                    } label: {
                        Text("Add more photos →")
                            .font(Theme.mono(12, medium: true))
                            .foregroundStyle(Theme.ink)
                            .frame(minHeight: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens Caffy's page in the Settings app")
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
        .padding(.bottom, 8)
    }

    /// The back of a print: plain paper, taped down, with the shuffle mark.
    private var print: some View {
        VStack(spacing: 12) {
            Image(systemName: "shuffle")
                .font(.system(size: 30, weight: .semibold))
            Text("Rediscover an era")
                .font(Theme.display(20, weight: .heavy))
                .tracking(-0.4)
        }
        .foregroundStyle(Theme.ink)
        .frame(width: 232, height: 176)
        .background {
            ZStack {
                Theme.hairline
                Image("PaperGrain")
                    .resizable(resizingMode: .tile)
            }
            .accessibilityHidden(true)
        }
        .clipShape(.rect(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Theme.cream, lineWidth: 6)
        }
        .compositingGroup()
        .shadow(color: Theme.shadow.opacity(0.3), radius: 8, y: 6)
        .overlay(alignment: .top) {
            EraPalette.rust.tape
                .frame(width: 72, height: 22)
                .rotationEffect(.degrees(6))
                .offset(y: -10)
                .accessibilityHidden(true)
        }
        .contentShape(.rect)
    }
}

/// Tilts the print, and lifts it a little straighter while pressed.
private struct PrintPressStyle: ButtonStyle {
    let tilt: Double

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .rotationEffect(.degrees(configuration.isPressed ? tilt / 2 : tilt))
            .animation(.spring(duration: 0.25, bounce: 0.3), value: configuration.isPressed)
    }
}

#Preview {
    ScrollView {
        EraEndCard(canRediscover: true) {}
    }
    .background(Theme.cream)
}
