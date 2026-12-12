import Formatting
import SwiftUI
import WalkActivity

struct WalkActivityLockScreen: View {
  let state: WalkActivityAttributes.ContentState
  let isStale: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 12) {
        WalkActivityStatusView(status: state.status, isStale: isStale)
          .frame(maxWidth: .infinity, alignment: .leading)
        WalkActivityClock(state: state, alignment: .trailing)
          .font(.largeTitle.weight(.semibold))
      }
      HStack(alignment: .top, spacing: 12) {
        WalkActivityMetric(.distance, state: state)
          .frame(maxWidth: .infinity, alignment: .leading)
        WalkActivityMetric(.pace, state: state)
          .frame(maxWidth: .infinity, alignment: .leading)
        WalkActivityMetric(.steps, state: state)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    .padding(16)
  }
}

struct WalkActivityExpandedDetails: View {
  let state: WalkActivityAttributes.ContentState
  let isStale: Bool

  var body: some View {
    VStack(spacing: 6) {
      WalkActivityStatusView(status: state.status, isStale: isStale)
      HStack(spacing: 16) {
        WalkActivityMetric(.pace, state: state)
        Spacer(minLength: 0)
        WalkActivityMetric(.steps, state: state)
      }
    }
    // The expanded island has a fixed height and clips content near its rounded edges.
    .padding(.horizontal, 8)
    .dynamicTypeSize(...DynamicTypeSize.xLarge)
  }
}

private struct WalkActivityStatusView: View {
  let status: WalkActivityStatus
  let isStale: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(status.displayLabel)
        .font(.subheadline.weight(.semibold))
      if isStale {
        Label("Updates stopped", systemImage: "exclamationmark.circle")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    }
  }
}

extension WalkActivityStatus {
  var displayLabel: LocalizedStringKey {
    switch self {
    case .recording: "Recording"
    case .paused: "Paused"
    case .waitingForLocation: "Waiting for location"
    case .needsAttention: "Recording interrupted"
    case .finished: "Finished"
    }
  }
}

struct WalkActivityClock: View {
  let state: WalkActivityAttributes.ContentState
  let alignment: TextAlignment

  var body: some View {
    timer
      .monospacedDigit()
      .multilineTextAlignment(alignment)
      .lineLimit(1)
      .minimumScaleFactor(0.65)
      .accessibilityLabel(Text("Walking time"))
      .accessibilityValue(timer)
  }

  private var timer: Text {
    Text(
      timerInterval: state.walkingClockStart...Date.distantFuture,
      pauseTime: state.clockPausedAt, countsDown: false, showsHours: true
    )
  }
}

struct WalkActivityMetric: View {
  enum Kind {
    case distance, pace, steps

    var label: LocalizedStringKey {
      switch self {
      case .distance: "Distance"
      case .pace: "Average pace"
      case .steps: "Steps"
      }
    }
  }

  @Environment(\.locale) private var locale
  let kind: Kind
  let state: WalkActivityAttributes.ContentState

  init(_ kind: Kind, state: WalkActivityAttributes.ContentState) {
    self.kind = kind
    self.state = state
  }

  var body: some View {
    let formatting = MetricFormatting(locale: locale)
    let value: String
    let accessibility: String
    switch kind {
    case .distance:
      value = formatting.distance(state.distance)
      accessibility = formatting.distance(state.distance, width: .wide)
    case .pace:
      value = formatting.pace(secondsPerMeter: state.averagePace, distance: state.distance)
      accessibility = formatting.paceAccessibility(
        secondsPerMeter: state.averagePace, distance: state.distance)
    case .steps:
      value = formatting.steps(state.steps)
      accessibility = formatting.stepsAccessibility(state.steps)
    }
    return VStack(alignment: .leading, spacing: 2) {
      Text(kind.label)
        .font(.caption)
        .foregroundStyle(.secondary)
      Text(verbatim: value)
        .font(.headline.monospacedDigit())
        .lineLimit(1)
        .minimumScaleFactor(0.65)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(kind.label))
    .accessibilityValue(Text(verbatim: accessibility))
  }
}
