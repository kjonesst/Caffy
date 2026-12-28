import SwiftUI
import UIKit

/// Caffy's paper screens are always light, so their status bar must stay
/// dark even when the phone is in dark mode. Pinning the window's root view
/// controller to light does that (the status bar follows it), and also
/// reaches sheets presented from it. The window itself isn't pinned, so it
/// still knows the phone's own setting. The song lists need that: they are
/// drawn as a piece of Apple Music and follow its light and dark colours. So
/// the window's setting is passed down as `deviceColorScheme`, live.
extension EnvironmentValues {
    /// The phone's own light or dark setting, even inside `paperAppearance()`.
    @Entry var deviceColorScheme: ColorScheme = .light
}

extension View {
    /// Shows the view in light appearance, so the status bar stays dark on
    /// the paper, and passes the phone's own setting down as
    /// `deviceColorScheme`.
    ///
    /// - Parameter isPinned: false leaves the phone's own look for now, while
    ///   something else covers the paper (see `EraReveal`).
    func paperAppearance(isPinned: Bool = true) -> some View {
        modifier(PaperAppearance(isPinned: isPinned))
    }

    /// Draws the view in the phone's own light or dark setting, inside
    /// `paperAppearance()`.
    func followsDeviceAppearance() -> some View {
        modifier(FollowsDeviceAppearance())
    }
}

private struct PaperAppearance: ViewModifier {
    let isPinned: Bool
    @State private var deviceScheme: ColorScheme = .light

    func body(content: Content) -> some View {
        content
            .environment(\.deviceColorScheme, deviceScheme)
            .background {
                LightRootPin(isPinned: isPinned, deviceScheme: $deviceScheme)
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
            }
    }
}

private struct FollowsDeviceAppearance: ViewModifier {
    @Environment(\.deviceColorScheme) private var deviceScheme

    func body(content: Content) -> some View {
        content.environment(\.colorScheme, deviceScheme)
    }
}

/// While it's on screen, pins its window's root view controller to light and
/// reports the window's own style (the phone's setting) as it changes. Takes
/// the pin off when it leaves, so onboarding's night look works again.
private struct LightRootPin: UIViewRepresentable {
    let isPinned: Bool
    @Binding var deviceScheme: ColorScheme

    func makeUIView(context: Context) -> PinView {
        let view = PinView()
        view.isPinned = isPinned
        view.report = { deviceScheme = $0 }
        return view
    }

    func updateUIView(_ view: PinView, context: Context) {
        view.isPinned = isPinned
        view.report = { deviceScheme = $0 }
    }

    final class PinView: UIView {
        var isPinned = true {
            didSet { if isPinned != oldValue { pin() } }
        }
        var report: (ColorScheme) -> Void = { _ in }
        private var registration: (any UITraitChangeRegistration)?

        override func willMove(toWindow newWindow: UIWindow?) {
            super.willMove(toWindow: newWindow)
            if newWindow == nil, let root = window?.rootViewController {
                root.overrideUserInterfaceStyle = .unspecified
                root.setNeedsStatusBarAppearanceUpdate()
            }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            registration = nil
            guard let window else { return }
            pin()
            send(window.traitCollection)
            registration = window.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { [weak self] (window: UIWindow, _: UITraitCollection) in
                self?.send(window.traitCollection)
            }
        }

        private func pin() {
            guard let root = window?.rootViewController else { return }
            root.overrideUserInterfaceStyle = isPinned ? .light : .unspecified
            root.setNeedsStatusBarAppearanceUpdate()
        }

        private func send(_ traits: UITraitCollection) {
            let scheme: ColorScheme = traits.userInterfaceStyle == .dark ? .dark : .light
            // Not during a view update.
            DispatchQueue.main.async { [weak self] in self?.report(scheme) }
        }
    }
}
