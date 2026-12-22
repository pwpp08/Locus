import Foundation

/// The container the app and its extensions share. Compiled into all of them.
enum AppGroup {
  /// AltStore and SideStore re-sign the app under group names of their own and
  /// list them in `ALTAppGroups`, so the name in Info.plist is only used when
  /// this signature really holds it.
  static let identifier: String = {
    let info = Bundle.main.infoDictionary ?? [:]
    let configured = info["OpenStrapAppGroupIdentifier"] as? String
      ?? "group.wtf.openstrap.locus"
    let resigned = info["ALTAppGroups"] as? [String] ?? []
    return ([configured] + resigned).first {
      FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil
    } ?? configured
  }()

  static var defaults: UserDefaults? { UserDefaults(suiteName: identifier) }
}

/// Opening a screen of the app from a widget or a Live Activity: the app's own
/// URL scheme with the route Dart's tap router knows. SceneDelegate hands it on.
enum AppLink {
  static let host = "open"
  static func url(_ route: String) -> URL {
    var c = URLComponents()
    c.scheme = "wtf.openstrap.locus"
    c.host = host
    c.queryItems = [URLQueryItem(name: "route", value: route)]
    return c.url!
  }

  /// The route [url] asks for; nil for any other link (a sign-in coming back).
  static func route(_ url: URL) -> String? {
    guard let c = URLComponents(url: url, resolvingAgainstBaseURL: false),
          c.scheme == "wtf.openstrap.locus", c.host == host else { return nil }
    return c.queryItems?.first { $0.name == "route" }?.value
  }
}
