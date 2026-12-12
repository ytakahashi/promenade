import Domain
import Foundation
import Observation
import Persistence
import Sensors
import Testing
import Tracking
import WalkActivity

@testable import Features

@MainActor
struct WalkActivityControllerTests {
  @Test func startsOnceAndThrottlesMetricChanges() async throws {
    let fixture = Fixture()
    fixture.source.snapshot = fixture.recording()
    fixture.controller.start()
    fixture.controller.start()
    try await waitUntil { fixture.presenter.calls.count == 1 }

    let (_, initial, staleDate) = try #require(fixture.presenter.calls.first?.started)
    #expect(initial.status == .recording)
    #expect(initial.clockPausedAt == nil)
    #expect(staleDate == fixture.start + 180)

    fixture.date = fixture.start + 9
    let beforeChange = fixture.source.reads
    fixture.source.snapshot = fixture.recording(distance: 20, steps: 5)
    try await waitUntil { fixture.source.reads > beforeChange }
    #expect(fixture.presenter.calls.count == 1)

    fixture.date = fixture.start + 10
    fixture.source.snapshot = fixture.recording(distance: 20, steps: 6)
    try await waitUntil { fixture.presenter.calls.count == 2 }
    let (_, updated, nextStaleDate) = try #require(fixture.presenter.calls.last?.updated)
    #expect(updated.distance == 20)
    #expect(updated.steps == 6)
    #expect(nextStaleDate == fixture.start + 190)
  }

  @Test func attachesToRecoveredActivityAndDismissesOrphans() async throws {
    let fixture = Fixture()
    let orphan = UUID()
    fixture.presenter.existing = [fixture.id, orphan, orphan]
    fixture.source.snapshot = fixture.snapshot(
      phase: .awaitingRecoveryDecision(lastActivity: fixture.start))
    fixture.controller.start()
    try await waitUntil { fixture.presenter.calls.count == 2 }

    #expect(fixture.presenter.calls.first == .end(orphan, nil, .immediate))
    let (id, restored, staleDate) = try #require(fixture.presenter.calls.last?.updated)
    #expect(id == fixture.id)
    #expect(restored.status == .needsAttention)
    #expect(restored.clockPausedAt == fixture.start)
    #expect(staleDate == nil)
  }

  @Test func dismissesOrphansWhenRecoveryLeavesNoWalk() async throws {
    let fixture = Fixture()
    fixture.presenter.existing = [fixture.id]
    fixture.controller.start()
    try await waitUntil { fixture.presenter.calls.count == 1 }
    #expect(fixture.presenter.calls == [.end(fixture.id, nil, .immediate)])
  }

  @Test func recordingRefreshesWithoutSourceChangesAndSuspendsWhenPaused() async throws {
    let fixture = Fixture()
    fixture.source.snapshot = fixture.recording()
    fixture.controller.start()
    try await waitUntil { fixture.timer.waiting }

    fixture.date = fixture.start + 60
    fixture.timer.wake()
    try await waitUntil { fixture.presenter.calls.count == 2 && fixture.timer.waiting }
    let (_, heartbeat, staleDate) = try #require(fixture.presenter.calls.last?.updated)
    #expect(heartbeat.averagePace == 60.0 / 100.0)
    #expect(staleDate == fixture.start + 240)

    fixture.source.snapshot = fixture.snapshot(phase: .paused)
    try await waitUntil { fixture.presenter.calls.count == 3 && !fixture.timer.waiting }
    let (_, paused, pausedStaleDate) = try #require(fixture.presenter.calls.last?.updated)
    #expect(paused.status == .paused)
    #expect(pausedStaleDate == nil)
    #expect(paused.clockPausedAt == fixture.date)
  }

