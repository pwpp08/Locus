import XCTest

final class Shots: XCTestCase {
  let app = XCUIApplication(bundleIdentifier: "wtf.openstrap.locus")
  let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
  override func setUp() {
    continueAfterFailure = true
    // Flutter's screens keep animating; waiting for them to rest takes a
    // minute a query.
    let block: @convention(block) (AnyObject) -> Void = { _ in }
    for n in ["waitForQuiescenceIncludingAnimationsIdle:", "waitForQuiescenceIncludingAnimationsIdle:isPreEvent:"] {
      if let c = NSClassFromString("XCUIApplicationProcess"),
         let m = class_getInstanceMethod(c, NSSelectorFromString(n)) {
        method_setImplementation(m, imp_implementationWithBlock(block)); print("LABELS no wait: \(n)")
      }
    }
  }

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
  /// One snapshot, not one per element.
  func labels(_ tag: String, _ a: XCUIApplication? = nil) {
    let l = (a ?? app).debugDescription.components(separatedBy: "label: '").dropFirst()
      .compactMap { $0.components(separatedBy: "'").first }.filter { !$0.isEmpty }
    print("LABELS \(tag): \(l.prefix(120))".replacingOccurrences(of: "\n", with: " / "))
  }
  /// The lowest element with exactly this label.
  @discardableResult func tapExact(_ label: String) -> Bool {
    let q = app.descendants(matching: .any).matching(NSPredicate(format: "label ==[c] %@", label))
    guard q.firstMatch.waitForExistence(timeout: 5) else { print("NOT FOUND exact \(label)"); return false }
    q.element(boundBy: q.count - 1).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    return true
  }
  func press(_ x: Double, _ y: Double, _ t: TimeInterval) {
    springboard.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)).press(forDuration: t)
  }
  func island(_ tag: String) {
    XCUIDevice.shared.press(.home); shot("\(tag)-compact", after: 3)
    press(0.5, 0.03, 1.2); shot("\(tag)-expanded", after: 1); labels("\(tag)-expanded", springboard)
  }
  func lock(_ tag: String) {
    XCUIDevice.shared.press(.home); Thread.sleep(forTimeInterval: 1)
    XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton")); Thread.sleep(forTimeInterval: 2)
    XCUIDevice.shared.press(.home); shot("\(tag)-lock", after: 2); labels("\(tag)-lock", springboard)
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

  func test3Workout() {
    app.launch(); alerts(); Thread.sleep(forTimeInterval: 8)
    tap("Start a workout"); shot("menu", after: 1); labels("menu")
    tap("Track a workout live"); Thread.sleep(forTimeInterval: 2); tapExact("Walking")
    shot("start-1"); labels("start")
    // The page's title says the same: the button is at the foot.
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.92)).tap()
    alerts(); shot("live-app", after: 5); labels("live")
    island("run"); lock("run")
    let allow = springboard.buttons["Allow"].firstMatch
    if allow.waitForExistence(timeout: 3) { allow.tap() }; shot("run-lock-allowed", after: 2)
    app.activate(); Thread.sleep(forTimeInterval: 3)
    finish("run")
  }

  /// End on the expanded island, then whatever the app asks; the card must go.
  func finish(_ tag: String) {
    XCUIDevice.shared.press(.home); Thread.sleep(forTimeInterval: 2); press(0.5, 0.03, 1.2)
    Thread.sleep(forTimeInterval: 1); shot("\(tag)-end-0", after: 0)
    press(0.85, 0.142, 0.05); shot("\(tag)-end-1", after: 4); labels("\(tag)-end-1")
    if any("Save").waitForExistence(timeout: 3) {
      tapLast("Save"); shot("\(tag)-end-2", after: 5); labels("\(tag)-end-2")
    } else {
      print("NOT FOUND dialog after End")
      tap("Pause", wait: 2); Thread.sleep(forTimeInterval: 1); tap("End & Save", wait: 2); Thread.sleep(forTimeInterval: 1); tapLast("Save")
      shot("\(tag)-end-2", after: 5); labels("\(tag)-end-2")
    }
    XCUIDevice.shared.press(.home); shot("\(tag)-after-end", after: 4); labels("\(tag)-after-end", springboard)
  }
  func tapLast(_ label: String) {
    let q = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH[c] %@", label))
    guard q.count > 0 else { print("NOT FOUND last \(label)"); return }
    q.element(boundBy: q.count - 1).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
  }

  func test4Strength() {
    app.launch(); alerts(); Thread.sleep(forTimeInterval: 8)
    tapExact("Strength")
    shot("strength-1"); labels("strength-1")
    tap("Got it", wait: 2); tap("Quick start"); alerts(); shot("strength-2", after: 3); labels("strength-2")
    tap("Add exercise"); shot("strength-3", after: 3); labels("strength-3")
    for _ in 0..<2 { Thread.sleep(forTimeInterval: 1); tapLast("Next"); tapLast("Got it") }
    tapLast("Ab Crunch Machine"); Thread.sleep(forTimeInterval: 1); shot("strength-4", after: 1); tap("Add (1)")
    shot("strength-5", after: 3); labels("strength-5")
    island("set")
    for l in ["One rep more", "More weight", "Complete Set"] {
      let b = springboard.buttons[l].firstMatch
      if b.waitForExistence(timeout: 3) { b.tap(); shot("set-\(l.replacingOccurrences(of: " ", with: "-"))", after: 1) }
      else { print("NOT FOUND \(l)") }
    }
    lock("set")
    app.activate(); shot("strength-6", after: 3); labels("strength-6")
    tap("More", wait: 2); shot("strength-7", after: 1); tap("End workout", wait: 2); shot("strength-8", after: 2); labels("strength-8")
    tapLast("Save"); shot("strength-9", after: 5); labels("strength-9")
    XCUIDevice.shared.press(.home); shot("set-after-end", after: 4); labels("set-after-end", springboard)
  }
}
