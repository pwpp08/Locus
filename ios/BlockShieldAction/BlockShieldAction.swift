import ManagedSettings

/// The shield's buttons: Close, and a five-minute pass.
class BlockShieldAction: ShieldActionDelegate {
  private func run<T: Codable>(_ action: ShieldAction, _ kind: String, _ token: T,
                               _ done: @escaping (ShieldActionResponse) -> Void) {
    switch action {
    case .secondaryButtonPressed:
      // With the pass taken the shield is already gone; without one, draw it
      // again with no passes left.
      done(AppBlock.takePass(kind, token) ? .none : .defer)
    default:
      done(.close)
    }
  }

  override func handle(action: ShieldAction, for application: ApplicationToken,
                       completionHandler: @escaping (ShieldActionResponse) -> Void) {
    run(action, "app", application, completionHandler)
  }

  override func handle(action: ShieldAction, for webDomain: WebDomainToken,
                       completionHandler: @escaping (ShieldActionResponse) -> Void) {
    run(action, "site", webDomain, completionHandler)
  }

  override func handle(action: ShieldAction, for category: ActivityCategoryToken,
                       completionHandler: @escaping (ShieldActionResponse) -> Void) {
    run(action, "category", category, completionHandler)
  }
}
