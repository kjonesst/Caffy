import Observation
import os
import SwiftData
import SwiftUI

/// Runs the era reveal: after "Open Caffy", the burst on onboarding's last
/// step pulls in, throws out the user's eras from oldest to newest, and the
/// newest one becomes the first card on Home. `EraRevealView` draws it.
///
/// It also starts the first sync, as soon as the last step appears, so there
/// are eras to show by the time the button is tapped.
@MainActor @Observable
final class EraReveal {
    enum Stage: Int, Comparable {
        /// The burst breathes, over the last step, until the eras are saved.
        case building
        /// The burst pulls in.
        case gathering
        /// It lets go, and the eras come out one by one.
        case throwing
        /// The paper opens onto Home as the newest print grows into its card.
        case opening
        /// The print is where the card is, and fades off it.
        case landed

        static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    }

    enum Timing {
        /// The reveal fading in over the last step.
        static let cover = 0.25
        /// Home is laid out behind the paper before anything moves.
        static let settle = 0.15
        static let gather = 0.6
        /// How long the finished collage stays.
        static let hold = 0.9
        static let open = 0.65
        static let uncover = 0.3
        /// A first sync of a big library can take longer than anyone should
        /// wait. Past this, Home opens and fills in when the sync is done.
        static let longestBuild = 10.0
        /// Photos that aren't here by then fade in when they arrive.
        static let longestPhotoWait = 1.0
    }

    /// Whether it's on screen. Turning this off fades it away as it is, so
    /// `stage` stays where it was.
    private(set) var isRunning = false
    private(set) var stage = Stage.building
    private(set) var stageStart = Date.now
    private(set) var plan: EraRevealPlan?
    /// How many of the plan's prints are out.
    private(set) var thrown = 0

    /// The burst on the last step, on screen, so the reveal's starts there.
    @ObservationIgnored var burstFrame: CGRect?
    /// Home's first card, on screen. `nil` when Home isn't showing one.
    var cardFrame: CGRect?

    @ObservationIgnored private var openHome: () -> Void = {}
    @ObservationIgnored private var isHomeOpen = false
    @ObservationIgnored private var loading: Task<Void, Never>?

    private static let logger = Logger(subsystem: "com.kjonesst.caffy", category: "reveal")

    /// Home's first card waits for the print that turns into it.
    var hidesHomeCard: Bool { isRunning && stage < .landed && plan != nil }
    /// Home's light look also changes the status bar, so it waits until the
    /// paper starts to open.
    var showsHome: Bool { !isRunning || stage >= .opening }
    var landedCount: Int { plan?.prints.prefix(thrown).count(where: \.lands) ?? 0 }

    // MARK: First sync

    /// Finds the user's eras in the background. Carries on when onboarding
    /// closes; `ContentView` then uses the same sync.
    func loadEras(in database: AppDatabase) {
        guard loading == nil, case .open(let container) = database.state, let sync = database.librarySync() else { return }
        loading = Task {
            defer { loading = nil }
            guard await sync.sync() == .noAccess else { return }
            // Only with DEBUG's `-fakePermissions`: Home shows samples then.
            do {
                try await SampleData.insertIfNeeded(into: container.mainContext)
            } catch {
                Self.logger.error("Loading sample data failed: \(String(describing: error), privacy: .public)")
            }
        }
    }

    // MARK: Playing

    /// Covers the screen and starts. `EraRevealView` then calls `play`.
    ///
    /// - Parameter openHome: swaps onboarding for Home, behind the reveal.
    func start(openHome: @escaping () -> Void) {
        guard !isRunning else { return }
        self.openHome = openHome
        isHomeOpen = false
        plan = nil
        thrown = 0
        cardFrame = nil
        enter(.building)
        withAnimation(.easeOut(duration: Timing.cover)) { isRunning = true }
    }

