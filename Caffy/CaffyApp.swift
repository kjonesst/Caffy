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
                // The steaming-cup splash plays over everything on each launch, then
                // flies the title to Home's "caffy" heading (or fades it during onboarding).
                CaffyLaunchContainer {
                    Group {
                        if hasOnboarded {
                            ContentView()
                                // Light, so the status bar stays dark on the paper;
                                // song lists still follow the phone (`followsDeviceAppearance`).
                                .paperAppearance()
                                .transition(.opacity)
                        } else {
                            OnboardingView(startingAt: .launchStep) {
                                withAnimation(.easeInOut(duration: 0.4)) { hasOnboarded = true }
                            }
                            .transition(.opacity)
                        }
                    }
                }
                .environment(permissions)
                .environment(database)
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
        // Records plays now and then while Caffy is closed.
        .backgroundTask(.appRefresh(BackgroundRecording.taskID)) {
            await BackgroundRecording.run(in: database)
        }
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
