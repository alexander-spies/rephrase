import Testing
@testable import RephraseCore

@Test func runShowsSpinnerAndHidesWhenDone() {
    var s = HUDState()
    s.runStarted()
    #expect(s.content == .working)
    s.runEnded()
    #expect(s.content == .hidden)
}
@Test func noticeSurvivesRunEnd() {
    var s = HUDState()
    s.runStarted()
    s.noticeArrived("X")
    s.runEnded()
    #expect(s.content == .notice("X"))
}
@Test func noticeWithoutRunShowsAndExpires() {
    var s = HUDState()
    s.noticeArrived("X")
    #expect(s.content == .notice("X"))
    s.noticeExpired()
    #expect(s.content == .hidden)
}
@Test func expiredNoticeDoesNotHideNewRun() {
    var s = HUDState()
    s.noticeArrived("X")
    s.runStarted()
    #expect(s.content == .working)
    s.noticeExpired()
    #expect(s.content == .working)
}
@Test func newerNoticeReplacesOlder() {
    var s = HUDState()
    s.noticeArrived("X")
    s.noticeArrived("Y")
    #expect(s.content == .notice("Y"))
}

@Test func runEndedOnFreshStateStaysHidden() {
    var s = HUDState()
    s.runEnded()
    #expect(s.content == .hidden)
}
@Test func noticeExpiredOnFreshStateStaysHidden() {
    var s = HUDState()
    s.noticeExpired()
    #expect(s.content == .hidden)
}