  @Test func finishUsesTheCommittedMetricsAndCutoff() async throws {
    let fixture = Fixture()
    fixture.source.snapshot = fixture.recording(distance: 15, steps: 22)
    fixture.controller.start()
    try await waitUntil { fixture.presenter.calls.count == 1 }

    let end = fixture.start + 50
    fixture.date = fixture.start + 70
    let points = [
      point(at: fixture.start + 1, latitude: 35),
      point(at: fixture.start + 40, latitude: 35.001),
    ]
    fixture.finishedRecord = SessionRecord(
      id: fixture.id, startDate: fixture.start, endDate: end, state: .finished,
      timeZoneIdentifier: "UTC",
      segments: [
        .init(
          index: 0, startDate: fixture.start, endDate: fixture.start + 40, endReason: .paused,
          steps: 91, points: points)
      ])
    fixture.source.snapshot = nil
    try await waitUntil { fixture.presenter.calls.count == 2 }
    guard case .end(let id, let value, let dismissal) = fixture.presenter.calls.last else {
      Issue.record("Expected a final activity update")
      return
    }
    let finished = try #require(value)
    let distance = RouteFilter().filter(points).distance
    #expect(id == fixture.id)
    #expect(dismissal == .after(fixture.date + 300))
    #expect(finished.status == .finished)
    #expect(finished.clockPausedAt == end)
    #expect(finished.walkingClockStart == end - 40)
    #expect(finished.distance == distance)
    #expect(finished.averagePace == 40 / distance)
    #expect(finished.steps == 91)
  }

  @Test func nextWalkDismissesThePreviousFinishBeforeStarting() async throws {
    let fixture = Fixture()
    fixture.source.snapshot = fixture.recording()
    fixture.controller.start()
    try await waitUntil { fixture.presenter.calls.count == 1 }

    fixture.finishedRecord = SessionRecord(
      id: fixture.id, startDate: fixture.start, endDate: fixture.start + 50, state: .finished,
      timeZoneIdentifier: "UTC")
    fixture.date = fixture.start + 50
    fixture.source.snapshot = nil
    try await waitUntil { fixture.presenter.calls.count == 2 }

    let nextID = UUID()
    fixture.date = fixture.start + 60
    fixture.source.snapshot = fixture.recording(id: nextID)
    try await waitUntil { fixture.presenter.calls.count == 4 }
    #expect(fixture.presenter.calls[2] == .dismissFinished([fixture.id]))
    let (startedID, _, _) = try #require(fixture.presenter.calls[3].started)
    #expect(startedID == nextID)
  }

  @Test func discardingDuringCleanupDoesNotStartTheOldWalk() async throws {
    let fixture = Fixture()
    fixture.presenter.holdCleanup = true
    fixture.source.snapshot = fixture.recording()
    fixture.controller.start()
    try await waitUntil { fixture.presenter.pendingCleanup != nil }

    fixture.source.snapshot = nil
    fixture.presenter.completeCleanup()
    let nextID = UUID()
    fixture.source.snapshot = fixture.recording(id: nextID)
    try await waitUntil { fixture.presenter.calls.count == 1 }
    let (startedID, _, _) = try #require(fixture.presenter.calls.first?.started)
    #expect(startedID == nextID)
  }

  @Test func observesRecordingMetricsPauseAndFinishFromTheTrackingEngine() async throws {
    let store = SwiftDataTrackingStore(container: try ModelContainerFactory.make(inMemory: true))
    let sensors = EngineTestSensors()
    let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    let engine = TrackingEngine(
      store: store, provider: sensors, locationSession: GrantedLocationSession(),
      pedometer: sensors, dates: FixedDate(value: start))
    let presenter = Presenter()
    var now = start
    let controller = WalkActivityController(
      source: engine, presenter: presenter, readSession: { try await store.loadSession(id: $0) },
      now: { now })
    controller.start()
    await engine.start()
    try await waitUntil { presenter.calls.count == 1 }
    let (id, initial, _) = try #require(presenter.calls.first?.started)
    #expect(id == engine.liveSession?.id)
    #expect(initial.status == .recording)
    #expect(initial.walkingClockStart == start)
    #expect(initial.steps == nil)

    now = start + 20
    let first = point(at: start + 1, latitude: 35)
    let second = point(at: start + 15, latitude: 35.0002)
    let distance = RouteFilter().filter([first, second]).distance
    sensors.locations.continuation.yield(.location(first, stationary: false))
    sensors.locations.continuation.yield(.location(second, stationary: false))
    try await waitUntil { presenter.calls.count == 2 }
    let (_, distanceUpdate, _) = try #require(presenter.calls[1].updated)
    #expect(distanceUpdate.distance == distance)
    #expect(distanceUpdate.distance >= 10)

    now = start + 30
    sensors.steps.continuation.yield(27)
    try await waitUntil { presenter.calls.count == 3 }
    let (_, stepUpdate, _) = try #require(presenter.calls[2].updated)
    #expect(stepUpdate.steps == 27)

    #expect(engine.requestPause(at: now))
    await engine.confirmPendingTransition()
    try await waitUntil { presenter.calls.count == 4 }
    let (_, paused, staleDate) = try #require(presenter.calls[3].updated)
    #expect(paused.status == .paused)
    #expect(paused.clockPausedAt == now)
    #expect(paused.steps == 50)
    #expect(staleDate == nil)

    now = start + 40
    #expect(engine.requestFinish(at: now))
    await engine.confirmPendingTransition()
    engine.clearLastFinishedSession()
    try await waitUntil { presenter.calls.count == 5 }
    guard case .end(let endedID, let value, let dismissal) = presenter.calls[4] else {
      Issue.record("Expected the engine to end the activity")
      return
    }
    let finished = try #require(value)
    #expect(endedID == id)
    #expect(dismissal == .after(now + 300))
    #expect(finished.status == .finished)
    #expect(finished.clockPausedAt == now)
    #expect(finished.walkingClockStart == start + 10)
    #expect(finished.distance == distance)
    #expect(finished.steps == 50)
  }

