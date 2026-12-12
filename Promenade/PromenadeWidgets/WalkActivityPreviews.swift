import SwiftUI
import WalkActivity
import WidgetKit

#if DEBUG
  private enum WalkPreview {
    private static let sessionID = UUID()

    static var attributes: WalkActivityAttributes {
      WalkActivityAttributes(sessionID: sessionID)
    }

    static func state(_ status: WalkActivityStatus = .recording, steps: Int = 8624)
      -> WalkActivityAttributes.ContentState
    {
      let now = Date.now
      let waitingForLocation = status == .waitingForLocation
      return .init(
        status: status,
        walkingClockStart: now.addingTimeInterval(waitingForLocation ? -28 : -4863),
        clockPausedAt: status == .recording ? nil : now,
        distance: waitingForLocation ? 25 : 6820,
        averagePace: waitingForLocation ? nil : 0.71,
        steps: waitingForLocation ? nil : steps)
    }
  }

  #Preview("Lock Screen", as: .content, using: WalkPreview.attributes) {
    WalkActivityWidget()
  } contentStates: {
    WalkPreview.state()
    WalkPreview.state(.paused)
    WalkPreview.state(.waitingForLocation)
    WalkPreview.state(.needsAttention)
    WalkPreview.state(.finished)
  }

  // Use the Activity View Context and Dynamic Type preview variants to check clipping when stale.
  #Preview("Expanded", as: .dynamicIsland(.expanded), using: WalkPreview.attributes) {
    WalkActivityWidget()
  } contentStates: {
    WalkPreview.state()
    WalkPreview.state(.paused, steps: 123_456)
    WalkPreview.state(.waitingForLocation)
  }

  #Preview("Compact", as: .dynamicIsland(.compact), using: WalkPreview.attributes) {
    WalkActivityWidget()
  } contentStates: {
    WalkPreview.state()
    WalkPreview.state(.paused)
  }

  #Preview("Minimal", as: .dynamicIsland(.minimal), using: WalkPreview.attributes) {
    WalkActivityWidget()
  } contentStates: {
    WalkPreview.state()
  }
#endif
