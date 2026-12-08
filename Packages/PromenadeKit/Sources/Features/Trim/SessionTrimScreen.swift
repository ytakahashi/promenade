import Domain
import Formatting
import Foundation
import Persistence
import SwiftUI

/// The caller supplies a navigation container and connects successful saves to its reloads.
struct SessionTrimScreen: View {
  @State private var model: SessionTrimModel
  @State private var action: Task<Void, Never>?
  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale
  let saved: () -> Void

  init(model: SessionTrimModel, saved: @escaping () -> Void) {
    _model = State(initialValue: model)
    self.saved = saved
  }

  var body: some View {
    content
      .navigationTitle(Text("Trim Walk", bundle: .module))
      .navigationBarTitleDisplayMode(.inline)
      // A tab bar would cover the slider and the finish time when pushed from History or Statistics.
      .toolbar(.hidden, for: .tabBar)
      .navigationBarBackButtonHidden(model.isSaving)
      .interactiveDismissDisabled(model.isSaving)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button {
            action = Task.immediate { await model.requestSave() }
          } label: {
            Text("Save", bundle: .module)
          }
          .disabled(!model.canSave)
          .accessibilityIdentifier("trim.save")
        }
      }
      .task { await model.load() }
      .task(id: model.selectedDate) { await model.refreshMap() }
      .onDisappear {
        if !model.isSaving { action?.cancel() }
        model.leave()
      }
      .alert(
        Text("Trim Walk?", bundle: .module),
        isPresented: Binding(
          get: { model.phase == .confirming },
          set: { if !$0 { model.cancelConfirmation() } }
        )
      ) {
        Button(role: .destructive) {
          action = Task.immediate {
            if await model.confirmSave() {
              saved()
              dismiss()
            }
          }
        } label: {
          Text("Trim", bundle: .module)
        }
        Button(role: .cancel) {
          model.cancelConfirmation()
        } label: {
          Text("Cancel", bundle: .module)
        }
      } message: {
        if let confirmation = model.confirmation {
          let time = MetricFormatting(locale: locale).dateTime(
            confirmation.date, in: model.timeZone)
          if confirmation.stepsAvailable {
            Text("The route after \(time) will be deleted. This can't be undone.", bundle: .module)
          } else {
            Text(
              "The route after \(time) will be deleted. This can't be undone. Steps will be unavailable.",
              bundle: .module)
          }
        }
      }
      .alert(
        Text("Unable to Save Changes", bundle: .module),
        isPresented: Binding(
          get: { model.saveFailed }, set: { if !$0 { model.dismissFailure() } }
        )
      ) {
        Button {
          model.dismissFailure()
        } label: {
          Text("OK", bundle: .module)
        }
      } message: {
        Text("The walk hasn't changed. Try saving again.", bundle: .module)
      }
  }

  @ViewBuilder private var content: some View {
    if model.phase == .loading {
      ProgressView()
    } else if model.phase == .unavailable {
      ContentUnavailableView {
        Label {
          Text("Unable to Trim Walk", bundle: .module)
        } icon: {
          Image(systemName: "scissors")
        }
      } description: {
        Text("A finished walk with recorded locations is required.", bundle: .module)
      }
    } else {
      editor
        .overlay {
          if model.phase == .querying || model.isSaving {
            ZStack {
              Rectangle().fill(.regularMaterial)
              ProgressView {
                if model.isSaving {
                  Text("Saving Changes…", bundle: .module)
                } else {
                  Text("Checking Steps…", bundle: .module)
                }
              }
            }
          }
        }
    }
  }

  private var editor: some View {
    let formatting = MetricFormatting(locale: locale)
    return List {
      Section {
        if let map = model.map {
          SessionTrimMapView(content: map)
            .frame(height: 300)
            .overlay(alignment: .topTrailing) {
              if model.mapDate != model.selectedDate { ProgressView().padding() }
            }
            .listRowInsets(EdgeInsets())
        }
        if let distance = model.distance, let timing = model.timing {
          metrics(distance: distance, walking: timing.walking, formatting: formatting)
        }
      }
      Section {
        if let data = model.data {
          WalkSpeedChart(
            content: data.speedChart, timeZone: model.timeZone, selectedDate: model.selectedDate)
        }
        Slider(
          value: Binding(
            get: { model.selectedOffset }, set: { model.select(offset: $0) }
          ), in: model.sliderRange
        )
        .disabled(model.phase != .editing || model.data?.timeline.dates.count == 1)
        .accessibilityLabel(Text("Finish time", bundle: .module))
        .accessibilityValue(
          model.selectedDate.map { formatting.dateTime($0, in: model.timeZone) } ?? ""
        )
        .accessibilityAdjustableAction { direction in
          guard let index = model.selectedIndex, let data = model.data else { return }
          let next =
            direction == .increment
            ? min(index + 1, data.timeline.dates.count - 1) : max(index - 1, 0)
          model.select(offset: data.timeline.dates[next].timeIntervalSince(data.record.startDate))
        }
        .accessibilityIdentifier("trim.slider")
        if let date = model.selectedDate {
          LabeledContent {
            Text(verbatim: formatting.dateTime(date, in: model.timeZone))
          } label: {
            Text("Finish time", bundle: .module)
          }
        }
      } footer: {
        Text(
          "Choose where your walk ended. The route after this point will be removed.",
          bundle: .module)
      }
    }
    .monospacedDigit()
    .disabled(model.phase != .editing)
  }

  /// Sits above the slider so the values stay in view, and uncovered by the finger, while dragging.
  private func metrics(
    distance: Double, walking: TimeInterval, formatting: MetricFormatting
  ) -> some View {
    let distanceMetric = metric(
      Text("Distance", bundle: .module), value: formatting.distance(distance),
      accessibilityValue: formatting.distance(distance)
    )
    .accessibilityIdentifier("trim.distance")
    let walkingMetric = metric(
      Text("Walking time", bundle: .module), value: formatting.duration(walking),
      accessibilityValue: formatting.durationAccessibility(walking))
    return ViewThatFits(in: .horizontal) {
      HStack(alignment: .top, spacing: 16) {
        distanceMetric.frame(maxWidth: .infinity, alignment: .leading)
        walkingMetric.frame(maxWidth: .infinity, alignment: .leading)
      }
      VStack(alignment: .leading, spacing: 8) {
        distanceMetric
        walkingMetric
      }
    }
  }

  private func metric(_ title: Text, value: String, accessibilityValue: String) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      title
        .font(.caption)
        .foregroundStyle(.secondary)
      Text(verbatim: value)
        .font(.headline)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(title)
    .accessibilityValue(accessibilityValue)
  }
}

