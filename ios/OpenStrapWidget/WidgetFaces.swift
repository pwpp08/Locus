//
//  WidgetFaces.swift
//  The home-screen faces, drawn as lib/widget/widget_faces.dart draws them for
//  Android: the same cards, dials and measures. Drawn here rather than shown
//  as the app's own pictures because iOS lets a backgrounded app compute a new
//  score but not render one, and an old picture under a new date would be
//  wrong. What each ring says is decided in Dart (`face_data`); this is layout.
//

import SwiftUI
import WidgetKit

struct FaceData: Codable {
  struct Ring: Codable {
    var value: String
    var suffix: String
    /// False when `value` is an absence in words.
    var numeric: Bool
    var frac: Double?
    var color: Int
    /// The strain target: its range and tick, as fractions of the turn.
    var band: [Double]?
    var tick: Double?
  }
  var sleep, recovery, strain: Ring
  var hrv, calories: Int?
  /// Today's minutes in low, medium and high stress; nil until there is
  /// enough of a reading to split.
  var stress: [Int]?

  static func read() -> FaceData? {
    AppGroup.defaults?.string(forKey: "face_data")
      .flatMap { try? JSONDecoder().decode(FaceData.self, from: Data($0.utf8)) }
  }

  static let sample = FaceData(
    sleep: Ring(value: "84", suffix: "%", numeric: true, frac: 0.84, color: 0x7BA1BB),
    recovery: Ring(value: "72", suffix: "%", numeric: true, frac: 0.72, color: 0x16EC06),
    strain: Ring(value: "12.4", suffix: "", numeric: true, frac: 12.4 / 21, color: 0x0093E7),
    hrv: 62, calories: 2140, stress: [420, 180, 45])
}

enum FaceKind {
  case dials, ringsWide, rings, sleep, recovery, strain, stress
  var wide: Bool { self == .dials || self == .ringsWide }
}

/// The page's gradient, ST.ground.
struct FaceGround: View {
  var body: some View { Self.fill }
  private static let fill = LinearGradient(
  stops: zip([0x343D46, 0x2F383F, 0x2A333A, 0x242A30, 0x1F2428, 0x1B1E23,
              0x111518, 0x0F1316, 0x0E1215, 0x0C1013],
             [0, 0.06, 0.12, 0.21, 0.30, 0.36, 0.48, 0.61, 0.79, 1])
    .map { Gradient.Stop(color: SW.c($0), location: $1) },
  startPoint: .top, endPoint: .bottom)
}

struct Face: View {
  let kind: FaceKind
  let data: FaceData?

  var body: some View {
    if let d = data {
      let batt = BatteryStore.read()
      Canvas { c, size in
        // Measured in the reference's points, 162 tall; the card itself is
        // whatever size this phone gives the widget.
        let w = kind.wide ? 344.0 : 162.0
        let k = min(size.width / w, size.height / 162)
        c.translateBy(x: (size.width - w * k) / 2, y: (size.height - 162 * k) / 2)
        c.scaleBy(x: k, y: k)
        FacePainter(c: c, w: w, d: d, batt: batt).paint(kind)
      } symbols: {
        Image("LocusMark").renderingMode(.template).resizable()
          .frame(width: 64, height: 64).foregroundStyle(ink).tag(MarkTag.ink)
        Image("LocusMark").renderingMode(.template).resizable()
          .frame(width: 64, height: 64).foregroundStyle(grey).tag(MarkTag.grey)
      }
      .accessibilityLabel(label(d))
    } else {
      SW.NoData()
    }
  }

  private func label(_ d: FaceData) -> String {
    func r(_ name: String, _ x: FaceData.Ring) -> String { "\(name) \(x.value)\(x.suffix)" }
    switch kind {
    case .dials: return [r("Sleep", d.sleep), r("Recovery", d.recovery), r("Strain", d.strain)]
      .joined(separator: ", ")
    case .ringsWide, .rings: return "\(r("Recovery", d.recovery)), \(r("Strain", d.strain))"
    case .sleep: return r("Sleep", d.sleep)
    case .recovery: return r("Recovery", d.recovery)
    case .strain: return r("Strain", d.strain)
    case .stress: return d.stress.map { "High stress today, \($0[2]) minutes" } ?? "No stress reading"
    }
  }
}

private enum MarkTag { case ink, grey }
private let ink = Color.white
private let grey = SW.c(0x8D9296)
private let light = SW.c(0xD9DCDE)

/// FacePainter in widget_faces.dart, part for part.
private struct FacePainter {
  let c: GraphicsContext
  let w: Double
  let d: FaceData
  let batt: BatteryEntry

  func paint(_ kind: FaceKind) {
    switch kind {
    case .dials: dials()
    case .ringsWide: ringsWide()
    case .rings: ringsSmall()
    case .sleep: single(d.sleep, "SLEEP")
    case .recovery: single(d.recovery, "RECOVERY")
    case .strain: single(d.strain, "STRAIN")
    case .stress: stress()
    }
  }

