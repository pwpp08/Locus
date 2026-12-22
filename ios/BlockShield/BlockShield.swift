import ManagedSettings
import ManagedSettingsUI
import UIKit

/// What a blocked app shows instead of itself: the words of Android's blocked
/// screen (app_blocked_screen.dart). iOS lays the shield out; there is no ring.
class BlockShield: ShieldConfigurationDataSource {
  private func shield(_ name: String?) -> ShieldConfiguration {
    let left = AppBlock.passesLeft
    let lines = [
      "\(name ?? "This") opens \(AppBlock.needs).",
      AppBlock.progress,
      left > 0 ? "\(left) of \(AppBlock.passesPerDay) passes left today"
        : "No extra minutes left today",
    ]
    let blue = UIColor(red: 0, green: 147 / 255, blue: 231 / 255, alpha: 1)
    return ShieldConfiguration(
      backgroundBlurStyle: .systemUltraThinMaterialDark,
      backgroundColor: UIColor(red: 18 / 255, green: 22 / 255, blue: 25 / 255, alpha: 0.9),
      icon: UIImage(named: "LocusMark"),
      title: .init(text: "Goal not reached yet", color: .white),
      subtitle: .init(text: lines.filter { !$0.isEmpty }.joined(separator: "\n"),
                      color: UIColor(white: 1, alpha: 0.7)),
      primaryButtonLabel: .init(text: "Close", color: .white),
      primaryButtonBackgroundColor: blue,
      secondaryButtonLabel: left > 0
        ? .init(text: "+\(AppBlock.passMinutes) minutes", color: .white) : nil)
  }

  override func configuration(shielding application: Application) -> ShieldConfiguration {
    shield(application.localizedDisplayName)
  }
  override func configuration(shielding application: Application,
                              in category: ActivityCategory) -> ShieldConfiguration {
    shield(application.localizedDisplayName)
  }
  override func configuration(shielding webDomain: WebDomain) -> ShieldConfiguration {
    shield(webDomain.domain)
  }
  override func configuration(shielding webDomain: WebDomain,
                              in category: ActivityCategory) -> ShieldConfiguration {
    shield(webDomain.domain)
  }
}
