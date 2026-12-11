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

    /// Whether what's drawn changes over a third of a second.
    private func isMoving(_ window: UIWindow) async throws -> Bool {
        func picture() -> Data? {
            UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
            }.pngData()
        }
        let before = picture()
        try await Task.sleep(for: .milliseconds(350))
        return picture() != before
    }

    @Test func itMovesOnScreen() async throws {
        try await show(Page(stage: Stage(), above: 100)) { window in
            let moves = try await isMoving(window)
            #expect(moves)
        }
        // Pinned over an era's card, it isn't in a scroll view at all.
        try await show(Self.outline) { window in
            let moves = try await isMoving(window)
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
            let moves = try await isMoving(window)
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
            let movedBefore = try await isMoving(window)
            #expect(movedBefore)
            stage.tab = 1
            try await Task.sleep(for: .milliseconds(700))
            stage.tab = 0
            try await Task.sleep(for: .milliseconds(700))
            let moves = try await isMoving(window)
            #expect(moves)
        }
    }
}
