#!/usr/bin/env bash
# Archives the app for iPhone and iPad and uploads it to TestFlight. Needs a Mac with Xcode;
# signing is managed by Xcode through an App Store Connect team API key.
# Needs: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY (the .p8 file's contents), TEAM_ID.
# Optional: BUILD_NUMBER, which must rise with every upload.
set -euo pipefail

: "${ASC_KEY_ID:?}" "${ASC_ISSUER_ID:?}" "${ASC_KEY:?}" "${TEAM_ID:?}"
build_number="${BUILD_NUMBER:-$(date +%s)}"
cd "$(dirname "$0")/.."

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
(umask 077; printf '%s\n' "$ASC_KEY" > "$work/key.p8")

# This log is public, and Xcode names the account holder when it signs. So its output goes to a
# file, and a failure shows only the errors, without names, addresses or identifiers.
quietly() {
  local step="$1"
  shift
  if ! "$@" > "$work/log" 2>&1; then
    echo "$step failed:" >&2
    grep -iE "error|failed|invalid|missing" "$work/log" | sort -u | head -40 | sed -E \
      -e 's/(Distribution|Development|Developer): [^("]*/\1: [name] /g' \
      -e 's/[Tt]eam "[^"]*"/team [name]/g' \
      -e 's/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+/[address]/g' \
      -e "s/$TEAM_ID/[team]/g" -e "s/$ASC_KEY_ID/[key]/g" -e "s/$ASC_ISSUER_ID/[issuer]/g" >&2 || true
    exit 1
  fi
}

scripts/generate.sh

# Archived unsigned: a signed archive would ask for a development profile, and those need a
# registered device. The export signs for the App Store.
quietly "Archiving" xcodebuild archive -project PaleBlueDot.xcodeproj -scheme PaleBlueDot \
  -configuration Release -destination generic/platform=iOS -archivePath "$work/app.xcarchive" \
  DEVELOPMENT_TEAM="$TEAM_ID" CODE_SIGNING_ALLOWED=NO CURRENT_PROJECT_VERSION="$build_number"

app="$work/app.xcarchive/Products/Applications/PaleBlueDot.app"
for file in earth_day.jpg earth_night.jpg moon.jpg default.metallib PrivacyInfo.xcprivacy \
  plate_boundaries_v1.json eclipses_v1.tsv cities.json journeys.json ambient_space.mp3 narration/ja-JP/day.mp3 \
  {en,ar,de,es,fr,hi,ja,ko,pt-BR,ro,uk,zh-Hans}.lproj/Localizable.strings; do
  [ -s "$app/$file" ] || { echo "$file did not reach the app." >&2; exit 1; }
done
families="$(plutil -extract UIDeviceFamily json -o - "$app/Info.plist")"
[ "$families" = "[1,2]" ] || { echo "The app supports device families $families, not iPhone and iPad." >&2; exit 1; }
widget="$app/PlugIns/PaleBlueDotWidget.appex"
for file in earth_day_small.jpg earth_night_small.jpg cities.json PrivacyInfo.xcprivacy en.lproj/Localizable.strings; do
  [ -s "$widget/$file" ] || { echo "$file did not reach the widget." >&2; exit 1; }
done
quietly "Preparing the widget's signature" codesign -f -s - "$widget"
quietly "Preparing the signature" codesign -f -s - "$app"

cat > "$work/ExportOptions.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>signingStyle</key><string>automatic</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict>
</plist>
PLIST

quietly "Uploading" xcodebuild -exportArchive -archivePath "$work/app.xcarchive" \
  -exportOptionsPlist "$work/ExportOptions.plist" -exportPath "$work/export" \
  -allowProvisioningUpdates -authenticationKeyPath "$work/key.p8" \
  -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID"

echo "Uploaded build $build_number. Apple processes it before TestFlight offers it."