  // ── parts ──

  private func num(_ s: String, _ size: Double, _ color: Color) -> Text {
    Text(s).font(SW.numeral(size)).foregroundColor(color)
  }
  private func caps(_ s: String, _ size: Double, _ color: Color) -> Text {
    Text(s).font(SW.words(size, bold: true)).tracking(size * 0.12).foregroundColor(color)
  }
  /// A figure and its unit, the unit at .6 of it, on one baseline.
  private func figure(_ value: String, _ unit: String, _ size: Double, _ color: Color) -> Text {
    unit.isEmpty ? num(value, size, color)
      : Text("\(num(value, size, color))\(num(unit, size * 0.6, color))")
  }
  /// `ax` 0 puts the left edge at x, 0.5 the middle, 1 the right edge.
  private func put(_ t: Text, _ x: Double, _ y: Double, ax: Double = 0.5) {
    c.draw(t, at: CGPoint(x: x, y: y), anchor: UnitPoint(x: ax, y: 0.5))
  }

  private func arc(_ x: Double, _ y: Double, _ r: Double, _ line: Double,
                   _ from: Double, _ sweep: Double, _ color: Color) {
    let p = Path { p in
      p.addArc(center: CGPoint(x: x, y: y), radius: r,
               startAngle: .degrees(from * 360 - 90),
               endAngle: .degrees((from + sweep) * 360 - 90), clockwise: false)
    }
    c.stroke(p, with: .color(color), lineWidth: line)
  }

  private func ring(_ x: Double, _ y: Double, _ dia: Double, _ line: Double,
                    _ r: FaceData.Ring) {
    let rad = dia / 2 - line / 2
    arc(x, y, rad, line, 0, 1, .white.opacity(0.14))
    if let b = r.band, b.count == 2 {
      arc(x, y, rad, line, b[0], b[1] - b[0], .white.opacity(0.24))
    }
    if let f = r.frac, f > 0 { arc(x, y, rad, line, 0, min(f, 1), SW.c(r.color)) }
    if let t = r.tick {
      let a = t * 2 * .pi - .pi / 2
      var p = Path()
      p.move(to: CGPoint(x: x + cos(a) * (dia / 2 - line), y: y + sin(a) * (dia / 2 - line)))
      p.addLine(to: CGPoint(x: x + cos(a) * dia / 2, y: y + sin(a) * dia / 2))
      c.stroke(p, with: .color(ink), lineWidth: line * 0.26)
    }
  }

  /// One line of words in a ring, shrunk until it fits.
  private func words(_ x: Double, _ y: Double, _ dia: Double, _ s: String) {
    var size = dia * 0.14
    var t: Text
    repeat {
      t = Text(s).font(SW.words(size, bold: true)).foregroundColor(grey)
      size -= 0.5
    } while size > 7 && c.resolve(t).measure(in: CGSize(width: 999, height: 99)).width > dia * 0.7
    put(t, x, y)
  }

  private func dial(_ x: Double, _ y: Double, _ dia: Double, _ r: FaceData.Ring,
                    figure size: Double) {
    ring(x, y, dia, dia * 0.078, r)
    if r.numeric {
      put(figure(r.value, r.suffix, dia * size, ink), x, y)
    } else {
      words(x, y, dia, r.value)
    }
  }

  private func mark(_ tag: MarkTag, _ x: Double, _ y: Double, _ size: Double) {
    guard let m = c.resolveSymbol(id: tag) else { return }
    c.draw(m, in: CGRect(x: x - size / 2, y: y - size / 2, width: size, height: size))
  }

  private func battery(stacked: Bool) {
    guard batt.hasData else { return }
    let color = batt.stale ? grey : light
    let right = w - (stacked ? 14 : 16), y = stacked ? 16.0 : 23.0
    let cell = CGRect(x: right - 16.1, y: y - 3.5, width: 14.5, height: 7)
    c.stroke(Path(roundedRect: cell, cornerRadius: 1.8), with: .color(color), lineWidth: 1)
    c.fill(Path(roundedRect: CGRect(x: cell.maxX + 0.6, y: y - 1.7, width: 1.3, height: 3.4),
                cornerRadius: 0.6), with: .color(color))
    c.fill(Path(roundedRect: CGRect(x: cell.minX + 1.3, y: cell.minY + 1.3,
                                    width: batt.t * 11.9, height: 4.4),
                cornerRadius: 0.9), with: .color(color))
    let t = num("\(batt.pct)%", 11, ink)
    stacked ? put(t, right, 32, ax: 1) : put(t, cell.minX - 5, y, ax: 1)
  }

  // ── faces ──

  private func dials() {
    put(Text("LOCUS").font(SW.wordmark(16)).tracking(1.4).foregroundColor(SW.c(0xA4A9AD)),
        w / 2, 22)
    battery(stacked: false)
    let col = (w - 25) / 3
    for (i, r, name) in [(0.0, d.sleep, "SLEEP"), (1.0, d.recovery, "RECOVERY"),
                         (2.0, d.strain, "STRAIN")] {
      let x = 12.5 + col * (i + 0.5)
      dial(x, 80.5, 77, r, figure: 0.31)
      put(caps(name, 10.7, ink), x, 134)
    }
  }

