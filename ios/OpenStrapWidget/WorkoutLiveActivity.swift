//
//  WorkoutLiveActivity.swift
//  The live workout on the lock screen and in the Dynamic Island: the card
//  Android draws (LiveActivityNotifier.kt, live_card.xml), measure for measure.
//  In a strength session it is the set instead, with its steppers.
//

import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

// The card's colours, as LiveActivityNotifier.kt has them. Zone 0 is below
// zone 1; the app is dark only, and so is the card.
private let card = SW.c(0x121619)
private let track = SW.c(0x4A4F53)
private let blue = SW.c(0x0093E7)
private let zones = [0x8E9499, 0xAEC2CD, 0x479AC2, 0x59B896, 0xFBAC5D, 0xFF6422].map(SW.c)

private typealias WorkoutState = WorkoutActivityAttributes.ContentState
private let liveRoute = AppLink.url("/workouts/idle")
/// Opens the app, which asks before ending a workout that is really running.
private let endRoute = AppLink.url("/workouts/idle?end=1")

private extension WorkoutState {
  var tint: Color { zones[min(max(zone, 0), 5)] }
  var hrText: String { hr.map(String.init) ?? "--" }

  /// Distance and pace on a route, strain and calories otherwise.
  func figures(_ imperial: Bool) -> [(value: String, unit: String, label: String)] {
    if let distanceKm {
      let unit = imperial ? "mi" : "km"
      let pace = paceSecPerKm.map { imperial ? $0 * 1.609344 : $0 }
        .flatMap { (60...3600).contains($0) ? Int($0.rounded()) : nil }
      return [
        (String(format: "%.2f", imperial ? distanceKm / 1.609344 : distanceKm), unit, "DISTANCE"),
        (pace.map { String(format: "%d:%02d", $0 / 60, $0 % 60) } ?? "–",
         pace == nil ? "" : "/ \(unit)", "PACE"),
      ]
    }
    return [
      (strain.map { String(format: "%.1f", $0) } ?? "–", "", "STRAIN"),
      (calories.map(String.init) ?? "–", calories == nil ? "" : "kcal", "CALORIES"),
    ]
  }
}

/// The session's clock, counting by itself; still while paused.
private struct Clock: View {
  let state: WorkoutState
  var size: CGFloat = 19

  var body: some View {
    Group {
      if let s = state.pausedAtSec {
        Text(s >= 3600
             ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
             : String(format: "%d:%02d", s / 60, s % 60))
      } else {
        // A bare timer text takes all the width it is offered; the hidden
        // digits give it the width it needs.
        Text(verbatim: Date().timeIntervalSince(state.timerStart) >= 3540 ? "0:00:00" : "00:00")
          .hidden()
          .overlay(alignment: .trailing) {
            Text(state.timerStart, style: .timer).multilineTextAlignment(.trailing)
          }
      }
    }
    .font(SW.numeral(size))
    .lineLimit(1)
  }
}

/// Six segments, the live zone's lit, a white marker at the heart rate's place
/// and ZONE n under it. Without a heart rate it is the bare track.
private struct ZoneTrack: View {
  let state: WorkoutState

  var body: some View {
    Canvas { c, size in
      let gap = 3.0, y = 8.0, line = 3.0
      let seg = (size.width - gap * 5) / 6
      for i in 0..<6 {
        let x = Double(i) * (seg + gap)
        var p = Path()
        p.move(to: CGPoint(x: x + line / 2, y: y))
        p.addLine(to: CGPoint(x: x + seg - line / 2, y: y))
        c.stroke(p, with: .color(state.hr != nil && i == state.zone ? state.tint : track),
                 style: StrokeStyle(lineWidth: line, lineCap: .round))
      }
      guard state.hr != nil else { return }
      let zi = min(5, Int(state.zonePos))
      let within = min(max(state.zonePos - Double(zi), 0), 1)
      let mx = min(max(Double(zi) * (seg + gap) + within * seg, 7), size.width - 7)
      func dot(_ r: Double, _ color: Color) {
        c.fill(Path(ellipseIn: CGRect(x: mx - r, y: y - r, width: r * 2, height: r * 2)),
               with: .color(color))
      }
      dot(7.5, card)
      dot(6, .white)
      let label = c.resolve(Text("ZONE \(state.zone)")
        .font(SW.words(10, bold: true)).tracking(1.2).foregroundColor(state.tint))
      let w = label.measure(in: size).width
      c.draw(label, at: CGPoint(x: min(max(mx - w / 2, 0), size.width - w), y: size.height),
             anchor: .bottomLeading)
    }
    .frame(height: 30)
  }
}

