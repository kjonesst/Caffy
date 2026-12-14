import CoreGraphics
import Testing
@testable import Caffy

/// How far an era card's list is pushed past its bottom, which throws the
/// card away once it's far enough.
@MainActor
struct EraSheetThrowTests {
    private func overscroll(offset: CGFloat, content: CGFloat, container: CGFloat, top: CGFloat = 0, bottom: CGFloat = 0) -> CGFloat {
        EraSheet.bottomOverscroll(offsetY: offset, contentHeight: content, containerHeight: container, insetTop: top, insetBottom: bottom)
    }

    @Test func noneWhileInTheMiddleOfTheList() {
        #expect(overscroll(offset: 300, content: 1500, container: 620) == 0)
    }

    @Test func noneAtRestOnTheBottom() {
        #expect(overscroll(offset: 880, content: 1500, container: 620) == 0)
    }

    @Test func countsThePushPastTheBottom() {
        #expect(overscroll(offset: 930, content: 1500, container: 620) == 50)
    }

    @Test func bottomInsetMovesTheBottom() {
        #expect(overscroll(offset: 914, content: 1500, container: 620, bottom: 34) == 0)
        #expect(overscroll(offset: 964, content: 1500, container: 620, bottom: 34) == 50)
    }

    @Test func shortListCountsFromItsTop() {
        #expect(overscroll(offset: 0, content: 400, container: 400) == 0)
        #expect(overscroll(offset: 60, content: 400, container: 400) == 60)
    }

    @Test func noneWhilePulledDownPastTheTop() {
        #expect(overscroll(offset: -80, content: 1500, container: 620) == 0)
        #expect(overscroll(offset: -80, content: 400, container: 400) == 0)
    }

    // MARK: The dust a thrown card lands in

    @Test func dustHasEveryPuff() {
        #expect(DustPuff.puffs.count == 44)
    }

    @Test func dustStartsOnTheCardsEdges() {
        #expect(DustPuff.puffs.allSatisfy { (0...1).contains($0.along) })
    }

    @Test func mostDustComesFromTheBottomEdge() {
        let bottom = DustPuff.puffs.filter { $0.edge == .bottom }.count
        #expect(Double(bottom) > Double(DustPuff.puffs.count) / 4)
        for edge in DustPuff.Puff.Edge.allCases where edge != .bottom {
            #expect(DustPuff.puffs.filter { $0.edge == edge }.count < bottom)
        }
    }

    @Test func dustClearsBeforeTheCardHasFaded() {
        #expect(DustPuff.puffs.allSatisfy { $0.delay + $0.lifetime <= DustPuff.duration + 1e-9 })
        #expect(DustPuff.puffs.allSatisfy { $0.lifetime > 0.3 })
    }
}
