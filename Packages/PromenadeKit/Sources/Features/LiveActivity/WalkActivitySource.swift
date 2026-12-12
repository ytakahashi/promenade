import Tracking

@MainActor
protocol WalkActivitySource: AnyObject {
  var walkActivitySnapshot: WalkActivitySnapshot? { get }
}

extension TrackingEngine: WalkActivitySource {
  var walkActivitySnapshot: WalkActivitySnapshot? {
    guard phase != .idle, let liveSession else { return nil }
    return WalkActivitySnapshot(
      phase: phase, record: liveSession.record, distance: liveSession.route.distance,
      steps: liveSession.steps)
  }
}
