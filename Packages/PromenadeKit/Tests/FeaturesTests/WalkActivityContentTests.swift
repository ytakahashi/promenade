import Domain
import Foundation
import Testing
import Tracking
import WalkActivity

@testable import Features

@MainActor
struct WalkActivityContentTests {
  private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
  private var now: Date { start.addingTimeInterval(90) }

  @Test(arguments: [TrackingPhase.recording(.active), .recording(.searching)])
  func recordingRunsTheClockOnlyWithAnOpenSegment(_ phase: TrackingPhase) throws {
    let closed = SegmentRecord(
      index: 0, startDate: start, endDate: start.addingTimeInterval(30), endReason: .paused)
    let resumed = SegmentRecord(index: 1, startDate: start.addingTimeInterval(50))
    let running = try #require(
      WalkActivityContent.state(for: snapshot(phase, segments: [closed, resumed]), asOf: now))
    #expect(running.status == .recording)
    #expect(running.clockPausedAt == nil)
    #expect(now.timeIntervalSince(running.walkingClockStart) == 70)

    let stopped = try #require(
      WalkActivityContent.state(for: snapshot(phase, segments: [closed]), asOf: now))
    #expect(stopped.status == .recording)
    #expect(stopped.clockPausedAt == now)
    #expect(now.timeIntervalSince(stopped.walkingClockStart) == 30)
  }

  @Test func waitingForLocationFreezesAtLastActivityBeforeAndAfterInterrupting() throws {
    let phase = TrackingPhase.recording(.waitingForAccess(.denied))
    let lastActivity = start.addingTimeInterval(15)
    let point = TrackPoint(
      timestamp: lastActivity, coordinate: Coordinate(latitude: 35, longitude: 139),
      horizontalAccuracy: 5, altitude: 0, verticalAccuracy: -1, speed: -1, speedAccuracy: -1,
      course: -1)
    var segment = SegmentRecord(index: 0, startDate: start, points: [point])
    let open = try #require(
      WalkActivityContent.state(for: snapshot(phase, segments: [segment]), asOf: now))
    let pausedAt = try #require(open.clockPausedAt)
    #expect(open.status == .waitingForLocation)
    #expect(pausedAt == lastActivity)
    #expect(pausedAt.timeIntervalSince(open.walkingClockStart) == 15)

    segment.endDate = lastActivity
    segment.endReason = .interrupted
    let closed = try #require(
      WalkActivityContent.state(for: snapshot(phase, segments: [segment]), asOf: now))
    #expect(closed == open)
  }

  @Test func pausedTimeAndPaceUseSessionMetrics() throws {
    let snapshot = snapshot(
      .paused,
      segments: [
        .init(index: 0, startDate: start, endDate: start.addingTimeInterval(30), endReason: .paused)
      ], steps: 42)
    let content = try #require(WalkActivityContent.state(for: snapshot, asOf: now))
    let timing = SessionMetricsCalculator.timing(
      segments: snapshot.record.segments, sessionStart: start, asOf: now)
    let metrics = SessionMetrics(distance: snapshot.distance, timing: timing, steps: snapshot.steps)
    #expect(content.status == .paused)
    #expect(content.clockPausedAt == now)
    #expect(now.timeIntervalSince(content.walkingClockStart) == timing.walking)
    #expect(content.distance == metrics.distance)
    // Keep the numeric pace even below the 50 m display threshold.
    #expect(content.averagePace == metrics.averagePace)
    #expect(content.averagePace == 0.75)
    #expect(content.steps == 42)
  }

  @Test func recoveryFreezesAtLastActivityEvenWithAnOpenSegment() throws {
    let lastActivity = start.addingTimeInterval(15)
    let snapshot = snapshot(
      .awaitingRecoveryDecision(lastActivity: lastActivity),
      segments: [.init(index: 0, startDate: start)])
    let content = try #require(WalkActivityContent.state(for: snapshot, asOf: now))
    #expect(content.status == .needsAttention)
    #expect(content.clockPausedAt == lastActivity)
    #expect(content.walkingClockStart == start)
    #expect(content.averagePace == 15.0 / 40.0)
    #expect(content.steps == nil)
  }

  @Test func recordingWithNoSegmentsStartsWithAStoppedClockAndNoPace() throws {
    let snapshot = snapshot(.recording(.searching), segments: [])
    let content = try #require(WalkActivityContent.state(for: snapshot, asOf: start))
    #expect(content.status == .recording)
    #expect(content.clockPausedAt == start)
    #expect(content.walkingClockStart == start)
    #expect(content.averagePace == nil)
  }

  @Test func idleHasNoContent() {
    #expect(WalkActivityContent.state(for: snapshot(.idle, segments: []), asOf: now) == nil)
  }

  private func snapshot(
    _ phase: TrackingPhase, segments: [SegmentRecord], steps: Int? = nil
  ) -> WalkActivitySnapshot {
    let record = SessionRecord(
      id: UUID(), startDate: start, state: phase == .paused ? .paused : .recording,
      timeZoneIdentifier: "Asia/Tokyo", segments: segments)
    return WalkActivitySnapshot(phase: phase, record: record, distance: 40, steps: steps)
  }
}
