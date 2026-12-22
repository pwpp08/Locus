//
//  AppBlock.swift
//  The goal app blocker on iOS: Screen Time shields the apps the person chose
//  until today's goal is met. In the Runner and its three Screen Time
//  extensions, which run while Dart may not. Dart decides the goal and writes
//  it here (AppBlockBridge); this only acts on it, as AppBlocker.kt does.
//

import DeviceActivity
import FamilyControls
import Foundation
import ManagedSettings

@available(iOS 16.0, *)
enum AppBlock {
  static let passMinutes = 5
  static let passesPerDay = 3

  static let day = DeviceActivityName("locus.day")
  static let pass = DeviceActivityName("locus.pass")
  private static let store = ManagedSettingsStore(named: .init("locus.goal"))
  private static var d: UserDefaults? { AppGroup.defaults }

  static var today: String { label(Date()) }
  private static func label(_ date: Date) -> String {
    let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
  }

  // MARK: - What the person chose, what Dart decided

  static var selection: FamilyActivitySelection {
    get {
      d?.data(forKey: "block_selection")
        .flatMap { try? JSONDecoder().decode(FamilyActivitySelection.self, from: $0) } ?? .init()
    }
    set { d?.set(try? JSONEncoder().encode(newValue), forKey: "block_selection") }
  }

  static func configure(enabled: Bool, metDay: String?, needs: String, progress: String) {
    d?.set(enabled, forKey: "block_on")
    d?.set(metDay, forKey: "block_met_day")
    d?.set(needs, forKey: "block_needs")
    d?.set(progress, forKey: "block_progress")
    d?.set(today, forKey: "block_progress_day")
    apply()
    let center = DeviceActivityCenter()
    if !enabled {
      center.stopMonitoring()
    } else if !center.activities.contains(day) {
      // Wakes the monitor at midnight, when yesterday's goal stops counting.
      try? center.startMonitoring(day, during: DeviceActivitySchedule(
        intervalStart: DateComponents(hour: 0, minute: 0),
        intervalEnd: DateComponents(hour: 23, minute: 59), repeats: true))
    }
  }

  /// "once you reach today's step goal", for the shield's sentence.
  static var needs: String { d?.string(forKey: "block_needs") ?? "" }
  /// "3,200 of 8,000 steps"; empty when it is not today's.
  static var progress: String {
    d?.string(forKey: "block_progress_day") == today
      ? d?.string(forKey: "block_progress") ?? "" : ""
  }

  // MARK: - The shield

  static func apply() {
    guard d?.bool(forKey: "block_on") == true, d?.string(forKey: "block_met_day") != today else {
      store.clearAllSettings()
      return
    }
    var apps = selection.applicationTokens
    var categories = selection.categoryTokens
    var sites = selection.webDomainTokens
    if passUntil > Date() {
      if let t: ApplicationToken = passed("app") { apps.remove(t) }
      if let t: ActivityCategoryToken = passed("category") { categories.remove(t) }
      if let t: WebDomainToken = passed("site") { sites.remove(t) }
    }
    store.shield.applications = apps.isEmpty ? nil : apps
    store.shield.applicationCategories = categories.isEmpty ? nil : .specific(categories)
    store.shield.webDomains = sites.isEmpty ? nil : sites
    store.shield.webDomainCategories = categories.isEmpty ? nil : .specific(categories)
  }

  // MARK: - Passes

  static var passesLeft: Int {
    d?.string(forKey: "block_pass_day") == today
      ? max(passesPerDay - (d?.integer(forKey: "block_pass_count") ?? 0), 0) : passesPerDay
  }
  private static var passUntil: Date {
    Date(timeIntervalSince1970: d?.double(forKey: "block_pass_until") ?? 0)
  }
  private static func passed<T: Codable>(_ kind: String) -> T? {
    guard d?.string(forKey: "block_pass_kind") == kind,
          let raw = d?.data(forKey: "block_pass_token") else { return nil }
    return try? JSONDecoder().decode(T.self, from: raw)
  }

  /// Spends one of today's passes on what was opened. False with none left, or
  /// when its end could not be scheduled: a pass that never ends is no pass.
  static func takePass<T: Codable>(_ kind: String, _ token: T) -> Bool {
    let left = passesLeft
    guard left > 0, let raw = try? JSONEncoder().encode(token) else { return false }
    let now = Date(), until = now.addingTimeInterval(Double(passMinutes) * 60)
    // Screen Time refuses an interval under 15 minutes, so this one began in
    // the past; only its end matters.
    func at(_ date: Date) -> DateComponents {
      Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
    }
    do {
      try DeviceActivityCenter().startMonitoring(pass, during: DeviceActivitySchedule(
        intervalStart: at(until.addingTimeInterval(-20 * 60)), intervalEnd: at(until),
        repeats: false))
    } catch {
      NSLog("[app-block] pass refused: \(error)")
      return false
    }
    d?.set(kind, forKey: "block_pass_kind")
    d?.set(raw, forKey: "block_pass_token")
    d?.set(until.timeIntervalSince1970, forKey: "block_pass_until")
    d?.set(today, forKey: "block_pass_day")
    d?.set(passesPerDay - left + 1, forKey: "block_pass_count")
    apply()
    return true
  }

  static func endPass() {
    d?.removeObject(forKey: "block_pass_until")
    apply()
  }
}