  @Test func discardDismissesImmediatelyAfterAnInFlightUpdate() async throws {
    let fixture = Fixture()
    fixture.controller.start()
    fixture.source.snapshot = fixture.recording()
    try await waitUntil { fixture.presenter.calls.count == 1 }

    fixture.presenter.holdUpdate = true
    fixture.source.snapshot = fixture.snapshot(phase: .paused)
    try await waitUntil { fixture.presenter.pendingUpdate != nil }
    fixture.source.snapshot = nil
    #expect(fixture.presenter.calls.count == 2)
    fixture.presenter.completeUpdate()
    try await waitUntil { fixture.presenter.calls.count == 3 }
    #expect(fixture.presenter.calls.last == .end(fixture.id, nil, .immediate))
  }

  @Test(arguments: [false, true])
  func skippedOrFailedStartIsNotRetriedDuringTheSameWalk(enabled: Bool) async throws {
    let fixture = Fixture()
    fixture.presenter.isEnabled = enabled
    fixture.presenter.startFails = enabled
    fixture.source.snapshot = fixture.recording()
    fixture.controller.start()
    try await waitUntil {
      fixture.presenter.authorizationChecks == 1
        && fixture.presenter.calls.count == (enabled ? 1 : 0)
    }
    #expect(fixture.presenter.calls.count == (enabled ? 1 : 0))

    fixture.presenter.isEnabled = true
    fixture.presenter.startFails = false
    let reads = fixture.source.reads
    fixture.source.snapshot = fixture.recording(distance: 200)
    try await waitUntil { fixture.source.reads > reads }
    #expect(fixture.presenter.authorizationChecks == 1)
    #expect(fixture.presenter.calls.count == (enabled ? 1 : 0))

    let nextID = UUID()
    fixture.source.snapshot = fixture.recording(id: nextID)
    try await waitUntil { fixture.presenter.calls.count == (enabled ? 2 : 1) }
    let (id, _, _) = try #require(fixture.presenter.calls.last?.started)
    #expect(id == nextID)
  }

  private func waitUntil(_ predicate: () -> Bool) async throws {
    let clock = ContinuousClock()
    let deadline = clock.now + .seconds(3)
    while !predicate() {
      try #require(clock.now < deadline, "The activity call did not arrive")
      try await clock.sleep(for: .milliseconds(1))
    }
  }

  private func point(at date: Date, latitude: Double) -> TrackPoint {
    .init(
      timestamp: date, coordinate: Coordinate(latitude: latitude, longitude: 139),
      horizontalAccuracy: 5, altitude: 0, verticalAccuracy: -1, speed: -1, speedAccuracy: -1,
      course: -1)
  }
}

@MainActor
private final class Fixture {
  let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
  let id = UUID()
  let source = Source()
  let presenter = Presenter()
  let timer = RefreshTimer()
  lazy var date = start
  var finishedRecord: SessionRecord?
  lazy var controller = WalkActivityController(
    source: source, presenter: presenter,
    readSession: { [weak self] _ in self?.finishedRecord },
    now: { [weak self] in self?.date ?? .distantPast },
    sleep: { [timer] interval in
      #expect(interval == 60)
      await timer.sleep()
    })

  func recording(id: UUID? = nil, distance: Double = 100, steps: Int? = nil)
    -> WalkActivitySnapshot
  {
    snapshot(phase: .recording(.active), id: id, distance: distance, steps: steps)
  }

