import Foundation
import Testing
@testable import RephraseCore

@Test func guardRules() {
    let w1 = ElementToken("w1" as NSString), w2 = ElementToken("w2" as NSString)
    let e1 = ElementToken("e1" as NSString), e2 = ElementToken("e2" as NSString)
    let start = TargetSnapshot(processID: 1, window: w1, focusedElement: e1)
    #expect(TargetGuard.allowsPaste(from: start, to: start))
    #expect(!TargetGuard.allowsPaste(from: start, to: .init(processID: 2, window: w1, focusedElement: e1)))
    #expect(!TargetGuard.allowsPaste(from: start, to: .init(processID: 1, window: w2, focusedElement: e1)))
    #expect(!TargetGuard.allowsPaste(from: start, to: .init(processID: 1, window: w1, focusedElement: e2)))
    #expect(TargetGuard.allowsPaste(from: start, to: .init(processID: 1, window: nil, focusedElement: nil)))
    #expect(TargetGuard.allowsPaste(from: nil, to: start) && TargetGuard.allowsPaste(from: start, to: nil))
}
