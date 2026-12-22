#!/usr/bin/env bash
# Turns build/ios/iphoneos/Runner.app into an .ipa anyone can install.
#
# Nobody's certificate is on it: whoever installs it signs it with their own
# Apple ID (SideStore, AltStore, Sideloadly) or not at all (TrollStore). All of
# them read what the app may use from the signature already on it, and a
# --no-codesign build has none: without this the widgets would lose the App
# Group they read the app's numbers from. So it gets an ad-hoc signature that
# only states the entitlements.
#
# Left out: the Watch app, whose Info.plist names the phone app's bundle id,
# which every one of these tools changes; and the app blocker's extensions,
# which need a paid account and would each use up one of a free account's ten
# App IDs.
#
# Usage: package_ipa.sh <out.ipa>   (from the repo root, on a Mac)
set -euo pipefail

out="$PWD/$1"
work=$(mktemp -d)
mkdir "$work/Payload"
cp -R build/ios/iphoneos/Runner.app "$work/Payload/Runner.app"
app="$work/Payload/Runner.app"
rm -rf "$app/Watch" "$app"/PlugIns/Block*.appex
# The Firebase plugin starts itself, and calls Google, wherever it finds this
# file. The build only makes a dummy one; without it Firebase never starts.
rm -f "$app/GoogleService-Info.plist"

group=$(sed -n 's/^APP_GROUP_IDENTIFIER = //p' ios/Config/Signing.defaults.xcconfig)
sign() { # <bundle> <entitlements>
  sed "s/\$(APP_GROUP_IDENTIFIER)/$group/" "$2" > "$work/e.plist"
  codesign --force --sign - --entitlements "$work/e.plist" --generate-entitlement-der "$1"
}
# Inside out: a signature covers what is nested in it.
for f in "$app"/Frameworks/*; do codesign --force --sign - "$f"; done
for x in "$app"/PlugIns/*.appex; do sign "$x" ios/OpenStrapWidgetExtension.entitlements; done
sign "$app" ios/Runner/Runner.entitlements

codesign --verify --deep --strict "$app"
codesign -d --entitlements :- "$app" 2>/dev/null | grep -q "$group"

mkdir -p "$(dirname "$out")"
rm -f "$out"
(cd "$work" && zip -qry "$out" Payload)
ls -lh "$out"
