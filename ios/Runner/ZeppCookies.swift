import Flutter
import WebKit

/// The Zepp sign-in's cookies. Its token cookie is HttpOnly, so page script
/// cannot read it; the web view's own store can.
enum ZeppCookies {
  static func register(messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "openstrap/zepp_cookies", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        let store = WKWebsiteDataStore.default().httpCookieStore
        switch call.method {
        case "get":
          let raw = (call.arguments as? [String: Any])?["url"] as? String ?? ""
          let host = URL(string: raw)?.host ?? ""
          store.getAllCookies { all in
            result(all.filter { cookie($0, isFor: host) }
              .map { "\($0.name)=\($0.value)" }.joined(separator: "; "))
          }
        case "clear":
          WKWebsiteDataStore.default().removeData(
            ofTypes: [WKWebsiteDataTypeCookies], modifiedSince: .distantPast
          ) { result(nil) }
        default: result(FlutterMethodNotImplemented)
        }
      }
  }

  private static func cookie(_ c: HTTPCookie, isFor host: String) -> Bool {
    c.domain.hasPrefix(".")
      ? host == c.domain.dropFirst() || host.hasSuffix(c.domain) : host == c.domain
  }
}
