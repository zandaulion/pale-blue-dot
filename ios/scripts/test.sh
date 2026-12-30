#!/usr/bin/env bash
# Builds the app and runs its UI tests on Simulators, on a Mac or in CI.
#   ios/scripts/test.sh ["iPhone 17" "iPad Pro 13-inch (M5)" ...]
# Screenshots land in /tmp/pale-blue-dot-shots, the results in ios/build.
set -euo pipefail
cd "$(dirname "$0")/.."
[ $# -gt 0 ] || set -- "iPhone 17" "iPad Pro 13-inch (M5)"

xcodegen generate > /dev/null
rm -rf /tmp/pale-blue-dot-shots build
mkdir build
destinations=()
for device in "$@"; do
  udid="$(xcrun simctl list devices available -j |
    jq -r --arg name "$device" '[.devices[][] | select(.name == $name)][0].udid // empty')"
  if [ -z "$udid" ]; then
    echo "No Simulator called $device. Available:" >&2
    xcrun simctl list devices available >&2
    exit 1
  fi
  # Booted first: on a fresh machine xcodebuild may not see a Simulator that is still asleep.
  xcrun simctl boot "$udid" 2> /dev/null || true
  xcrun simctl bootstatus "$udid" -b > /dev/null
  destinations+=(-destination "id=$udid")
done
xcodebuild test -project PaleBlueDot.xcodeproj -scheme PaleBlueDot "${destinations[@]}" \
  -resultBundlePath build/results.xcresult CODE_SIGNING_ALLOWED=NO | xcbeautify --quiet
