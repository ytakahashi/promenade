import ActivityKit
import Foundation
import WalkActivity

nonisolated enum WalkActivityDismissal: Equatable, Sendable {
  case immediate
  case after(Date)
}

@MainActor
protocol WalkActivityPresenting {
  var areActivitiesEnabled: Bool { get }
  func existingSessionIDs() -> [UUID]
  func dismissFinishedActivities() async
  func start(sessionID: UUID, state: WalkActivityAttributes.ContentState, staleDate: Date?) throws
  func update(
    sessionID: UUID, state: WalkActivityAttributes.ContentState, staleDate: Date?
  ) async
  func end(
    sessionID: UUID, finalState: WalkActivityAttributes.ContentState?,
    dismissal: WalkActivityDismissal
  ) async
}

struct ActivityKitWalkActivityPresenter: WalkActivityPresenting {
  var areActivitiesEnabled: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

  func existingSessionIDs() -> [UUID] { Self.activities.map(\.attributes.sessionID) }

  @concurrent
  nonisolated func dismissFinishedActivities() async {
    // A finished walk can cover a newer activity on the Lock Screen until its dismissal date.
    for activity in Activity<WalkActivityAttributes>.activities
    where activity.activityState == .ended {
      await activity.end(nil, dismissalPolicy: .immediate)
    }
  }

  func start(sessionID: UUID, state: WalkActivityAttributes.ContentState, staleDate: Date?) throws {
    _ = try Activity.request(
      attributes: WalkActivityAttributes(sessionID: sessionID),
      content: ActivityContent(state: state, staleDate: staleDate))
  }

  @concurrent
  nonisolated func update(
    sessionID: UUID, state: WalkActivityAttributes.ContentState, staleDate: Date?
  ) async {
    let content = ActivityContent(state: state, staleDate: staleDate)
    for activity in Self.activities where activity.attributes.sessionID == sessionID {
      await activity.update(content)
    }
  }

  @concurrent
  nonisolated func end(
    sessionID: UUID, finalState: WalkActivityAttributes.ContentState?,
    dismissal: WalkActivityDismissal
  ) async {
    let policy: ActivityUIDismissalPolicy
    switch dismissal {
    case .immediate: policy = .immediate
    case .after(let date): policy = .after(date)
    }
    let content = finalState.map { ActivityContent(state: $0, staleDate: nil) }
    for activity in Self.activities where activity.attributes.sessionID == sessionID {
      await activity.end(content, dismissalPolicy: policy)
    }
  }

  private nonisolated static var activities: [Activity<WalkActivityAttributes>] {
    // An ended activity can still be visible during its dismissal window.
    Activity<WalkActivityAttributes>.activities.filter {
      $0.activityState == .active || $0.activityState == .stale
    }
  }
}
