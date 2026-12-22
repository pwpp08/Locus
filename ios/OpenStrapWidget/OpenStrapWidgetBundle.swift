import SwiftUI
import WidgetKit

@main
struct OpenStrapWidgetBundle: WidgetBundle {
  // A builder holds ten; the faces make eleven.
  var body: some Widget {
    HomeWidgets().body
    OpenStrapOvernightWidget()
    OpenStrapBatteryWidget()
    WorkoutLiveActivity()
    OpenStrapBreathingLiveActivity()
  }
}

/// Android's seven faces, in its order.
struct HomeWidgets: WidgetBundle {
  var body: some Widget {
    OpenStrapWidget()
    RingsWideWidget()
    RingsWidget()
    OpenStrapSleepWidget()
    RecoveryWidget()
    StrainWidget()
    StressWidget()
  }
}
