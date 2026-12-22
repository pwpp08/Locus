# Syncing with iOS Shortcuts

## Sync Data

On iOS 16 and later, add **Locus → Sync Data** to a shortcut. Pair your band in Locus and allow Bluetooth first. The action syncs the band without opening the app.

**Ignore Connectivity Errors** (off by default): when Bluetooth is off or the band is out of range, the action returns a `Skipped:` result instead of an error. Pairing, permission and other errors are still reported.

For a personal automation, pick a Time of Day trigger and **Run Immediately**. Several triggers a day give several chances to sync; none of them guarantee the band is in range.

The action has about 25 seconds, including app startup. A large backlog can need more than one run, or open Locus to catch up.

### Results

- **Band data synchronized:** the transfer finished and light processing was started.
- **Sync is incomplete:** it ran out of time or the transfer stopped early. Saved data is kept; run it again.
- **A sync request is already active:** another sync owns the band, so nothing new was started.
- **Skipped:** Bluetooth was unavailable or the band was unreachable, with the option on.

## Sync Data (Long Running)

On iOS 27, builds made with Xcode 27 also expose **Sync Data (Long Running)**. Same sync and **Ignore Connectivity Errors** option as Sync Data, but iOS gives it extended background time. Locus caps it at ten minutes including startup; iOS may stop it sooner. Cancelling or timing out keeps everything already saved.

iOS shows its own progress Live Activity with a stop button. Progress counts saved batches and stays indeterminate, since the band doesn't report a total up front.

## Open Locus and Sync

Brings the app forward and runs the same sync. Use it interactively, not from locked-phone automations.

## Buzz Band

Buzzes the band from any shortcut or automation, or by asking Siri. When the band is not connected yet, the buzz waits until it is.

iOS gives an app no way to start a shortcut, so there is no counterpart to the Android "sync finished" broadcast.

## Native tests

```sh
flutter build ios --simulator --debug
cd ios
xcodebuild -workspace Runner.xcworkspace -scheme Runner \
  -destination "id=$SIMULATOR_ID" -only-testing:RunnerTests \
  BUILD_DIR="$PWD/../build/ios" CODE_SIGNING_ALLOWED=NO \
  APP_BUNDLE_IDENTIFIER=wtf.openstrap.locus.shortcuttests \
  APP_GROUP_IDENTIFIER=group.wtf.openstrap.locus.shortcuttests test
```

The `ShortcutIntents` scheme runs the system-invocation tests. It needs Xcode 27, an iOS 27 simulator, and a development-signed build.
