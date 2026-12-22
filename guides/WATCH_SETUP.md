# Apple Watch app

The Watch app shows what the phone has worked out (recovery, strain, sleep, HRV, resting
heart rate). It measures nothing itself.

It is part of the Xcode project (`OpenStrapWatch Watch App`) and builds with the iPhone app,
so a [build of your own](IOS_INSTALLATION.md) puts it on a paired Watch. The `.ipa` on the
releases page does not have it, see [why](IOS_SIDELOAD.md).

- Nothing shows until the phone has sent something: open Locus once.
- The metric keys in `WatchBridge.swift`, `lib/widget/widget_service.dart` and the Watch
  app's own reader must match. Change them together.
