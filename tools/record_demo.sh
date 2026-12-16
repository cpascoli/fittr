#!/bin/bash
# Records Docs/demo.gif on a throwaway simulator, using only invented data.
# Needs ffmpeg. Plays at 1.6x.
set -euo pipefail
cd "$(dirname "$0")/.."
WORK=$(mktemp -d)
# An iPhone and, where installed, an iOS without Apple Intelligence, which
# would put a banner over the recording.
RUNTIME=$(xcrun simctl list runtimes | grep -o 'com.apple.CoreSimulator.SimRuntime.iOS-18[-0-9]*' | tail -1 || true)
SIM=$(xcrun simctl create "Fittr Demo" "iPhone 15" $RUNTIME)
trap 'xcrun simctl shutdown "$SIM" 2>/dev/null || true; xcrun simctl delete "$SIM"; rm -rf "$WORK"' EXIT
xcrun simctl boot "$SIM"
xcrun simctl bootstatus "$SIM" >/dev/null
# Without this the keyboard opens under a "slide to type" tip.
xcrun simctl spawn "$SIM" defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool true
xcrun simctl status_bar "$SIM" override --time "9:41" --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4
DEST="platform=iOS Simulator,id=$SIM"
xcodebuild build-for-testing -project Fittr.xcodeproj -scheme Fittr -destination "$DEST" -quiet
# The tour says when it starts and ends by leaving a file in $WORK, so the
# film holds the tour and nothing else. Timing the cut from the clock does not
# work: the recorder leaves out stretches where the screen is still.
TEST_RUNNER_DEMO_TOUR=1 TEST_RUNNER_DEMO_SIGNALS="$WORK" xcodebuild test-without-building -project Fittr.xcodeproj \
  -scheme Fittr -destination "$DEST" -only-testing:FittrUITests/DemoTour > "$WORK/test.log" 2>&1 & TEST=$!
until [ -e "$WORK/start" ] || ! kill -0 $TEST 2>/dev/null; do sleep 0.1; done
if [ -e "$WORK/start" ]; then
  xcrun simctl io "$SIM" recordVideo --codec h264 --force "$WORK/tour.mov" 2> "$WORK/rec.log" & REC=$!
  until [ -e "$WORK/end" ] || ! kill -0 $TEST 2>/dev/null; do sleep 0.1; done
  kill -INT $REC; wait $REC || true
fi
STATUS=0
wait $TEST || STATUS=$?
if [ $STATUS -ne 0 ]; then grep -E "error|failed|missing" "$WORK/test.log" | head -20; exit $STATUS; fi
if [ -n "${KEEP_MOVIE:-}" ]; then cp "$WORK/tour.mov" "$KEEP_MOVIE"; fi
ffmpeg -v error -y -i "$WORK/tour.mov" -vf "setpts=PTS/1.6,fps=12,scale=320:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=128[p];[b][p]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle" Docs/demo.gif
ls -lh Docs/demo.gif
