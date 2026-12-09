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
# One appearance switch per mode (switching it under a launching app left blank shots),
# then a settle pause and a warm-up launch before the first shot of that mode.
for mode in light dark; do
  xcrun simctl terminate "$UDID" $BID 2>/dev/null
  xcrun simctl ui "$UDID" appearance $mode
  sleep 5
  xcrun simctl launch "$UDID" $BID >/dev/null; sleep 10; xcrun simctl terminate "$UDID" $BID
  for set in $(ls "$FIX"); do
    for scn in $(ls "$FIX/$set" | grep -v '^_'); do
      out="$OUT/${set}_${scn}_${mode}.png"
      # optional launch arguments for the scenario (2.4: -lookTab week, -lookSheet item ...)
      ARGS=""
      [ -f "$FIX/$set/$scn/args.txt" ] && ARGS=$(cat "$FIX/$set/$scn/args.txt")
      for attempt in 1 2; do
        xcrun simctl terminate "$UDID" $BID 2>/dev/null
        xcrun simctl spawn "$UDID" defaults write $BID askedForNotifications -bool YES
        xcrun simctl spawn "$UDID" defaults write $BID serverURL "http://127.0.0.1:8765/$set/$scn/"
        sleep 1
        # shellcheck disable=SC2086
        xcrun simctl launch "$UDID" $BID $ARGS >/dev/null
        sleep 14
        case "$ARGS" in *lookSheet*|*lookScrollTo*|*lookSettings*) sleep 8 ;; esac
        xcrun simctl io "$UDID" screenshot "$out" >/dev/null
        # a blank frame compresses tiny; a real screen is well over 150 KB
        size=$(stat -f%z "$out" 2>/dev/null || echo 0)
        [ "$size" -gt 150000 ] && break
        echo "retry ${set}_${scn}_${mode} ($size bytes)"
      done
      echo "shot ${set}_${scn}_${mode}"
    done
  done
done
