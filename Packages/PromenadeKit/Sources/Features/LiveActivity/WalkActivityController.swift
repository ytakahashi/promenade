import Domain
import Foundation
import Observation
import Tracking
import WalkActivity
import os

@MainActor
public final class WalkActivityController {
  private struct Walk {
    let id: UUID
    let hasActivity: Bool
    var lastSent: WalkActivityUpdatePolicy.Sent? = nil
  }

  private let source: any WalkActivitySource
  private let presenter: any WalkActivityPresenting
  private let readSession: @MainActor (UUID) async throws -> SessionRecord?
  private let filter: RouteFilter
  private let policy = WalkActivityUpdatePolicy()
  private let now: () -> Date
  private let sleep: @Sendable (TimeInterval) async throws -> Void
  private let refresh = WalkActivityRefresh()
  private var walk: Walk?
  private var observationTask: Task<Void, Never>?
  private var refreshTask: Task<Void, Never>?

  public convenience init(
    engine: TrackingEngine, route: RouteFilter.Configuration,
    readSession: @escaping @MainActor (UUID) async throws -> SessionRecord?
  ) {
    self.init(
      source: engine, presenter: ActivityKitWalkActivityPresenter(), route: route,
      readSession: readSession)
  }

  init(
    source: any WalkActivitySource, presenter: any WalkActivityPresenting,
    route: RouteFilter.Configuration = .default,
    readSession: @escaping @MainActor (UUID) async throws -> SessionRecord?,
    now: @escaping () -> Date = Date.init,
    sleep: @escaping @Sendable (TimeInterval) async throws -> Void = {
      try await Task.sleep(for: .seconds($0))
    }
  ) {
    self.source = source
    self.presenter = presenter
    self.readSession = readSession
    filter = RouteFilter(configuration: route)
    self.now = now
    self.sleep = sleep
  }

  /// Start after recovery so that the restored walk can reclaim its existing activity.
  public func start() {
    guard observationTask == nil else { return }
    let source = source
    let refresh = refresh
    observationTask = Task { [weak self] in
      await self?.reconcileExistingActivities()
      let changes = Observations {
        _ = refresh.generation
        return source.walkActivitySnapshot
      }
      // The timer also invalidates this observation. All ActivityKit writes go through one
      // consumer, so a suspended update cannot arrive after the activity ends.
      for await snapshot in changes {
        guard !Task.isCancelled, let self else { return }
        await self.synchronize(snapshot)
      }
    }
  }

  private func reconcileExistingActivities() async {
    let restoredID = source.walkActivitySnapshot?.sessionID
    let existingIDs = Set(presenter.existingSessionIDs())
    if let restoredID, existingIDs.contains(restoredID) {
      walk = Walk(id: restoredID, hasActivity: true)
    }
    for id in existingIDs where id != restoredID {
      await presenter.end(sessionID: id, finalState: nil, dismissal: .immediate)
    }
  }

  private func synchronize(_ observedSnapshot: WalkActivitySnapshot?) async {
    var snapshot = observedSnapshot
    if let walk, walk.id != snapshot?.sessionID {
      self.walk = nil
      refreshTask?.cancel()
      if walk.hasActivity { await end(sessionID: walk.id) }
      snapshot = source.walkActivitySnapshot
    }
    guard let snapshot else { return }
    guard let walk else {
      await startActivity(sessionID: snapshot.sessionID)
      return
    }
    let date = now()
    guard walk.hasActivity, let state = WalkActivityContent.state(for: snapshot, asOf: date),
      policy.shouldSend(state, at: date, last: walk.lastSent)
    else { return }
    self.walk?.lastSent = .init(state: state, date: date)
    scheduleRefresh(for: state.status)
    await presenter.update(
      sessionID: walk.id, state: state, staleDate: policy.staleDate(for: state, sentAt: date))
  }

  private func startActivity(sessionID: UUID) async {
    // Remember a skipped or failed start until the walk ends. Subsequent sensor updates must
    // not prompt the system to start an activity partway through this walk.
    walk = Walk(id: sessionID, hasActivity: false)
    guard presenter.areActivitiesEnabled else { return }
    await presenter.dismissFinishedActivities()

    // Dismissing an older activity can suspend long enough for this walk to change or end.
    let date = now()
    guard !Task.isCancelled, let snapshot = source.walkActivitySnapshot,
      snapshot.sessionID == sessionID,
      let state = WalkActivityContent.state(for: snapshot, asOf: date)
    else { return }
    do {
      try presenter.start(
        sessionID: sessionID, state: state, staleDate: policy.staleDate(for: state, sentAt: date))
      walk = Walk(id: sessionID, hasActivity: true, lastSent: .init(state: state, date: date))
      scheduleRefresh(for: state.status)
    } catch {
      walkActivityLogger.error(
        "Could not start walk activity: \(String(describing: error), privacy: .private)")
    }
  }

  private func end(sessionID: UUID) async {
    let finalState: WalkActivityAttributes.ContentState?
    do {
      // The UI consumes the engine's finish notification. The committed record distinguishes
      // Finish from Discard and includes step counts recovered during Finish.
      if let record = try await readSession(sessionID) {
        finalState = await WalkActivityContent.finishedState(for: record, filter: filter)
      } else {
        finalState = nil
      }
    } catch {
      walkActivityLogger.error(
        "Could not load final walk activity metrics: \(String(describing: error), privacy: .private)"
      )
      finalState = nil
    }
    let dismissal: WalkActivityDismissal =
      finalState == nil ? .immediate : .after(now().addingTimeInterval(5 * 60))
    await presenter.end(sessionID: sessionID, finalState: finalState, dismissal: dismissal)
  }

  private func scheduleRefresh(for status: WalkActivityStatus) {
    refreshTask?.cancel()
    guard status == .recording else { return }
    let refresh = refresh
    let sleep = sleep
    refreshTask = Task {
      while !Task.isCancelled {
        do {
          try await sleep(WalkActivityUpdatePolicy.periodicInterval)
          try Task.checkCancellation()
        } catch { return }
        refresh.generation &+= 1
      }
    }
  }

  isolated deinit {
    observationTask?.cancel()
    refreshTask?.cancel()
  }
}

@MainActor
@Observable
private final class WalkActivityRefresh {
  var generation = 0
}

private let walkActivityLogger = Logger(
  subsystem: Bundle.main.bundleIdentifier ?? "Promenade", category: "live-activity")