#if DEBUG
  #Preview("Trim a walk") {
    NavigationStack {
      SessionTrimScreen(
        model: SessionTrimModel(
          record: .previewFinished(pointCount: 600), route: .default,
          trimmer: PreviewSessionTrimmer(), querySteps: { _, _ in nil }), saved: {})
    }
  }

  #Preview("Long walk, large text") {
    NavigationStack {
      SessionTrimScreen(
        model: SessionTrimModel(
          record: .previewFinished(pointCount: 3600, pause: 4000), route: .default,
          trimmer: PreviewSessionTrimmer(), querySteps: { _, _ in nil }), saved: {})
    }
    .environment(\.dynamicTypeSize, .accessibility5)
  }

  #Preview("Single point") {
    NavigationStack {
      SessionTrimScreen(model: previewSparseModel(rejected: false), saved: {})
    }
  }

  #Preview("No accepted locations") {
    NavigationStack {
      SessionTrimScreen(model: previewSparseModel(rejected: true), saved: {})
    }
  }

  private func previewSparseModel(rejected: Bool) -> SessionTrimModel {
    var record = SessionRecord.previewFinished(pointCount: 20)
    var points = record.segments.flatMap(\.points)
    if rejected {
      for index in points.indices { points[index].horizontalAccuracy = 100 }
    } else {
      points = Array(points.prefix(1))
    }
    record.segments = [
      .init(
        index: 0, startDate: record.startDate, endDate: record.endDate,
        endReason: .finished, points: points)
    ]
    return SessionTrimModel(
      record: record, route: .default, trimmer: PreviewSessionTrimmer(),
      querySteps: { _, _ in nil })
  }

  private struct PreviewSessionTrimmer: SessionTrimming {
    func trimEnd(sessionID: UUID, at date: Date, steps: Int?) async throws {}
  }
#endif
