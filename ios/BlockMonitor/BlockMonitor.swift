import DeviceActivity

/// Woken by Screen Time at midnight and when a five-minute pass runs out.
class BlockMonitor: DeviceActivityMonitor {
  override func intervalDidStart(for activity: DeviceActivityName) {
    AppBlock.apply()
  }

  override func intervalDidEnd(for activity: DeviceActivityName) {
    if activity == AppBlock.pass { AppBlock.endPass() }
  }
}
