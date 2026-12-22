//
//  WorkoutActivity.swift
//  The live workout's Live Activity: what it carries and what its buttons do.
//  In both the Runner and the widget extension. ActivityKit matches the two by
//  type name and Codable shape, and one file is what keeps them the same.
//

import ActivityKit
import AppIntents
import Foundation

@available(iOS 16.1, *)
struct WorkoutActivityAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    /// Nil while no heart rate is arriving, and nil for every figure that was
    /// not measured: the card shows "--" or "–", never a confident 0.
    var hr: Int?
    var zone = 0
    /// 0..6: zone n's segment spans n to n + 1.
    var zonePos = 0.0
    var strain: Double?
    var calories: Int?
    var distanceKm: Double?
    var paceSecPerKm: Double?
    /// Where the timer counts from, pauses taken out.
    var timerStart: Date
    /// The clock's reading while paused; nil while running.
    var pausedAtSec: Int?
    /// A strength session's set, shown in place of the heart-rate card.
    var strength: StrengthSet?
  }

  struct StrengthSet: Codable, Hashable {
    var name: String
    /// "Set 1/4".
    var set: String
    var reps: Int
    /// Nil without a load.
    var kg: Double?
    var imperial: Bool
    /// "Last week 80 kg × 8", or nil.
    var ref: String?

    /// One press of a − or +: 2.5 kg, or 5 lb in pounds, as on Android.
    func stepped(reps dReps: Int, load dLoad: Int) -> StrengthSet {
      var next = self
      next.reps = min(max(reps + dReps, 0), 999)
      let unit = imperial ? 5 * 0.45359237 : 2.5
      if dLoad != 0 {
        if let kg {
          next.kg = min(max(kg + Double(dLoad) * unit, 0), 2000)
        } else if dLoad > 0 {
          next.kg = unit
        }
      }
      next.kg = next.kg.map { ($0 * 1000).rounded() / 1000 }
      return next
    }

    var loadText: String {
      guard let kg else { return "–" }
      let v = imperial ? kg / 0.45359237 : kg
      return abs(v - v.rounded()) < 0.05
        ? "\(Int(v.rounded()))" : String(format: "%.1f", v)
    }
  }

  var sessionName: String
  var imperial: Bool
}

/// The card's buttons run in the app's process, where LiveActivityBridge fills
/// these in; in the widget extension they stay nil.
enum WorkoutActions {
  static var completeSet: (() async -> Void)?
  static var step: ((_ reps: Int, _ load: Int) async -> Void)?
}

@available(iOS 17.0, *)
struct CompleteSetIntent: LiveActivityIntent {
  static var title: LocalizedStringResource = "Complete Set"
  static var isDiscoverable = false
  func perform() async throws -> some IntentResult {
    await WorkoutActions.completeSet?()
    return .result()
  }
}

@available(iOS 17.0, *)
struct StepSetIntent: LiveActivityIntent {
  static var title: LocalizedStringResource = "Change the set"
  static var isDiscoverable = false
  @Parameter(title: "Reps") var reps: Int
  @Parameter(title: "Load") var load: Int
  init() {}
  init(reps: Int = 0, load: Int = 0) {
    self.reps = reps
    self.load = load
  }
  func perform() async throws -> some IntentResult {
    await WorkoutActions.step?(reps, load)
    return .result()
  }
}
