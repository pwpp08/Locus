import ActivityKit
import AppIntents
import CoreMotion
import Flutter
import SwiftUI

#if canImport(AlarmKit)
import AlarmKit
#endif

/// The phone's own alarm beside the band's buzz, on iOS 26 and up: a real
/// system alarm, which rings through silent mode and Focus. Below that every
/// call answers false and Dart falls back to a notification.
///
/// Dart arms one ring at a time (alarm_headsup.dart), so there is one id.
enum PhoneAlarm {
  fileprivate static var channel: FlutterMethodChannel?

  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "openstrap/phone_alarm", binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { call, result in
      #if canImport(AlarmKit)
      guard #available(iOS 26.0, *) else {
        result(false)
        return
      }
      let args = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "schedule":
        guard let at = (args["atMs"] as? NSNumber)?.doubleValue else {
          result(false)
          return
        }
        let title = args["title"] as? String ?? "Alarm"
        Task { @MainActor in
          result(await SystemAlarm.schedule(at: Date(timeIntervalSince1970: at / 1000), title: title))
        }
      case "ringing": result(SystemAlarm.ringing)
      case "cancel":
        SystemAlarm.cancel()
        result(true)
      default: result(FlutterMethodNotImplemented)
      }
      #else
      result(false)
      #endif
    }
  }

  static func cancel() {
    #if canImport(AlarmKit)
    if #available(iOS 26.0, *) { SystemAlarm.cancel() }
    #endif
  }
}

#if canImport(AlarmKit)
@available(iOS 26.0, *)
private enum SystemAlarm {
  struct Info: AlarmMetadata {}
  static let id = UUID(uuidString: "4C4F4355-5300-4000-8000-000000002010")!

  static var ringing: Bool {
    ((try? AlarmManager.shared.alarms) ?? []).contains { $0.id == id && $0.state == .alerting }
  }

  static func cancel() {
    // Stop is for one that rings, cancel for one that waits; the other throws.
    try? AlarmManager.shared.stop(id: id)
    try? AlarmManager.shared.cancel(id: id)
  }

  static func schedule(at date: Date, title: String) async -> Bool {
    do {
      // Asks the first time only.
      guard try await AlarmManager.shared.requestAuthorization() == .authorized else {
        return false
      }
      let alert = AlarmPresentation.Alert(
        title: "\(title)",
        stopButton: AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.fill"))
      _ = try await AlarmManager.shared.schedule(
        id: id,
        configuration: .alarm(
          schedule: .fixed(date),
          attributes: AlarmAttributes<Info>(
            presentation: AlarmPresentation(alert: alert),
            tintColor: Color(red: 0, green: 147 / 255, blue: 231 / 255)),
          stopIntent: AlarmStoppedIntent(),
          sound: .default))
      return true
    } catch {
      NSLog("[alarm] AlarmKit schedule failed: \(error)")
      return false
    }
  }
}

/// Stop on the phone's alarm: Dart stops the band's buzz too.
@available(iOS 26.0, *)
struct AlarmStoppedIntent: LiveActivityIntent {
  static var title: LocalizedStringResource = "Stop the alarm"
  static var isDiscoverable = false

  @MainActor
  func perform() async throws -> some IntentResult {
    PhoneAlarm.channel?.invokeMethod("stopped", arguments: nil)
    return .result()
  }
}
#endif

/// Shaking the phone answers the alarm: two jolts within two seconds, the
/// rule NativeChannels.kt uses.
final class PhoneShake {
  static let shared = PhoneShake()
  private let motion = CMMotionManager()
  private var jolts: [TimeInterval] = []

  func start(_ onShake: @escaping () -> Void) {
    guard motion.isAccelerometerAvailable, !motion.isAccelerometerActive else { return }
    jolts = []
    motion.accelerometerUpdateInterval = 0.02
    motion.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
      guard let self, let data else { return }
      let a = data.acceleration, now = data.timestamp
      let g = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot()
      if abs(g - 1) > 0.45, now - (self.jolts.last ?? 0) >= 0.08 { self.jolts.append(now) }
      self.jolts.removeAll { now - $0 > 2 }
      if self.jolts.count >= 2 {
        self.stop()
        PhoneAlarm.cancel()
        onShake()
      }
    }
  }

  func stop() {
    motion.stopAccelerometerUpdates()
    jolts = []
  }
}
