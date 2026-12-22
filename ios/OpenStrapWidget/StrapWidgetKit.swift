//
//  StrapWidgetKit.swift
//  OpenStrapWidget
//
//  The snapshot reader, the type and the no-data card, shared by every widget that
//  renders what the app publishes into the App Group (OpenStrapWidget, the
//  Sleep widget and the Overnight widget). One namespace rather than free
//  functions and `extension Color` statics, because the Live Activity files
//  already own a `Pal` and a `Color.ink` of their own and two of those in one
//  module is a fight nobody wins.
//
//  WHAT THIS SIDE IS ALLOWED TO DECIDE: layout, and nothing else. The numbers,
//  their labels, what they are out of, whether a ring is a reading or
//  calibration progress, and why one is missing all arrive already resolved —
//  see `WidgetService.push` (lib/widget/widget_service.dart), which mirrors
//  `RingTrio` on Home. Rules that used to live here in Swift AND in Kotlin AND
//  in Dart disagreed about the same day; there is one copy now.
//

import WidgetKit
import CoreText
import SwiftUI

enum SW {
  static let appGroup = AppGroup.identifier

  // MARK: - Theme (lib/ui2/theme.dart)

  static func c(_ hex: Int) -> Color {
    Color(red: Double((hex >> 16) & 0xFF) / 255,
          green: Double((hex >> 8) & 0xFF) / 255,
          blue: Double(hex & 0xFF) / 255)
  }

  /// The app is dark only, and so are its widgets.
  static let pal = (ink: c(0xF1F5F9), ink3: c(0x7F8DA0))

  // MARK: - Type (F, lib/ui2/theme.dart)

