import Domain
import Foundation
import Tracking
import WalkActivity

struct WalkActivitySnapshot: Equatable {
  let phase: TrackingPhase
  let record: SessionRecord
  let distance: Double
  let steps: Int?

  var sessionID: UUID { record.id }
}

enum WalkActivityContent {
  /// Returns `nil` when there is no walk to display.
  static func state(for snapshot: WalkActivitySnapshot, asOf now: Date)
    -> WalkActivityAttributes.ContentState?
  {
    let status: WalkActivityStatus
    let asOf: Date
    let isClockRunning: Bool
    switch snapshot.phase {
    case .idle:
      return nil
    case .recording(.active), .recording(.searching):
      (status, asOf, isClockRunning) = (.recording, now, snapshot.record.hasOpenSegment)
    case .recording(.waitingForAccess):
      // The engine can report loss of access before it closes the segment at the last activity.
      let lastActivity = snapshot.record.lastActivityDate
      (status, asOf, isClockRunning) = (.waitingForLocation, lastActivity, false)
    case .paused:
      (status, asOf, isClockRunning) = (.paused, now, false)
    case .awaitingRecoveryDecision(let lastActivity):
      // Recovery may leave the last segment open. Freeze at the last known activity to avoid
      // counting time while the app was stopped.
      (status, asOf, isClockRunning) = (.needsAttention, lastActivity, false)
    }

    let timing = SessionMetricsCalculator.timing(
      segments: snapshot.record.segments, sessionStart: snapshot.record.startDate, asOf: asOf)
    let metrics = SessionMetrics(distance: snapshot.distance, timing: timing, steps: snapshot.steps)
    return WalkActivityAttributes.ContentState(
      status: status, walkingClockStart: asOf.addingTimeInterval(-timing.walking),
      clockPausedAt: isClockRunning ? nil : asOf, distance: metrics.distance,
      averagePace: metrics.averagePace, steps: metrics.steps)
  }
}