private struct Figure: View {
  let value: String, unit: String, label: String
  var body: some View {
    VStack(spacing: 1) {
      HStack(alignment: .firstTextBaseline, spacing: 3) {
        Text(value).font(SW.numeral(19)).foregroundStyle(.white)
        if !unit.isEmpty {
          Text(unit).font(SW.words(12, bold: true)).foregroundStyle(.white.opacity(0.8))
        }
      }
      Text(label).font(SW.words(10, bold: true)).tracking(1)
        .foregroundStyle(.white.opacity(0.7))
    }
    .lineLimit(1).minimumScaleFactor(0.7)
    .frame(maxWidth: .infinity)
  }
}

private struct WorkoutCardView: View {
  let state: WorkoutState
  let imperial: Bool

  var body: some View {
    let f = state.figures(imperial)
    VStack(spacing: 8) {
      HStack(spacing: 0) {
        Image(systemName: "heart.fill").font(.system(size: 16)).foregroundStyle(state.tint)
        Text(state.hrText).font(SW.numeral(30)).foregroundStyle(.white)
          .contentTransition(.numericText()).padding(.leading, 6)
        Text("bpm").font(SW.words(15)).foregroundStyle(.white.opacity(0.9))
          .padding(.leading, 5).padding(.top, 6)
        Spacer(minLength: 8)
        HStack(spacing: 6) {
          Image(systemName: state.pausedAtSec == nil ? "stopwatch.fill" : "pause.fill")
            .font(.system(size: 15)).foregroundStyle(blue)
          Clock(state: state).foregroundStyle(.white)
        }
        .padding(.horizontal, 12).frame(height: 34)
        .background(.white.opacity(0.1), in: Capsule())
        Link(destination: endRoute) {
          Text("End").font(SW.words(14, bold: true)).foregroundStyle(.white)
            .padding(.horizontal, 12).frame(height: 34)
            .background(.white.opacity(0.1), in: Capsule())
        }
        .padding(.leading, 8)
      }
      ZoneTrack(state: state)
      HStack(spacing: 0) {
        Figure(value: f[0].value, unit: f[0].unit, label: f[0].label)
        Rectangle().fill(.white.opacity(0.2)).frame(width: 1, height: 34)
        Text("LOCUS").font(SW.wordmark(15)).tracking(1.2).foregroundStyle(zones[0])
          .frame(maxWidth: .infinity)
        Rectangle().fill(.white.opacity(0.2)).frame(width: 1, height: 34)
        Figure(value: f[1].value, unit: f[1].unit, label: f[1].label)
      }
    }
    .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 12)
    .background {
      GeometryReader { g in
        RadialGradient(colors: [state.tint.opacity(0.59), state.tint.opacity(0)],
                       center: UnitPoint(x: 0, y: 0.35),
                       startRadius: 0, endRadius: g.size.width * 0.55)
      }
    }
  }
}

// MARK: - A strength session's set

private struct Stepper: View {
  let label: String, value: String, less: String, more: String
  let down: StepSetIntent, up: StepSetIntent

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(label).font(SW.words(10, bold: true)).tracking(0.8)
        .foregroundStyle(.white.opacity(0.7))
      HStack(spacing: 0) {
        Button(intent: down) { glyph("minus") }.accessibilityLabel(less)
        Text(value).font(SW.numeral(17)).foregroundStyle(.white)
          .lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity)
          .contentTransition(.numericText())
        Button(intent: up) { glyph("plus") }.accessibilityLabel(more)
      }
      .buttonStyle(.plain)
      .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
    }
  }

  private func glyph(_ name: String) -> some View {
    Image(systemName: name).font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
      .frame(width: 44, height: 36).contentShape(Rectangle())
  }
}

