//
//  OpenStrapOvernightWidget.swift
//  OpenStrapWidget
//
//  The two things the band actually MEASURED while you slept: nocturnal HRV
//  (RMSSD, from beat-to-beat intervals) and resting heart rate. Everything else
//  on a widget is a composite of them.
//
//  Lock screen only: on the home screen the pair is part of the Rings face.
//
//  HRV IS DRAWN AGAINST YOUR OWN BASELINE AND NOTHING ELSE. Full ring at or
//  above it. With no baseline there is no denominator, so there is no arc —
//  this used to divide by a hardcoded 100, a number that exists nowhere in the
//  pipeline.
//

import WidgetKit
import SwiftUI

struct OvernightEntry: TimelineEntry {
  var date: Date
  let snap: SW.Snapshot

  var fresh: Bool { SW.fresh(snap, at: date) }
  static let placeholder = OvernightEntry(date: Date(), snap: .placeholder)

  var hrvFrac: Double {
    guard snap.hrv >= 0, snap.hrvBaseline > 0 else { return -1 }
    return min(Double(snap.hrv) / Double(snap.hrvBaseline), 1)
  }

  /// Why there are no overnight numbers, as the app said it — the held-over
  /// night's reason first, then the night's own. Empty when nothing said why,
  /// in which case the widget says the value is missing and stops there rather
  /// than inventing a cause.
  var why: String {
    if !snap.overnightWhy.isEmpty { return snap.overnightWhy }
    return snap.sleep.why
  }

  var hasAny: Bool { snap.hrv >= 0 || snap.rhr >= 0 }
}

struct OvernightProvider: TimelineProvider {
  func placeholder(in context: Context) -> OvernightEntry { .placeholder }

  func getSnapshot(in context: Context, completion: @escaping (OvernightEntry) -> Void) {
    completion(context.isPreview ? .placeholder : OvernightEntry(date: Date(), snap: SW.read()))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<OvernightEntry>) -> Void) {
    let snap = SW.read()
    completion(SW.timeline(snap, Date()) { OvernightEntry(date: $0, snap: snap) })
  }
}

struct OpenStrapOvernightWidgetEntryView: View {
  @Environment(\.widgetFamily) var family
  var entry: OvernightEntry

  var body: some View {
    content.strapBackground(family)
  }

  private var line: String {
    let s = entry.snap
    let parts = [s.hrv >= 0 ? "HRV \(s.hrv) ms" : nil,
                 s.rhr >= 0 ? "RHR \(s.rhr)" : nil].compactMap { $0 }
    return parts.isEmpty ? "" : parts.joined(separator: "   ")
  }

  @ViewBuilder private var content: some View {
    if !entry.fresh {
      SW.NoData()
    } else {
      switch family {
      case .accessoryCircular:
        if entry.snap.hrv >= 0, entry.hrvFrac >= 0 {
          Gauge(value: entry.hrvFrac) {
            Text("HRV")
          } currentValueLabel: {
            Text("\(entry.snap.hrv)")
          }
          .gaugeStyle(.accessoryCircular)
          .widgetAccentable()
        } else {
          VStack(spacing: 0) {
            Image(systemName: "waveform.path.ecg").font(.system(size: 14)).widgetAccentable()
            Text(entry.snap.hrv >= 0 ? "\(entry.snap.hrv)" : "HRV")
              .font(.system(size: 10, weight: .semibold))
          }
        }
      case .accessoryRectangular:
        VStack(alignment: .leading, spacing: 2) {
          Text("Overnight").font(.system(size: 11, weight: .semibold)).widgetAccentable()
          Text(entry.hasAny ? line : "Not measured")
            .font(.system(size: 15, weight: .bold))
          Text(entry.hasAny
               ? (entry.snap.hrvBaseline > 0 ? "Your baseline \(entry.snap.hrvBaseline) ms" : "")
               : entry.why)
            .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(2)
        }
      case .accessoryInline:
        Text(entry.snap.hrv >= 0 ? "HRV \(entry.snap.hrv) ms" : "Locus · HRV not measured")
      default: EmptyView()
      }
    }
  }
}

struct OpenStrapOvernightWidget: Widget {
  let kind: String = "OpenStrapOvernightWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: OvernightProvider()) { entry in
      OpenStrapOvernightWidgetEntryView(entry: entry)
    }
    .configurationDisplayName("Overnight")
    .description("Last night's HRV against your own baseline, and resting heart rate.")
    .supportedFamilies([.accessoryCircular,
                        .accessoryRectangular, .accessoryInline])
  }
}
