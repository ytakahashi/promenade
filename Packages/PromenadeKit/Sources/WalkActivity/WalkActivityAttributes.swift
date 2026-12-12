import ActivityKit
import Foundation

public struct WalkActivityAttributes: ActivityAttributes {
  /// Identifies the walk when the app reattaches to an activity after relaunch.
  public let sessionID: UUID

  public init(sessionID: UUID) {
    self.sessionID = sessionID
  }

  public struct ContentState: Codable, Hashable, Sendable {
    public var status: WalkActivityStatus
    /// The base date for the elapsed walking time, excluding pauses and interruptions.
    public var walkingClockStart: Date
    /// The date at which to freeze the clock, or `nil` to count up to the current time.
    public var clockPausedAt: Date?
    /// Filtered route distance in meters.
    public var distance: Double
    /// Seconds per meter, or `nil` when undefined. Formatting applies the display threshold.
    public var averagePace: Double?
    /// `nil` when steps have not been measured.
    public var steps: Int?

    public init(
      status: WalkActivityStatus, walkingClockStart: Date, clockPausedAt: Date?,
      distance: Double, averagePace: Double?, steps: Int?
    ) {
      self.status = status
      self.walkingClockStart = walkingClockStart
      self.clockPausedAt = clockPausedAt
      self.distance = distance
      self.averagePace = averagePace
      self.steps = steps
    }
  }
}

public enum WalkActivityStatus: String, Codable, Hashable, Sendable {
  case recording
  case paused
  case waitingForLocation
  case needsAttention
  case finished
}