private struct StrengthCardView: View {
  let set: WorkoutActivityAttributes.StrengthSet
  let state: WorkoutState

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Text(set.name).font(SW.words(16, bold: true)).foregroundStyle(.white).lineLimit(1)
        Text(set.set).font(SW.words(13)).foregroundStyle(.white.opacity(0.7))
          .lineLimit(1).fixedSize()
        Spacer(minLength: 4)
        Clock(state: state, size: 14).foregroundStyle(.white.opacity(0.7))
      }
      if let ref = set.ref {
        Text(ref).font(SW.words(12)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
      }
      SetControls(set: set)
    }
    .padding(.horizontal, 16).padding(.vertical, 10)
  }
}

private struct SetControls: View {
  let set: WorkoutActivityAttributes.StrengthSet
  var body: some View {
    HStack(alignment: .bottom, spacing: 8) {
      Stepper(label: "REPS", value: "\(set.reps)", less: "One rep less", more: "One rep more",
              down: StepSetIntent(reps: -1), up: StepSetIntent(reps: 1))
      Stepper(label: set.imperial ? "WEIGHT (LB)" : "WEIGHT (KG)", value: set.loadText,
              less: "Less weight", more: "More weight",
              down: StepSetIntent(load: -1), up: StepSetIntent(load: 1))
    }
    Button(intent: CompleteSetIntent()) {
      Text("Complete Set").font(SW.words(14, bold: true)).foregroundStyle(.white)
        .frame(maxWidth: .infinity).frame(height: 32)
        .background(blue, in: Capsule())
    }
    .buttonStyle(.plain)
  }
}

// MARK: - Widget

struct WorkoutLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
      Group {
        if let set = context.state.strength {
          StrengthCardView(set: set, state: context.state)
        } else {
          WorkoutCardView(state: context.state, imperial: context.attributes.imperial)
        }
      }
      .widgetURL(liveRoute)
      .activityBackgroundTint(card)
      .activitySystemActionForegroundColor(.white)
    } dynamicIsland: { context in
      let s = context.state
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          HStack(spacing: 6) {
            Image(systemName: "heart.fill").font(.system(size: 14)).foregroundStyle(s.tint)
            Text(s.hrText).font(SW.numeral(24)).foregroundStyle(.white)
              .contentTransition(.numericText())
          }
          .padding(.leading, 4)
        }
        DynamicIslandExpandedRegion(.trailing) {
          Clock(state: s, size: 20).foregroundStyle(.white).padding(.trailing, 4)
        }
        DynamicIslandExpandedRegion(.center) {
          Text(s.strength.map { "\($0.name) · \($0.set)" } ?? context.attributes.sessionName)
            .font(SW.words(13, bold: true)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
        }
        DynamicIslandExpandedRegion(.bottom) {
          if let set = s.strength {
            VStack(spacing: 6) { SetControls(set: set) }
          } else {
            let f = s.figures(context.attributes.imperial)
            VStack(spacing: 4) {
              ZoneTrack(state: s)
              HStack(spacing: 0) {
                Figure(value: f[0].value, unit: f[0].unit, label: f[0].label)
                Figure(value: f[1].value, unit: f[1].unit, label: f[1].label)
                Link(destination: endRoute) {
                  Text("End").font(SW.words(14, bold: true)).foregroundStyle(.white)
                    .padding(.horizontal, 16).frame(height: 32)
                    .background(.white.opacity(0.15), in: Capsule())
                }
              }
            }
          }
        }
      } compactLeading: {
        HStack(spacing: 3) {
          Image(systemName: "heart.fill").font(.system(size: 11)).foregroundStyle(s.tint)
          Text(s.hrText).font(SW.numeral(15)).foregroundStyle(.white)
        }
      } compactTrailing: {
        Clock(state: s, size: 15).foregroundStyle(.white)
      } minimal: {
        if s.hr == nil {
          Image(systemName: "heart.fill").font(.system(size: 12)).foregroundStyle(s.tint)
        } else {
          Text(s.hrText).font(SW.numeral(14)).foregroundStyle(s.tint)
        }
      }
      .widgetURL(liveRoute)
      .keylineTint(s.tint)
    }
  }
}
