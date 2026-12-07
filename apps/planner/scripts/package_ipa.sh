#!/bin/bash
# Turns the unsigned Release build into Planner.ipa (SideStore signs it on the phone).
# Run from apps/planner after xcodebuild.
set -euo pipefail

APP="build/Build/Products/Release-iphoneos/Planner.app"
[ -d "$APP" ] || { echo "No app at $APP"; exit 1; }

rm -rf Payload Planner.ipa
mkdir Payload
cp -R "$APP" Payload/

# Signing is off in CI, which also drops the entitlements. SideStore reads them
# from the binaries to decide which capabilities to register (the App Group
# here), so put them back with an ldid fake-sign: extension first, then the app.
WIDGET="Payload/Planner.app/PlugIns/PlannerWidget.appex"
if [ -d "$WIDGET" ]; then
  ldid -SWidget/PlannerWidget.entitlements "$WIDGET/PlannerWidget"
fi
ldid -SApp/Planner.entitlements Payload/Planner.app/Planner

echo "Entitlements in the app binary:"
ldid -e Payload/Planner.app/Planner

zip -qry Planner.ipa Payload
ls -lh Planner.ipa