  func snapshot(phase: TrackingPhase, id: UUID? = nil, distance: Double = 100, steps: Int? = nil)
    -> WalkActivitySnapshot
  {
    let isPaused = phase == .paused
    return WalkActivitySnapshot(
      phase: phase,
      record: SessionRecord(
        id: id ?? self.id, startDate: start, state: isPaused ? .paused : .recording,
        timeZoneIdentifier: "UTC",
        segments: [
          .init(
            index: 0, startDate: start, endDate: isPaused ? date : nil,
            endReason: isPaused ? .paused : nil)
        ]),
      distance: distance, steps: steps)
  }
}

@MainActor
@Observable
private final class Source: WalkActivitySource {
  var snapshot: WalkActivitySnapshot?
  @ObservationIgnored var reads = 0

  var walkActivitySnapshot: WalkActivitySnapshot? {
    reads += 1
    return snapshot
  }
}

@MainActor
private final class Presenter: WalkActivityPresenting {
  typealias State = WalkActivityAttributes.ContentState

  enum Call: Equatable {
    case start(UUID, State, Date?)
    case update(UUID, State, Date?)
    case end(UUID, State?, WalkActivityDismissal)
    case dismissFinished([UUID])

    var started: (UUID, State, Date?)? {
      guard case .start(let id, let state, let staleDate) = self else { return nil }
      return (id, state, staleDate)
    }

    var updated: (UUID, State, Date?)? {
      guard case .update(let id, let state, let staleDate) = self else { return nil }
      return (id, state, staleDate)
    }
  }

  enum Failure: Error { case denied }

  var isEnabled = true
  var areActivitiesEnabled: Bool {
    authorizationChecks += 1
    return isEnabled
  }
  var authorizationChecks = 0
  var existing: [UUID] = []
  var startFails = false
  var holdCleanup = false
  var pendingCleanup: CheckedContinuation<Void, Never>?
  var holdUpdate = false
  var pendingUpdate: CheckedContinuation<Void, Never>?
  var calls: [Call] = []
  private var finished: [UUID] = []

  func existingSessionIDs() -> [UUID] { existing }

  func dismissFinishedActivities() async {
    if holdCleanup {
      await withCheckedContinuation { pendingCleanup = $0 }
    }
    if !finished.isEmpty {
      calls.append(.dismissFinished(finished))
      finished.removeAll()
    }
  }

  func completeCleanup() {
    holdCleanup = false
    pendingCleanup?.resume()
    pendingCleanup = nil
  }

  func start(sessionID: UUID, state: State, staleDate: Date?) throws {
    calls.append(.start(sessionID, state, staleDate))
    if startFails { throw Failure.denied }
  }

  func update(sessionID: UUID, state: State, staleDate: Date?) async {
    calls.append(.update(sessionID, state, staleDate))
    if holdUpdate { await withCheckedContinuation { pendingUpdate = $0 } }
  }

  func completeUpdate() {
    pendingUpdate?.resume()
    pendingUpdate = nil
  }

  func end(sessionID: UUID, finalState: State?, dismissal: WalkActivityDismissal) async {
    calls.append(.end(sessionID, finalState, dismissal))
    if case .after = dismissal { finished.append(sessionID) }
  }
}

private struct EngineTestSensors: LocationProvider, PedometerProvider {
  let locations = AsyncThrowingStream<LocationEvent, any Error>.makeStream()
  let steps = AsyncStream<Int>.makeStream()
  var access: MotionAccess { .allowed }

  func events() -> AsyncThrowingStream<LocationEvent, any Error> { locations.stream }
  func liveSteps(from start: Date) -> AsyncStream<Int> { steps.stream }
  func steps(from start: Date, to end: Date) async -> Int? { 50 }
}

@MainActor
private final class GrantedLocationSession: LocationSession {
  var canActivateWithoutPrompt: Bool { true }
  func beginActivation() {}
  func activate() async throws -> LocationAccessResult { .granted }
  func deactivate() {}
}

private struct FixedDate: DateProvider {
  let value: Date

  func now() -> Date { value }
}

@MainActor
private final class RefreshTimer {
  private var current: (id: UUID, continuation: AsyncStream<Void>.Continuation)?
  var waiting: Bool { current != nil }

  func sleep() async {
    let id = UUID()
    let (stream, continuation) = AsyncStream<Void>.makeStream()
    current = (id, continuation)
    for await _ in stream { break }
    if current?.id == id { current = nil }
  }

  func wake() {
    current?.continuation.yield(())
  }
}
