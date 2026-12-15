import Formatting
import SwiftUI
import WalkActivity

struct WalkActivityLockScreen: View {
  let state: WalkActivityAttributes.ContentState
  let isStale: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 12) {
        WalkActivityHeader(status: state.status, isStale: isStale, logoSize: 28)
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
      WalkActivityHeader(status: state.status, isStale: isStale, logoSize: 20)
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

/// Identifies the app, and adds the status only when the walk is not being recorded normally.
private struct WalkActivityHeader: View {
  let status: WalkActivityStatus
  let isStale: Bool
  let logoSize: CGFloat

  var body: some View {
    HStack(spacing: 8) {
      // Extensions cannot load the app's icon. ActivityKit also rejects images larger than the
      // presentation, so this is a separate, small asset.
      Image(.appLogo)
        .resizable()
        .frame(width: logoSize, height: logoSize)
        .clipShape(.rect(cornerRadius: logoSize * 0.225, style: .continuous))
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: Self.appName)
          .font(.subheadline.weight(.semibold))
          .lineLimit(1)
          .minimumScaleFactor(0.65)
        if isStale {
          Label("Updates stopped", systemImage: "exclamationmark.circle")
            .font(.caption)
            .foregroundStyle(.secondary)
        } else if status != .recording {
          Text(status.displayLabel)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: Self.appName))
    .accessibilityValue(Text(isStale ? "Updates stopped" : status.displayLabel))
  }

  // The extension's bundle has its own display name, so it cannot supply the app's name.
  private static let appName = "Promenade"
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