    /// - Parameter isCalm: only fade to Home, for Reduce Motion and VoiceOver.
    func play(in context: ModelContext, displayScale: Double, isCalm: Bool) async {
        guard isRunning, stage == .building, await pause(Timing.cover),
              await wait(upTo: Timing.longestBuild, until: { self.loading == nil })
        else { return }

        guard !isCalm, let plan = Self.plan(from: context) else {
            goHome()
            guard await pause(Timing.settle) else { return }
            leave()
            return
        }
        var photosLeft = plan.prints.count
        for print in plan.prints {
            let size = EraRevealView.photoSize(isNewest: print.id == plan.prints.last?.id)
            let pixels = CGSize(width: size.width * displayScale, height: size.height * displayScale)
            Task {
                _ = await PhotoThumbnailLoader.shared.image(for: print.era.photoID, pixelSize: pixels)
                photosLeft -= 1
            }
        }
        guard await wait(upTo: Timing.longestPhotoWait, until: { photosLeft == 0 }) else { return }

        self.plan = plan
        goHome()
        guard await pause(Timing.settle) else { return }

        withAnimation(.easeInOut(duration: Timing.gather)) { enter(.gathering) }
        guard await pause(Timing.gather) else { return }

        withAnimation(.easeOut(duration: 0.2)) { enter(.throwing) }
        for _ in plan.prints {
            withAnimation(OnboardingStyle.throwAnimation) { thrown += 1 }
            guard await pause(plan.interval) else { return }
        }
        guard await pause(Timing.hold) else { return }

        // Home has no card to land on (it's locked, say): just fade.
        guard cardFrame != nil else {
            leave()
            return
        }
        withAnimation(.smooth(duration: Timing.open)) { enter(.opening) }
        guard await pause(Timing.open) else { return }
        enter(.landed)
        leave()
    }

    /// A tap goes straight to Home.
    func skip() {
        guard isRunning else { return }
        goHome()
        leave()
    }

    private func leave() {
        withAnimation(.easeOut(duration: Timing.uncover)) { isRunning = false }
    }

    private func enter(_ stage: Stage) {
        self.stage = stage
        stageStart = .now
    }

    private func goHome() {
        guard !isHomeOpen else { return }
        isHomeOpen = true
        openHome()
    }

    /// False if the reveal was skipped or went away meanwhile.
    private func pause(_ seconds: Double) async -> Bool {
        try? await Task.sleep(for: .seconds(seconds))
        return !Task.isCancelled && isRunning
    }

    /// Waits for `isDone`, but no longer than `limit` seconds. False if the
    /// reveal was skipped or went away meanwhile.
    private func wait(upTo limit: Double, until isDone: () -> Bool) async -> Bool {
        let end = ContinuousClock.now + .seconds(limit)
        while !isDone(), ContinuousClock.now < end {
            guard await pause(0.05) else { return false }
        }
        return !Task.isCancelled && isRunning
    }

    /// The same eras Home shows (see `Era.hasSongs`).
    private static func plan(from context: ModelContext) -> EraRevealPlan? {
        do {
            let eras = try context.fetch(FetchDescriptor<Era>(sortBy: [SortDescriptor(\.startDate)]))
            return EraRevealPlan(eras: eras.filter(\.hasSongs).map(RevealedEra.init))
        } catch {
            logger.error("Reading eras failed: \(String(describing: error), privacy: .public)")
            return nil
        }
    }
}

// MARK: - Home's card

extension View {
    /// Marks Home's first card as the one the reveal's last print turns into.
    func eraRevealTarget(_ isTarget: Bool) -> some View {
        modifier(EraRevealTarget(isTarget: isTarget))
    }
}

private struct EraRevealTarget: ViewModifier {
    let isTarget: Bool
    /// `nil` in previews.
    @Environment(EraReveal.self) private var reveal: EraReveal?

    func body(content: Content) -> some View {
        content
            .opacity(isTarget && reveal?.hidesHomeCard == true ? 0 : 1)
            .background {
                // Only during the reveal: Home scrolls, so measuring later
                // would do work on every scroll frame.
                if isTarget, let reveal, reveal.isRunning {
                    Color.clear.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                        reveal.cardFrame = frame
                    }
                }
            }
    }
}
