import SwiftUI
import Testing
import UIKit
@testable import Caffy

/// Tests that the listen button's looping outline moves whenever it can be
/// seen: it stops while it's out of view, and has to start again after.
@MainActor
@Suite(.serialized, .disabled(if: UIAccessibility.isReduceMotionEnabled, "Reduce Motion turns the outline off"))
struct OutlineTraceTests {
    @Observable final class Stage {
        var scrolledTo: Int?
        var tab = 0
    }

    private static var outline: some View {
        OutlineTrace(isCapsule: true, color: .red, loops: true, lapTrigger: 0).frame(width: 300, height: 56)
    }

    private struct Page: View {
        @Bindable var stage: Stage
        let above: CGFloat

        var body: some View {
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: 0) {
                        Color.clear.frame(height: above)
                        OutlineTraceTests.outline.id(1)
                        Color.clear.frame(height: 3_000)
                    }
                }
                .onChange(of: stage.scrolledTo) { _, id in reader.scrollTo(id, anchor: .center) }
            }
        }
    }

    /// Shows `view` in a window of its own while `body` runs.
    private func show(_ view: some View, _ body: (UIWindow) async throws -> Void) async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await Task.sleep(for: .milliseconds(500))
        try await body(window)
    }

    private func picture(of window: UIWindow) -> Data? {
        UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }.pngData()
    }

    /// Whether what's drawn changes over a third of a second.
    private func isMoving(_ window: UIWindow) async throws -> Bool {
        let before = picture(of: window)
        try await Task.sleep(for: .milliseconds(350))
        return picture(of: window) != before
    }

    /// Waits for what's drawn to keep changing, and returns as soon as it has.
    ///
    /// With other suites running, the simulator can go a while without drawing
    /// a frame, so one still moment doesn't mean the outline has stopped. One
    /// change doesn't mean it's going either: that could be the page settling.
    private func keepsMoving(_ window: UIWindow, within limit: Duration = .seconds(10)) async throws -> Bool {
        let deadline = ContinuousClock.now + limit
        var last = picture(of: window)
        var changes = 0
        while changes < 5, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(150))
            let next = picture(of: window)
            if next != last { changes += 1 }
            last = next
        }
        return changes >= 5
    }

    @Test func itMovesOnScreen() async throws {
        try await show(Page(stage: Stage(), above: 100)) { window in
            let moves = try await keepsMoving(window)
            #expect(moves)
        }
        // Pinned over an era's card, it isn't in a scroll view at all.
        try await show(Self.outline) { window in
            let moves = try await keepsMoving(window)
            #expect(moves)
        }
    }

    @Test func itStartsMovingWhenScrolledIntoView() async throws {
        let stage = Stage()
        try await show(Page(stage: stage, above: 3_000)) { window in
            let movedBefore = try await isMoving(window)
            #expect(!movedBefore)
            stage.scrolledTo = 1
            try await Task.sleep(for: .milliseconds(500))
            let moves = try await keepsMoving(window)
            #expect(moves)
        }
    }

    private struct Tabs: View {
        @Bindable var stage: Stage

        var body: some View {
            TabView(selection: $stage.tab) {
                Page(stage: stage, above: 100).tag(0)
                Color.white.tag(1)
            }
        }
    }

    @Test func itMovesAgainWhenItsTabComesBack() async throws {
        let stage = Stage()
        try await show(Tabs(stage: stage)) { window in
            let movedBefore = try await keepsMoving(window)
            #expect(movedBefore)
            stage.tab = 1
            try await Task.sleep(for: .milliseconds(700))
            stage.tab = 0
            try await Task.sleep(for: .milliseconds(700))
            let moves = try await keepsMoving(window)
            #expect(moves)
        }
    }
}
