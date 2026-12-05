import CoreGraphics
import Testing
@testable import RephraseCore

private let frame = CGRect(x: 0, y: 0, width: 1000, height: 800)
private let size = CGSize(width: 200, height: 40)

@Test func belowRightOfPointer() {
    #expect(HUDPlacement.origin(size: size, mouse: CGPoint(x: 100, y: 500), visibleFrame: frame) == CGPoint(x: 116, y: 444))
}
@Test func flipsLeftAtRightEdge() {
    #expect(HUDPlacement.origin(size: size, mouse: CGPoint(x: 950, y: 500), visibleFrame: frame) == CGPoint(x: 734, y: 444))
}
@Test func flipsUpAtBottomEdge() {
    #expect(HUDPlacement.origin(size: size, mouse: CGPoint(x: 100, y: 30), visibleFrame: frame) == CGPoint(x: 116, y: 46))
}
@Test func flipsBothInCorner() {
    #expect(HUDPlacement.origin(size: size, mouse: CGPoint(x: 990, y: 10), visibleFrame: frame) == CGPoint(x: 774, y: 26))
}
@Test func clampsWhenLargerThanScreen() {
    #expect(HUDPlacement.origin(size: size, mouse: CGPoint(x: 75, y: 15), visibleFrame: CGRect(x: 0, y: 0, width: 150, height: 30)) == CGPoint(x: 8, y: 8))
}
@Test func placementOnSecondScreen() {
    #expect(HUDPlacement.origin(size: size, mouse: CGPoint(x: 1500, y: 600), visibleFrame: CGRect(x: 1440, y: 25, width: 1920, height: 1055)) == CGPoint(x: 1516, y: 544))
}

@Test func placementOnScreenLeftOfMain() {
    #expect(HUDPlacement.origin(size: size, mouse: CGPoint(x: -1000, y: 600), visibleFrame: CGRect(x: -1920, y: 0, width: 1920, height: 1055)) == CGPoint(x: -984, y: 544))
}
@Test func placementOnScreenBelowMain() {
    #expect(HUDPlacement.origin(size: size, mouse: CGPoint(x: 500, y: -500), visibleFrame: CGRect(x: 0, y: -1080, width: 1920, height: 1055)) == CGPoint(x: 516, y: -556))
}
@Test func placementWithPointerInMenuBar() {
    #expect(HUDPlacement.origin(size: size, mouse: CGPoint(x: 300, y: 890), visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 875)) == CGPoint(x: 316, y: 827))
}
