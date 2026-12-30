#!/usr/bin/env bash
# Builds the app and runs its UI tests on a Simulator, on a Mac or in CI.
#   ios/scripts/test.sh "iPhone 17"
# Screenshots land in /tmp/pale-blue-dot-shots, the results in ios/build.
set -euo pipefail
cd "$(dirname "$0")/.."
device="${1:-iPhone 17}"

scripts/generate.sh
rm -rf /tmp/pale-blue-dot-shots build
mkdir build
common=(-project PaleBlueDot.xcodeproj -scheme PaleBlueDot -derivedDataPath build/derived CODE_SIGNING_ALLOWED=NO)

# The Simulator takes minutes to wake on a fresh machine, so it does that during the build.
udid="$(xcrun simctl list devices available -j |
  jq -r --arg name "$device" '[.devices[][] | select(.name == $name)][0].udid // empty')"
if [ -z "$udid" ]; then
  echo "No Simulator called $device. Available:" >&2
  xcrun simctl list devices available >&2
  exit 1
fi
xcrun simctl boot "$udid" 2> /dev/null || true

xcodebuild build-for-testing "${common[@]}" -destination "generic/platform=iOS Simulator" \
  ONLY_ACTIVE_ARCH=NO ARCHS=arm64 | xcbeautify --quiet
xcrun simctl bootstatus "$udid" -b > /dev/null
xcrun simctl status_bar "$udid" override --time 9:41 --batteryState discharging --batteryLevel 100 || true

# Exit code 70 means xcodebuild did not see the Simulator, which happens for a while on GitHub's
# machines even after it has booted. These two timeouts are XCTest losing touch with an
# overloaded Simulator; they get one more try, unless a check failed too. Any other failure is real.
retried=
for attempt in 1 2 3 4 5 6; do
  status=0
  rm -rf build/results.xcresult
  xcodebuild test-without-building "${common[@]}" -destination "id=$udid" \
    -resultBundlePath build/results.xcresult | tee build/test.log | xcbeautify --quiet || status=$?
  if [ "$status" -ne 0 ] && [ -z "$retried" ] && grep -qE "kAXErrorIPCTimeout|Timed out while requesting screenshot" build/test.log &&
    ! grep -q XCTAssert build/test.log; then
    retried=yes
    echo "XCTest lost touch with the Simulator; trying once more." >&2
    continue
  fi
  # What was on the screen when an element was missing.
  [ "$status" -eq 0 ] || grep -A 60 "No matches found" build/test.log | cut -c1-200 | head -150 || true
  [ "$status" -eq 70 ] || exit "$status"
  echo "The Simulator is not visible yet (attempt $attempt)." >&2
  sleep 20
done
exit "$status"
