//
//  OpenStrapWidget.swift
//  OpenStrapWidget
//
//  The home/lock-screen face of the app's daily snapshot. Nothing else: this is
//  a local-first app with no backend and no account, so there is nothing for a
//  widget to fetch. `WidgetService.refresh()` publishes after every derive and
//  on every foreground; that is the only refresh there is.
//
//  On the home screen it is the Dials face (WidgetFaces.swift); the families
//  here are the lock screen's, which Android has no place for.
//
//  HONESTY: nothing here may look current when it isn't, and nothing here may
//  look measured when it isn't.
//
//   · Freshness is computed at RENDER time from `updated_at`, not from the
//     `has_data` bool frozen at push time — see `SW.fresh`.
//   · The four ring states (measured / calibrating / unscaled / absent) arrive
//     resolved from Dart. Before that this file drew one dimmed empty circle
//     for every absence, so "four more nights and this fills in" and "the band
//     recorded nothing all night" were the same picture, forever.
//   · An absence is a WORD and a reason, never a dash and never an arc at zero
//     — an arc at zero reads as a score of zero, which is a lie about the user.
//

import WidgetKit
import SwiftUI

// MARK: - Model

struct OpenStrapEntry: TimelineEntry {
  var date: Date
  let snap: SW.Snapshot

  var fresh: Bool { SW.fresh(snap, at: date) }

  static let placeholder = OpenStrapEntry(date: Date(), snap: .placeholder)
}

// MARK: - Provider

struct Provider: TimelineProvider {
  func placeholder(in context: Context) -> OpenStrapEntry { .placeholder }

  func getSnapshot(in context: Context, completion: @escaping (OpenStrapEntry) -> Void) {
    completion(context.isPreview
               ? .placeholder
               : OpenStrapEntry(date: Date(), snap: SW.read()))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<OpenStrapEntry>) -> Void) {
    let snap = SW.read()
    completion(SW.timeline(snap, Date()) { OpenStrapEntry(date: $0, snap: snap) })
  }
}

// MARK: - Accessory families

private struct AccessoryCircularView: View {
  let snap: SW.Snapshot
  var body: some View {
    let r = snap.recovery
    // No Gauge when there is no score: a gauge at zero is indistinguishable
    // from a recovery OF zero.
    if r.measured, r.frac >= 0 {
      Gauge(value: min(r.frac, 1)) {
        Text("RCV")
      } currentValueLabel: {
        Text(r.value)
      }
      .gaugeStyle(.accessoryCircular)
      .widgetAccentable()
    } else {
      VStack(spacing: 0) {
        Image(systemName: "bolt.heart").font(.system(size: 15)).widgetAccentable()
        Text("RCV").font(.system(size: 9, weight: .semibold))
      }
    }
  }
}

private struct AccessoryRectangularView: View {
  let snap: SW.Snapshot
  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(snap.recovery.measured
           ? "Recovery \(snap.recovery.value)"
           : "Recovery · \(snap.recovery.value)")
        .font(.system(size: 13, weight: .bold)).widgetAccentable()
      // Only the rings that are actually reporting. An absent metric is left
      // out of the line rather than printed as a dash.
      Text(pair("Strain", snap.strain, "Sleep", snap.sleep))
        .font(.system(size: 13, weight: .semibold))
      Text(snap.recovery.measured && !snap.recovery.sub.isEmpty
           ? snap.recovery.sub
           : firstWhy)
        .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
    }
  }

  private var firstWhy: String {
    for r in [snap.recovery, snap.sleep, snap.strain] where !r.why.isEmpty { return r.why }
    return ""
  }

  private func pair(_ aLabel: String, _ a: SW.RingData,
                    _ bLabel: String, _ b: SW.RingData) -> String {
    [a.measured ? "\(aLabel) \(a.value)" : nil,
     b.measured ? "\(bLabel) \(b.value)" : nil]
      .compactMap { $0 }.joined(separator: "   ")
  }
}

// MARK: - Widget

struct OpenStrapWidgetEntryView: View {
  @Environment(\.widgetFamily) var family
  var entry: OpenStrapEntry

  var body: some View {
    content.strapBackground(family)
  }

  @ViewBuilder private var content: some View {
    if !entry.fresh {
      SW.NoData()
    } else {
      switch family {
      case .accessoryCircular: AccessoryCircularView(snap: entry.snap)
      case .accessoryRectangular: AccessoryRectangularView(snap: entry.snap)
      case .accessoryInline:
        Text(entry.snap.recovery.measured
             ? "Recovery \(entry.snap.recovery.value)"
             : "Locus · \(entry.snap.recovery.value.lowercased())")
      default: Face(kind: .dials, data: entry.snap.face)
      }
    }
  }
}

struct OpenStrapWidget: Widget {
  let kind: String = "OpenStrapWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: Provider()) { entry in
      OpenStrapWidgetEntryView(entry: entry)
    }
    .configurationDisplayName("Dials")
    .description("Sleep, recovery and strain as three dials.")
    .contentMarginsDisabled()
    .supportedFamilies([.systemMedium,
                        .accessoryCircular, .accessoryRectangular, .accessoryInline])
  }
}
