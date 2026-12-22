import XCTest

final class Shots: XCTestCase {
  let app = XCUIApplication(bundleIdentifier: "wtf.openstrap.locus")
  let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
  override func setUp() { continueAfterFailure = true }

  func shot(_ name: String, after: TimeInterval = 2) {
    Thread.sleep(forTimeInterval: after)
    try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/shots/\(name).png"))
  }
  func any(_ label: String, in a: XCUIApplication? = nil) -> XCUIElement {
    (a ?? app).descendants(matching: .any)
      .matching(NSPredicate(format: "label CONTAINS[c] %@", label)).firstMatch
  }
  @discardableResult func tap(_ label: String, wait: TimeInterval = 6) -> Bool {
    let e = any(label)
    guard e.waitForExistence(timeout: wait) else { print("NOT FOUND \(label)"); return false }
    e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    return true
  }
  func alerts() {
    for _ in 0..<4 {
      let a = springboard.alerts.firstMatch
      guard a.waitForExistence(timeout: 2) else { return }
      for l in ["Allow While Using App", "Allow", "OK", "Continue"] where a.buttons[l].exists {
        a.buttons[l].tap(); break
      }
    }
  }
  func labels(_ tag: String) {
    let l = app.descendants(matching: .any).allElementsBoundByIndex.prefix(150).map(\.label).filter { !$0.isEmpty }
    print("LABELS \(tag): \(l)")
  }

  func test1App() {
    app.launch(); alerts(); shot("home", after: 12); labels("home")
    for t in ["Health", "Community", "More"] { if tap(t) { shot("tab-\(t)"); labels(t) } }
    if tap("App settings") { shot("app-settings"); labels("app-settings") }
  }

  func test2Widgets() {
    XCUIDevice.shared.press(.home); Thread.sleep(forTimeInterval: 1); XCUIDevice.shared.press(.home)
    Thread.sleep(forTimeInterval: 2)
    springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72)).press(forDuration: 2.5)
    shot("sb-edit")
    let edit = springboard.buttons["Edit"]
    if edit.waitForExistence(timeout: 4) { edit.tap() }
    let add = any("Add Widget", in: springboard)
    if add.waitForExistence(timeout: 4) { add.tap() }
    Thread.sleep(forTimeInterval: 3)
    let search = springboard.searchFields.firstMatch
    if search.waitForExistence(timeout: 5) { search.tap(); search.typeText("Locus") }
    shot("sb-search", after: 3)
    let hit = springboard.cells.containing(NSPredicate(format: "label CONTAINS[c] 'Locus'")).firstMatch
    if hit.waitForExistence(timeout: 4) { hit.tap() } else { any("Locus", in: springboard).tap() }
    for i in 0..<12 {
      shot("widget-\(i)", after: 3)
      springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
        .press(forDuration: 0.05, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)))
    }
  }
}
