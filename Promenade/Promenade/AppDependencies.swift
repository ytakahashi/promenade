import Domain
import Features
import Foundation
import Persistence
import Sensors
import SwiftData
import Tracking

struct AppDependencies {
  let container: ModelContainer
  let store: SwiftDataTrackingStore
  let stepQuery: StepQuery
  let engine: TrackingEngine
  let walkActivity: WalkActivityController
  let refresher: DerivedDataRefresher
  let pedometer: any PedometerProvider
  private let sessionLoader: SessionRecordLoader

  init(
    container: ModelContainer, sensors: AppSensors, configuration: TrackingConfiguration,
    readRecomputeIDs: @escaping @MainActor (ModelContainer) throws -> [UUID]
  ) {
    self.container = container
    store = SwiftDataTrackingStore(container: container, configuration: configuration)
    pedometer = sensors.pedometer
    stepQuery = StepQuery(pedometer: sensors.pedometer, timeout: configuration.stepQueryTimeout)
    engine = TrackingEngine(
      store: store, provider: sensors.provider, locationSession: sensors.session,
      pedometer: sensors.pedometer, configuration: configuration)
    let engine = engine
    let sessionLoader = SessionRecordLoader(container: container)
    self.sessionLoader = sessionLoader
    walkActivity = WalkActivityController(
      engine: engine, route: configuration.route, readSession: sessionLoader.session(id:))
    refresher = DerivedDataRefresher(
      pendingIDs: { try readRecomputeIDs(container) }, recomputer: store,
      // A start in progress is still idle until its session exists; it counts as recording.
      canContinue: { engine.phase == .idle && !engine.isBusy })
  }

  func readSession(id: UUID) async throws -> SessionRecord? {
    try await sessionLoader.session(id: id)
  }

  func motionAccess() -> MotionAccessState {
    MotionAccessState(pedometer.access)
  }

  func listSessions() throws -> [SessionListItem] {
    try Self.reader(container: container).finishedSessions()
  }

  static func readUnfinishedSessions(container: ModelContainer) throws -> [SessionRecord] {
    try reader(container: container).unfinishedSessions()
  }

  static func readRecomputeIDs(container: ModelContainer) throws -> [UUID] {
    try reader(container: container).sessionIDsNeedingRecompute()
  }

  private static func reader(container: ModelContainer) -> SessionReader {
    // A fresh context sees saves from the recording actor instead of cached launch models.
    let context = ModelContext(container)
    context.autosaveEnabled = false
    return SessionReader(context: context)
  }
}
