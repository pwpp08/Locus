//
//  LiveActivityBridge.swift
//  Drives the workout Live Activity from Flutter over "openstrap/live_activity":
//  start / update / strength / end, and completeSet / adjustSet back. The iOS
//  half of LiveActivityNotifier.kt.
//

import ActivityKit
import Flutter
import Foundation
import UIKit

enum LiveActivityBridge {
  @MainActor
  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "openstrap/live_activity", binaryMessenger: messenger)
    guard #available(iOS 16.2, *) else { return }
    let card = WorkoutCard(channel: channel)
    WorkoutActions.completeSet = { await card.completeSet() }
    WorkoutActions.step = { await card.step(reps: $0, load: $1) }
    channel.setMethodCallHandler { call, result in
      let args = call.arguments as? [String: Any]
      Task { @MainActor in
        switch call.method {
        case "start": await card.start(args ?? [:])
        case "update": await card.update(args ?? [:])
        case "strength": await card.strength(args)
        case "end": await card.end()
        default:
          result(FlutterMethodNotImplemented)
          return
        }
        result(true)
      }
    }
  }
}

@available(iOS 16.2, *)
@MainActor
private final class WorkoutCard {
  private typealias Card = Activity<WorkoutActivityAttributes>
  private let channel: FlutterMethodChannel
  private var state = WorkoutActivityAttributes.ContentState(timerStart: Date())

  init(channel: FlutterMethodChannel) { self.channel = channel }

  func start(_ a: [String: Any]) async {
    let startedAt = num(a, "startedAtMs").map {
      Date(timeIntervalSince1970: $0.doubleValue / 1000)
    } ?? Date()
    if a["keep"] as? Bool == true, !Card.activities.isEmpty { return }
    // Relaunched behind the lock screen (the band's Bluetooth does that) with
    // the workout still going: iOS lets only an app in front start a card, so
    // the one already up is carried on with.
    if UIApplication.shared.applicationState == .background, !Card.activities.isEmpty {
      state = .init(timerStart: startedAt)
      return await push()
    }
    // One at a time, and a leftover from a process that died mid-workout goes
    // too. Waited for: an unawaited end used to race the request below.
    await end()
    guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
    state = .init(timerStart: startedAt)
    do {
      _ = try Card.request(
        attributes: .init(
          sessionName: a["name"] as? String ?? "Live session",
          imperial: a["imperial"] as? Bool ?? false),
        content: .init(state: state, staleDate: nil))
    } catch {
      NSLog("LiveActivity start failed: \(error)")
    }
  }

  func update(_ a: [String: Any]) async {
    let hr = num(a, "hr")?.intValue ?? 0
    state.hr = hr > 0 ? hr : nil
    state.zone = min(max(num(a, "zone")?.intValue ?? 0, 0), 5)
    state.zonePos = min(max(num(a, "zonePos")?.doubleValue ?? 0, 0), 6)
    state.strain = num(a, "strain")?.doubleValue
    state.calories = num(a, "calories")?.intValue
    state.distanceKm = num(a, "distanceKm")?.doubleValue
    state.paceSecPerKm = num(a, "paceSecPerKm")?.doubleValue
    let elapsed = num(a, "elapsedSec")?.intValue
    if let elapsed {
      // Moved only when it is really off, so a push every few seconds does not
      // make the counting digits jitter.
      let from = Date().addingTimeInterval(-Double(elapsed))
      if abs(from.timeIntervalSince(state.timerStart)) > 1.5 { state.timerStart = from }
    }
    state.pausedAtSec = a["paused"] as? Bool == true
      ? elapsed ?? Int(Date().timeIntervalSince(state.timerStart)) : nil
    await push()
  }

  func strength(_ a: [String: Any]?) async {
    state.strength = a.map {
      .init(name: $0["name"] as? String ?? "", set: $0["set"] as? String ?? "",
            reps: num($0, "reps")?.intValue ?? 0, kg: num($0, "kg")?.doubleValue,
            imperial: $0["imperial"] as? Bool ?? false,
            ref: ($0["ref"] as? String).flatMap { $0.isEmpty ? nil : $0 })
    }
    await push()
  }

  func end() async {
    for card in Card.activities { await card.end(nil, dismissalPolicy: .immediate) }
    state = .init(timerStart: Date())
  }

  /// The card changes at once; Dart is told, so the session's row and the set
  /// it logs follow.
  func step(reps: Int, load: Int) async {
    guard let next = state.strength?.stepped(reps: reps, load: load) else { return }
    state.strength = next
    channel.invokeMethod(
      "adjustSet", arguments: ["reps": next.reps, "kg": next.kg ?? NSNull()] as [String: Any])
    await push()
  }

  func completeSet() { channel.invokeMethod("completeSet", arguments: nil) }

  private func push() async {
    for card in Card.activities {
      await card.update(.init(state: state, staleDate: nil))
    }
  }

  private func num(_ a: [String: Any], _ key: String) -> NSNumber? { a[key] as? NSNumber }
}
