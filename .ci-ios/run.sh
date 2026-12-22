#!/bin/bash
# Boots a simulator, puts the app past setup, drives it and prints the
# screenshots as base64 JPEGs (artifacts cannot be downloaded from here).
set -x; uname -m
xcrun simctl list devices available | grep iPhone
B=wtf.openstrap.locus
U=$(xcrun simctl list devices available | grep "iPhone 17 Pro (" | tail -1 | grep -oE '[0-9A-F-]{36}')
xcrun simctl boot $U; xcrun simctl bootstatus $U -b
flutter -d $U build ios --simulator --debug --dart-define-from-file=.env || exit 1
rm build/ios/iphonesimulator/Runner.app/GoogleService-Info.plist
codesign --force --sign - --preserve-metadata=entitlements build/ios/iphonesimulator/Runner.app
prep() {
xcrun simctl uninstall $U $B
xcrun simctl install $U build/ios/iphonesimulator/Runner.app 
D=$(xcrun simctl get_app_container $U $B data)
mkdir -p $D/Library/Preferences /tmp/shots
P=$D/Library/Preferences/$B.plist
plutil -create xml1 $P
plutil -insert 'flutter\.onboard\.completed' -bool true $P
plutil -insert 'flutter\.onboarding_choice' -string new $P
plutil -p $P
xcrun simctl get_app_container $U $B groups
xcrun simctl privacy $U grant location $B
}
gem list -i xcodeproj || sudo gem install xcodeproj
ruby .ci-ios/project.rb
( sleep 900; pkill -INT xcodebuild ) &
for t in $T; do
  prep
  xcodebuild test -only-testing:Shots/Shots/$t -project .ci-ios/Shots.xcodeproj -scheme Shots -destination "id=$U" -derivedDataPath /tmp/dd >> /tmp/test.log 2>&1
done
grep -E "NOT FOUND|LABELS|SBTREE|error:|Test Case|FAILED|SUCCEEDED" /tmp/test.log | cut -c1-6000
xcrun simctl spawn $U log show --last 6m --predicate 'process == "Runner" OR process CONTAINS "OpenStrapWidget"' --style compact 2>/dev/null | grep -iE "flutter:|fatal|error" | grep -v "nw_\|CFNetwork" | head -60 | cut -c1-300
ls ~/Library/Logs/DiagnosticReports | tail -5
set +x
for f in /tmp/shots/*.png; do
  sips -Z 1000 -s format jpeg -s formatOptions 55 "$f" --out /tmp/s.jpg > /dev/null
  echo "SHOT $(basename $f .png) $(base64 -i /tmp/s.jpg | tr -d '\n')"
done
