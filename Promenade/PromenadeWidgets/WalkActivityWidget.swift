import SwiftUI
import WalkActivity
import WidgetKit

struct WalkActivityWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: WalkActivityAttributes.self) { context in
      WalkActivityLockScreen(state: context.state, isStale: context.isStale)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          WalkActivityClock(state: context.state, alignment: .leading)
            .font(.title2.weight(.semibold))
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
        }
        DynamicIslandExpandedRegion(.trailing) {
          WalkActivityMetric(.distance, state: context.state)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
        }
        DynamicIslandExpandedRegion(.bottom) {
          WalkActivityExpandedDetails(state: context.state, isStale: context.isStale)
        }
      } compactLeading: {
        statusIcon(context.state.status, isStale: context.isStale)
      } compactTrailing: {
        WalkActivityClock(state: context.state, alignment: .trailing)
          .font(.caption.weight(.semibold))
          // Timer text expands to its proposed width. Reserve room for hours in the compact island.
          .frame(width: 48)
      } minimal: {
        statusIcon(context.state.status, isStale: context.isStale)
      }
    }
  }

  private func statusIcon(_ status: WalkActivityStatus, isStale: Bool) -> some View {
    let icon: String
    if isStale {
      icon = "exclamationmark.circle"
    } else {
      switch status {
      case .recording: icon = "figure.walk"
      case .paused: icon = "pause.fill"
      case .waitingForLocation: icon = "location.slash"
      case .needsAttention: icon = "exclamationmark.triangle"
      case .finished: icon = "checkmark"
      }
    }
    return Image(systemName: icon)
      .accessibilityLabel(Text(isStale ? "Updates stopped" : status.displayLabel))
  }
}
