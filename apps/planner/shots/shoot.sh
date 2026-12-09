#!/bin/bash
# Screenshots every fixture scenario in light and dark on a booted simulator.
#   shoot.sh <udid> <app bundle path> <fixtures dir> <out dir>
set -u
UDID=$1; APP=$2; FIX=$3; OUT=$4
BID=com.wyattpoole.planner
mkdir -p "$OUT"
xcrun simctl install "$UDID" "$APP"
xcrun simctl status_bar "$UDID" override --time "2:05" --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 || true
# warm-up launch: the first launch after install is slow on the Intel runner
xcrun simctl spawn "$UDID" defaults write $BID askedForNotifications -bool YES
xcrun simctl launch "$UDID" $BID >/dev/null; sleep 20; xcrun simctl terminate "$UDID" $BID
for set in $(ls "$FIX"); do
  for scn in $(ls "$FIX/$set"); do
    for mode in light dark; do
      xcrun simctl ui "$UDID" appearance $mode
      xcrun simctl terminate "$UDID" $BID 2>/dev/null
      xcrun simctl spawn "$UDID" defaults write $BID askedForNotifications -bool YES
      xcrun simctl spawn "$UDID" defaults write $BID serverURL "http://127.0.0.1:8765/$set/$scn/"
      xcrun simctl launch "$UDID" $BID >/dev/null
      sleep 14
      xcrun simctl io "$UDID" screenshot "$OUT/${set}_${scn}_${mode}.png" >/dev/null && echo "shot ${set}_${scn}_${mode}"
    done
  done
done
