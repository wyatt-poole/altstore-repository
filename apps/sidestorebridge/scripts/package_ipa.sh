#!/bin/bash
# Turns the unsigned build into SideStoreBridge.ipa.
# Signing is off in CI, which also drops the entitlements. SideStore reads the
# entitlements from the binary to decide which capabilities to turn on for the
# App ID (Associated Domains here), so put them back with an ldid fake-sign.
set -euo pipefail

APP="build/Build/Products/Release-iphoneos/SideStoreBridge.app"
[ -d "$APP" ] || { echo "No app at $APP"; exit 1; }

rm -rf Payload SideStoreBridge.ipa
mkdir Payload
cp -R "$APP" Payload/

# Extensions first, then the app (outer signature covers the inner ones).
# Signs the Mach-O binaries only; SideStore re-signs the whole bundle anyway.
for ext in Payload/SideStoreBridge.app/PlugIns/*.appex; do
  exe=$(/usr/libexec/PlistBuddy -c "Print :CFBundleExecutable" "$ext/Info.plist")
  ldid -S "$ext/$exe"
done
ldid -SApp/SideStoreBridge.entitlements Payload/SideStoreBridge.app

echo "Entitlements in the app binary:"
ldid -e Payload/SideStoreBridge.app/SideStoreBridge

zip -qry SideStoreBridge.ipa Payload
ls -lh SideStoreBridge.ipa
