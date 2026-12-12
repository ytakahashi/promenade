import Foundation
import WalkActivity

struct WalkActivityUpdatePolicy {
  static let periodicInterval: TimeInterval = 60
  private static let minimumInterval: TimeInterval = 10
  private static let distanceThreshold: Double = 10

  struct Sent: Equatable {
    let state: WalkActivityAttributes.ContentState
    let date: Date
  }

  func staleDate(for state: WalkActivityAttributes.ContentState, sentAt date: Date) -> Date? {
    // Only recording receives heartbeats. Paused and interrupted walks can wait indefinitely.
    state.status == .recording ? date.addingTimeInterval(3 * Self.periodicInterval) : nil
  }

  func shouldSend(_ state: WalkActivityAttributes.ContentState, at now: Date, last: Sent?) -> Bool {
    guard let last else { return true }
    // A status change or a stopped/resumed clock should be visible immediately.
    if state.status != last.state.status
      || (state.clockPausedAt == nil) != (last.state.clockPausedAt == nil)
    {
      return true
    }

    let elapsed = now.timeIntervalSince(last.date)
    guard elapsed >= Self.minimumInterval else { return false }
    // The running clock advances on its own. Recording refreshes periodically even with a stopped
    // clock, and other statuses keep their frozen duration while the status stays the same.
    // A change in steps can trigger an update independently of distance.
    return state.distance - last.state.distance >= Self.distanceThreshold
      || state.steps != last.state.steps
      || (state.status == .recording && elapsed >= Self.periodicInterval)
  }
}
