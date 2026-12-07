#!/bin/bash
# Turns the unsigned Release build into Planner.ipa (SideStore signs it on the phone).
# Run from apps/planner after xcodebuild.
set -euo pipefail

APP="build/Build/Products/Release-iphoneos/Planner.app"
[ -d "$APP" ] || { echo "No app at $APP"; exit 1; }

rm -rf Payload Planner.ipa
mkdir Payload
cp -R "$APP" Payload/

# Fake-sign the binary so it has a code signature at all; SideStore re-signs anyway.
ldid -S Payload/Planner.app/Planner

zip -qry Planner.ipa Payload
ls -lh Planner.ipa
