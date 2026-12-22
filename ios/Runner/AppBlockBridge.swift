import FamilyControls
import Flutter
import SwiftUI

/// "openstrap/app_block" on iOS. Screen Time never tells an app which apps were
/// picked, only opaque tokens, so the list stays on this side.
///
/// Needs Apple's Family Controls entitlement, which a free developer account
/// cannot sign. `available` is false in a build without it (LocusScreenTime in
/// Info.plist, set by SCREEN_TIME in ios/Config) and the app hides the feature.
enum AppBlockBridge {
  @MainActor
  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "openstrap/app_block", binaryMessenger: messenger)
    guard #available(iOS 16.0, *),
          Bundle.main.object(forInfoDictionaryKey: "LocusScreenTime") as? String == "YES" else {
      channel.setMethodCallHandler { _, result in result(false) }
      return
    }
    channel.setMethodCallHandler { call, result in
      let args = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "available": result(true)
      case "configure":
        AppBlock.configure(
          enabled: args["enabled"] as? Bool ?? false, metDay: args["metDay"] as? String,
          needs: args["needs"] as? String ?? "", progress: args["progress"] as? String ?? "")
        result(nil)
      case "serviceEnabled":
        result(AuthorizationCenter.shared.authorizationStatus == .approved)
      case "requestAccess":
        Task { @MainActor in
          try? await AuthorizationCenter.shared.requestAuthorization(for: .individual)
          result(AuthorizationCenter.shared.authorizationStatus == .approved)
        }
      case "pickedCount": result(AppBlock.selection.count)
      case "pickApps": pick(result)
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  @available(iOS 16.0, *)
  @MainActor
  private static func pick(_ result: @escaping FlutterResult) {
    var top = UIApplication.shared.connectedScenes
      .compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }.first
    while let next = top?.presentedViewController { top = next }
    guard let top else {
      result(AppBlock.selection.count)
      return
    }
    let sheet = UIHostingController(rootView: AppPicker(selection: AppBlock.selection) { picked in
      if let picked {
        AppBlock.selection = picked
        AppBlock.apply()
      }
      top.dismiss(animated: true)
      result(AppBlock.selection.count)
    })
    // Leaves by its own buttons, so Dart always gets its answer.
    sheet.isModalInPresentation = true
    top.present(sheet, animated: true)
  }
}

@available(iOS 16.0, *)
extension FamilyActivitySelection {
  var count: Int { applicationTokens.count + categoryTokens.count + webDomainTokens.count }
}

@available(iOS 16.0, *)
private struct AppPicker: View {
  @State var selection: FamilyActivitySelection
  let done: (FamilyActivitySelection?) -> Void

  var body: some View {
    NavigationStack {
      FamilyActivityPicker(selection: $selection)
        .navigationTitle("Apps to block")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button("Cancel") { done(nil) } }
          ToolbarItem(placement: .confirmationAction) { Button("Done") { done(selection) } }
        }
    }
    .preferredColorScheme(.dark)
  }
}