  /// The numeral ramp. Tabular so a value never jitters its own layout, and SF
  /// Pro Text rather than the rounded face — the app's numbers are not round.
  static func num(_ size: CGFloat) -> Font {
    .system(size: size, weight: .bold).monospacedDigit()
  }
  /// The app's own faces, read out of the app the extension ships inside
  /// rather than bundled twice. By file, not by name: every Figtree weight
  /// carries the same PostScript name. The system font stands in if one is
  /// missing.
  private static func face(_ file: String) -> CTFontDescriptor? {
    let app = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
    let url = app.appendingPathComponent(
      "Frameworks/App.framework/flutter_assets/assets/fonts/\(file).ttf")
    return (CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor])?.first
  }
  private static let dDin = face("DDINNums/DDINNums-700")
  private static let figtree = face("Figtree/Figtree-500")
  private static let figtreeBold = face("Figtree/Figtree-700")
  private static let superBubble = face("SuperBubble/SuperBubble-Regular")

  private static func font(_ d: CTFontDescriptor?, _ size: CGFloat, _ fallback: Font) -> Font {
    d.map { Font(CTFontCreateWithFontDescriptor($0, size, nil)) } ?? fallback
  }
  /// D-DIN: the digits and . , : % + only.
  static func numeral(_ size: CGFloat) -> Font { font(dDin, size, num(size)) }
  static func words(_ size: CGFloat, bold: Bool = false) -> Font {
    font(bold ? figtreeBold : figtree, size,
         .system(size: size, weight: bold ? .bold : .medium))
  }
  static func wordmark(_ size: CGFloat) -> Font {
    font(superBubble, size, .system(size: size, weight: .black))
  }

  // MARK: - Freshness

  /// How old the snapshot may be before the widget stops presenting it as
  /// today's answer. The app pushes after every derive and on every foreground,
  /// so under normal use this is refreshed each morning; 26 h is one whole
  /// missed wake cycle plus grace for a wandering wake time.
  ///
  /// Kept in step with the same constant on the Watch (WatchMetrics.swift), in
  /// Siri (OpenStrapIntents.swift) and on Android (StrapWidgets.kt) — four
  /// separate build targets, so it cannot be one declaration.
  static let staleAfter: TimeInterval = 26 * 3600

  // MARK: - Snapshot

  /// One home ring as Dart resolved it. `state` is the same four-way split the
  /// phone draws: a reading, calibration progress, or an absence with the
  /// pipeline's own reason attached.
  struct RingData {
    let state: Int      // 0 measured · 1 calibrating · 2 absent
    let value: String   // the number, or the absence IN WORDS — never a dash
    let sub: String     // what it is out of, the band, or the nights banked
    let why: String     // absent rings only
    let frac: Double    // negative = nothing honest to sweep

    var measured: Bool { state == 0 }
    var calibrating: Bool { state == 1 }

  }

  struct Snapshot {
    let hasData: Bool
    let updatedAt: Int          // epoch sec of the last push, 0 = unknown
    let tier: Int               // -1 not scored · 0 rest · 1 easy · 2 steady · 3 good
    let recovery, strain, sleep: RingData
    let hrv, hrvBaseline, rhr, efficiency: Int  // -1 = none
    /// Why the overnight figures are missing, when they are held over from a
    /// night that is not today's. "" when they are today's own.
    let overnightWhy: String
    /// The painted home-screen faces; nil from an app version without them.
    let face: FaceData?

    /// Has any ring at all been published? False for a snapshot written by an
    /// app version older than the rings — every value would be the empty
    /// string, which draws three circles with nothing in them. It heals on the
    /// first push (the app publishes on every foreground), and until then the
    /// no-data state is the honest picture.
    var usable: Bool {
      !recovery.value.isEmpty || !strain.value.isEmpty || !sleep.value.isEmpty
    }

    static let placeholder = Snapshot(
      hasData: true, updatedAt: Int(Date().timeIntervalSince1970), tier: 3,
      recovery: RingData(state: 0, value: "72", sub: "Good to go", why: "", frac: 0.72),
      strain: RingData(state: 0, value: "12.4", sub: "of 21", why: "", frac: 12.4 / 21),
      sleep: RingData(state: 0, value: "7h 17m", sub: "of 7h 45m", why: "", frac: 437.0 / 465),
      hrv: 62, hrvBaseline: 58, rhr: 54, efficiency: 91,
      overnightWhy: "", face: .sample)
  }

  private static func ring(_ d: UserDefaults?, _ key: String) -> RingData {
    RingData(
      state: d?.object(forKey: "ring_\(key)_state") as? Int ?? 2,
      value: d?.string(forKey: "ring_\(key)_value") ?? "",
      sub: d?.string(forKey: "ring_\(key)_sub") ?? "",
      why: d?.string(forKey: "ring_\(key)_why") ?? "",
      frac: d?.object(forKey: "ring_\(key)_frac") as? Double ?? -1)
  }

  static func read() -> Snapshot {
    let d = UserDefaults(suiteName: appGroup)
    func i(_ k: String) -> Int { d?.object(forKey: k) as? Int ?? -1 }
    return Snapshot(
      hasData: d?.bool(forKey: "has_data") ?? false,
      updatedAt: d?.object(forKey: "updated_at") as? Int ?? 0,
      tier: i("readiness_tier"),
      recovery: ring(d, "recovery"), strain: ring(d, "strain"), sleep: ring(d, "sleep"),
      hrv: i("hrv"), hrvBaseline: i("hrv_baseline"), rhr: i("rhr"),
      efficiency: i("sleep_efficiency"),
      overnightWhy: d?.string(forKey: "overnight_why") ?? "", face: FaceData.read())
  }

  /// Is [s] still today's answer AS OF [date]?
  ///
  /// `has_data` alone is not enough and never was: it is frozen the moment Dart
  /// writes it, so a phone that has not synced for a week keeps a week-old
  /// readiness on the home screen looking exactly like this morning's. Measured
  /// against the ENTRY's date rather than `Date()` so WidgetKit can render the
  /// flip from a timeline entry it already holds. An unknown timestamp is not a
  /// claim of staleness (matching `WidgetService.isStale`).
  static func fresh(_ s: Snapshot, at date: Date) -> Bool {
    guard s.hasData, s.usable else { return false }
    guard s.updatedAt > 0 else { return true }
    return date.timeIntervalSince1970 - Double(s.updatedAt) <= staleAfter
  }

  /// The instant [s] stops being today's answer, or nil if it already is not.
  static func stalenessDeadline(_ s: Snapshot, after date: Date) -> Date? {
    guard s.hasData, s.updatedAt > 0 else { return nil }
    let at = Date(timeIntervalSince1970: Double(s.updatedAt) + staleAfter)
    return at > date ? at : nil
  }

  /// The one timeline policy all three snapshot widgets share: now, the moment
  /// the snapshot goes stale (so the honest empty state appears with no process
  /// wake and no budget spent), and an hourly re-read as belt and braces.
  static func timeline<E: TimelineEntry>(
    _ s: Snapshot, _ now: Date, _ make: (Date) -> E
  ) -> Timeline<E> {
    var entries = [make(now)]
    if let deadline = stalenessDeadline(s, after: now) { entries.append(make(deadline)) }
    let next = Calendar.current.date(byAdding: .hour, value: 1, to: now)
      ?? now.addingTimeInterval(3600)
    return Timeline(entries: entries, policy: .after(next))
  }

  // MARK: - Views

  /// `has_data` is false, or the snapshot has aged past [staleAfter]. Say that;
  /// do not render last week's readiness at full confidence.
  struct NoData: View {
    @Environment(\.widgetFamily) var family

    var body: some View {
      let p = SW.pal
      switch family {
      case .accessoryCircular:
        Image(systemName: "bolt.heart").font(.system(size: 18)).widgetAccentable()
      case .accessoryRectangular:
        VStack(alignment: .leading, spacing: 2) {
          Text("No recent data").font(.system(size: 13, weight: .bold)).widgetAccentable()
          Text("Open Locus and sync your band.")
            .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(2)
        }
      case .accessoryInline:
        Text("Locus · no recent data")
      default:
        VStack(spacing: 6) {
          Image(systemName: "bolt.heart").font(.system(size: 22)).foregroundStyle(p.ink3)
          Text("No recent data").font(.system(size: 14, weight: .semibold)).foregroundStyle(p.ink)
          Text("Open Locus and sync your band.")
            .font(.system(size: 11)).multilineTextAlignment(.center).foregroundStyle(p.ink3)
        }
        .padding(12)
      }
    }
  }
}

extension View {
  /// Home-screen families get the app's page; accessory families must stay
  /// clear so the lock screen's own material shows through.
  func strapBackground(_ family: WidgetFamily) -> some View {
    containerBackground(for: .widget) {
      if family == .systemSmall || family == .systemMedium { FaceGround() }
    }
  }
}
