import SwiftData
import SwiftUI
import UserNotifications

@main struct CaffyApp: App {
    /// Set by "Open Caffy" on the last onboarding step, so onboarding shows once.
    @AppStorage("hasOnboarded") private var hasOnboarded = false
    /// Apple Music and Photos access, shared by onboarding and the main app.
    @State private var permissions = PermissionsManager.forLaunch()
    /// The on-device database: eras and moments in one store, recorded
    /// listening history in another (see `CaffyStore`). A failure here shows
    /// `DatabaseErrorView` rather than crashing on every launch.
    @State private var database = AppDatabase()
    /// The animation from onboarding's last step to Home.
    @State private var reveal = EraReveal()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        Theme.registerFonts()
        // Before launch finishes, so a tap on a notification that opens
        // Caffy reaches the router.
        UNUserNotificationCenter.current().delegate = NotificationRouter.shared
    }

    var body: some Scene {
        WindowGroup {
            switch database.state {
            case .open(let container):
                // The record-sleeve splash plays over everything on each launch, then
                // flies the title to Home's or Welcome's "caffy" heading.
                CaffyLaunchContainer {
                    Group {
                        if hasOnboarded {
                            ContentView()
                                // Light, so the status bar stays dark on the paper;
                                // song lists still follow the phone (`followsDeviceAppearance`).
                                .paperAppearance(isPinned: reveal.showsHome)
                                .transition(.opacity)
                        } else {
                            OnboardingView(startingAt: .launchStep, onFinish: finishOnboarding)
                                .transition(.opacity)
                        }
                    }
                    .accessibilityHidden(reveal.isRunning)
                    .overlay {
                        if reveal.isRunning {
                            EraRevealView(reveal: reveal)
                                .transition(.opacity)
                        }
                    }
                }
                .environment(permissions)
                .environment(database)
                .environment(reveal)
                // Makes the database available to every view through the environment.
                .modelContainer(container)
            case .locked:
                // Launched in the background with the iPhone locked. Nobody
                // sees this: it opens as Caffy comes on screen, below.
                Theme.paper.ignoresSafeArea()
            case .failed(let error):
                DatabaseErrorView(error: error)
            }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active: database.openIfLocked()
            case .background where hasOnboarded: Task { await BackgroundRecording.schedule() }
            default: break
            }
        }
        // Now and then while Caffy is closed: records plays, reads new photos
        // and plans notifications.
        .backgroundTask(.appRefresh(BackgroundRecording.taskID)) {
            await BackgroundRecording.run(in: database, permissions: permissions)
        }
    }

    /// "Open Caffy". With photos and Apple Music on, the user's eras come out
    /// of the burst on the way to Home. Otherwise there are none to show yet.
    private func finishOnboarding() {
        guard permissions.photos.isGranted, !permissions.isMusicLocked else {
            withAnimation(.easeInOut(duration: 0.4)) { hasOnboarded = true }
            return
        }
        reveal.start { hasOnboarded = true }
    }
}

/// Shown when Caffy's database can't be opened even after rebuilding the era
/// store, which leaves the listening history store as the likely cause.
struct DatabaseErrorView: View {
    let error: Error

    var body: some View {
        ContentUnavailableView {
            Label("Caffy Can't Open Its Data", systemImage: "externaldrive.badge.exclamationmark")
        } description: {
            Text("Your photos and Apple Music library aren't affected. Try restarting your iPhone, or updating Caffy.")
        } actions: {
            Text(error.localizedDescription)
                .font(Theme.caption)
                .foregroundStyle(Theme.inkSoft)
                .textSelection(.enabled)
        }
        .background(Theme.paper)
    }
}
