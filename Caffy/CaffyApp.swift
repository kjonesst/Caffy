import SwiftData
import SwiftUI

@main struct CaffyApp: App {
    /// Set by "Open Caffy" on the last onboarding step, so onboarding shows once.
    @AppStorage("hasOnboarded") private var hasOnboarded = false
    /// Apple Music and Photos access, shared by onboarding and the main app.
    @State private var permissions = PermissionsManager.forLaunch()
    /// The on-device database: eras and moments in one store, recorded
    /// listening history in another (see `CaffyStore`). A failure here shows
    /// `DatabaseErrorView` rather than crashing on every launch.
    private let database: Result<ModelContainer, Error>

    init() {
        Theme.registerFonts()
        database = CaffyStore.openForApp()
    }

    var body: some Scene {
        WindowGroup {
            switch database {
            case .success(let container):
                // The steaming-cup splash plays over everything on each launch, then
                // flies the title to Home's "caffy" heading (or fades it during onboarding).
                CaffyLaunchContainer {
                    Group {
                        if hasOnboarded {
                            ContentView()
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
                // Makes the database available to every view through the environment.
                .modelContainer(container)
            case .failure(let error):
                DatabaseErrorView(error: error)
            }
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
                .font(.footnote)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        .background(Theme.cream)
    }
}
