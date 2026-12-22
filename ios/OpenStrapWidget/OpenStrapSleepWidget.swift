//
//  OpenStrapSleepWidget.swift
//  OpenStrapWidget
//
//  Last night, on its own. The one number people look for before they open
//  anything, and the moment they want it — first unlock of the morning — is the
//  moment a lock-screen widget is on screen anyway.
//
//  On the home screen it is the Sleep face (WidgetFaces.swift).
//

import WidgetKit
import SwiftUI

struct SleepEntry: TimelineEntry {
  var date: Date
  let snap: SW.Snapshot

  var fresh: Bool { SW.fresh(snap, at: date) }
  static let placeholder = SleepEntry(date: Date(), snap: .placeholder)
}

struct SleepProvider: TimelineProvider {
  func placeholder(in context: Context) -> SleepEntry { .placeholder }

  func getSnapshot(in context: Context, completion: @escaping (SleepEntry) -> Void) {
    completion(context.isPreview ? .placeholder : SleepEntry(date: Date(), snap: SW.read()))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<SleepEntry>) -> Void) {
    let snap = SW.read()
    completion(SW.timeline(snap, Date()) { SleepEntry(date: $0, snap: snap) })
  }
}

private struct SleepRectangularView: View {
  let snap: SW.Snapshot
  var body: some View {
    let r = snap.sleep
    VStack(alignment: .leading, spacing: 2) {
      Text("Last night").font(.system(size: 11, weight: .semibold)).widgetAccentable()
      Text(r.value).font(.system(size: 16, weight: .bold))
      Text(r.measured
           ? [r.sub, snap.efficiency >= 0 ? "\(snap.efficiency)% efficient" : nil]
              .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "   ")
           : r.why)
        .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(2)
    }
  }
}

struct OpenStrapSleepWidgetEntryView: View {
  @Environment(\.widgetFamily) var family
  var entry: SleepEntry

  var body: some View {
    content.strapBackground(family)
  }

  @ViewBuilder private var content: some View {
    if !entry.fresh {
      SW.NoData()
    } else {
      switch family {
      case .accessoryCircular:
        let r = entry.snap.sleep
        // An arc only when there is a need to measure the night against.
        if r.measured, r.frac >= 0 {
          Gauge(value: min(r.frac, 1)) {
            Image(systemName: "moon.fill")
          } currentValueLabel: {
            Text(r.value).minimumScaleFactor(0.5)
          }
          .gaugeStyle(.accessoryCircular)
          .widgetAccentable()
        } else {
          // Measured but unscaled (no learned need) prints the duration with no
          // ring; absent prints the glyph and the word alone. Neither draws an
          // arc, because an arc at zero reads as a night with no sleep in it.
          VStack(spacing: 0) {
            Image(systemName: "moon.fill").font(.system(size: 13)).widgetAccentable()
            Text(r.measured ? r.value : "SLEEP")
              .font(.system(size: 10, weight: .semibold)).minimumScaleFactor(0.6)
          }
        }
      case .accessoryRectangular: SleepRectangularView(snap: entry.snap)
      case .accessoryInline:
        Text(entry.snap.sleep.measured
             ? "Slept \(entry.snap.sleep.value)"
             : "Locus · \(entry.snap.sleep.value.lowercased())")
      default: Face(kind: .sleep, data: entry.snap.face)
      }
    }
  }
}

struct OpenStrapSleepWidget: Widget {
  let kind: String = "OpenStrapSleepWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: SleepProvider()) { entry in
      OpenStrapSleepWidgetEntryView(entry: entry)
    }
    .configurationDisplayName("Sleep")
    .description("Your sleep score.")
    .contentMarginsDisabled()
    .supportedFamilies([.systemSmall, .accessoryCircular,
                        .accessoryRectangular, .accessoryInline])
  }
}