  /// Strain outside, recovery inside, the mark in the middle.
  private func twoRings(_ x: Double, _ y: Double, _ dia: Double) {
    let line = dia * 0.066
    ring(x, y, dia, line, d.strain)
    ring(x, y, dia * 0.77, line, d.recovery)
    mark(.ink, x, y, dia * 0.2)
  }

  private func short(_ r: FaceData.Ring, _ size: Double) -> Text {
    figure(r.numeric ? r.value : "--", r.numeric ? r.suffix : "", size, SW.c(r.color))
  }

  private func ringsSmall() {
    battery(stacked: true)
    twoRings(w / 2, 78, 107)
    put(short(d.recovery, 14), 16, 139, ax: 0)
    put(short(d.strain, 14), w - 16, 139, ax: 1)
  }

  private func ringsWide() {
    battery(stacked: false)
    twoRings(w / 2, 78, 104)
    func side(_ x: Double, _ ax: Double, _ r: FaceData.Ring, _ name: String,
              _ sub: String, _ value: String) {
      put(short(r, 16), x, 55.5, ax: ax)
      put(caps(name, 10.7, SW.c(r.color)), x, 72, ax: ax)
      put(caps(sub, 10.7, grey), x, 94, ax: ax)
      put(num(value, 14.5, grey), x, 111, ax: ax)
    }
    side(w / 2 - 69, 1, d.recovery, "RECOVERY", "HRV", d.hrv.map(String.init) ?? "--")
    side(w / 2 + 69, 0, d.strain, "STRAIN", "CALORIES", d.calories.map {
      $0 < 1000 ? "\($0)" : String(format: "%d,%03d", $0 / 1000, $0 % 1000)
    } ?? "--")
  }

  private func foot(_ name: String) {
    mark(.grey, 24, 141, 16)
    put(caps(name, 10.7, ink), w / 2, 145)
  }

  private func single(_ r: FaceData.Ring, _ name: String) {
    battery(stacked: true)
    dial(w / 2, 78, 104, r, figure: 0.3)
    foot(name)
  }

  private func stress() {
    battery(stacked: true)
    let dia = 104.0, line = dia * 0.078, x = w / 2, y = 78.0
    arc(x, y, dia / 2 - line / 2, line, 0, 1, .white.opacity(0.14))
    let total = Double(d.stress?.reduce(0, +) ?? 0)
    if let m = d.stress, m.count == 3, total > 0 {
      var at = 0.0
      let gap = 0.02 / (2 * Double.pi)
      for (v, color) in zip(m, [0x70AADA, 0x02C986, 0xFFA624]) {
        let sweep = Double(v) / total
        if sweep > gap * 2 {
          arc(x, y, dia / 2 - line / 2, line, at + gap / 2, sweep - gap, SW.c(color))
        }
        at += sweep
      }
      put(num(String(format: "%d:%02d", m[2] / 60, m[2] % 60), dia * 0.26, ink), x, y - 6)
      put(caps("HIGH", 9, grey), x, y + 15)
    } else {
      words(x, y, dia, "No stress reading")
    }
    foot("DAY STRESS")
  }
}

// MARK: - The faces with no lock-screen sibling

private struct FaceEntryView: View {
  let kind: FaceKind
  let entry: OpenStrapEntry
  var body: some View {
    Face(kind: kind, data: entry.fresh ? entry.snap.face : nil)
      .containerBackground(for: .widget) { FaceGround() }
  }
}

private func face(_ id: String, _ kind: FaceKind, _ name: LocalizedStringKey,
                  _ about: LocalizedStringKey) -> some WidgetConfiguration {
  StaticConfiguration(kind: id, provider: Provider()) { FaceEntryView(kind: kind, entry: $0) }
    .configurationDisplayName(name)
    .description(about)
    .contentMarginsDisabled()
    .supportedFamilies([kind.wide ? .systemMedium : .systemSmall])
}

struct RingsWideWidget: Widget {
  var body: some WidgetConfiguration {
    face("RingsWideWidget", .ringsWide, "Rings",
         "Strain and recovery as rings, with HRV and calories.")
  }
}
struct RingsWidget: Widget {
  var body: some WidgetConfiguration {
    face("RingsWidget", .rings, "Rings", "Strain and recovery as rings.")
  }
}
struct RecoveryWidget: Widget {
  var body: some WidgetConfiguration {
    face("RecoveryWidget", .recovery, "Recovery", "Your recovery score.")
  }
}
struct StrainWidget: Widget {
  var body: some WidgetConfiguration {
    face("StrainWidget", .strain, "Strain", "Your strain today.")
  }
}
struct StressWidget: Widget {
  var body: some WidgetConfiguration {
    face("StressWidget", .stress, "Day stress",
         "Today split into low, medium and high stress.")
  }
}
