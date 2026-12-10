import Foundation
import Testing
import WalkActivity

@testable import Features

@MainActor
struct WalkActivityUpdatePolicyTests {
  private let date = Date(timeIntervalSinceReferenceDate: 800_000_000)
  private let policy = WalkActivityUpdatePolicy()

  @Test func firstUpdateIsAlwaysSent() {
    #expect(policy.shouldSend(state(), at: date, last: nil))
  }

  @Test func statusChangeSendsImmediatelyWithTheSameClockMode() {
    let last = state(clockPausedAt: date)
    let next = state(status: .waitingForLocation, clockPausedAt: date)
    #expect(shouldSend(next, after: 0, last: last))
  }

  @Test func clockStopAndResumeSendImmediatelyWithTheSameStatus() {
    let running = state()
    let stopped = state(clockPausedAt: date)
    #expect(shouldSend(stopped, after: 0, last: running))
    #expect(shouldSend(running, after: 0, last: stopped))
  }

  @Test func distanceAndStepsWaitForTheMinimumInterval() {
    let last = state()
    #expect(!shouldSend(state(distance: 120), after: 9.5, last: last))
    #expect(!shouldSend(state(steps: 1), after: 9.5, last: last))
  }

  @Test func distanceMustIncreaseByAtLeastTenMeters() {
    let last = state()
    #expect(!shouldSend(state(distance: 109.5), after: 10, last: last))
    #expect(!shouldSend(state(distance: 80), after: 10, last: last))
    #expect(shouldSend(state(distance: 110), after: 10, last: last))
  }

  @Test func stepChangesIncludeBecomingMeasuredOrUnmeasured() {
    #expect(shouldSend(state(steps: 0), after: 10, last: state()))
    #expect(shouldSend(state(steps: 2), after: 10, last: state(steps: 1)))
    #expect(shouldSend(state(), after: 10, last: state(steps: 1)))
  }

  @Test func periodicUpdatesUseRecordingStatusEvenWithAStoppedClock() {
    let recording = state()
    #expect(!shouldSend(recording, after: 59.5, last: recording))
    #expect(shouldSend(recording, after: 60, last: recording))

    let stopped = state(clockPausedAt: date)
    #expect(shouldSend(stopped, after: 60, last: stopped))
  }

  @Test(arguments: [WalkActivityStatus.paused, .waitingForLocation, .needsAttention])
  func otherStatusesDoNotSendPeriodicUpdates(_ status: WalkActivityStatus) {
    let stopped = state(status: status, clockPausedAt: date)
    #expect(!shouldSend(stopped, after: 60, last: stopped))
  }

  @Test func changesToPaceOrClockDatesAloneDoNotTriggerUpdates() {
    let last = state(clockPausedAt: date)
    var next = last
    next.walkingClockStart = date.addingTimeInterval(1)
    next.clockPausedAt = date.addingTimeInterval(10)
    next.averagePace = 0.5
    #expect(!shouldSend(next, after: 10, last: last))
  }

  private func shouldSend(
    _ next: WalkActivityAttributes.ContentState, after elapsed: TimeInterval,
    last: WalkActivityAttributes.ContentState
  ) -> Bool {
    policy.shouldSend(
      next, at: date.addingTimeInterval(elapsed), last: .init(state: last, date: date))
  }

  private func state(
    status: WalkActivityStatus = .recording, clockPausedAt: Date? = nil, distance: Double = 100,
    steps: Int? = nil
  ) -> WalkActivityAttributes.ContentState {
    .init(
      status: status, walkingClockStart: date, clockPausedAt: clockPausedAt,
      distance: distance, averagePace: nil, steps: steps)
  }
}
