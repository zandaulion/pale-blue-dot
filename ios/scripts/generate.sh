#!/usr/bin/env bash
# Makes the Xcode project and the texts it needs. Both are left out of git.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 tools/strings.py
python3 tools/cities.py
python3 tools/journeys.py
# The widget has too little memory for the app's own maps.
for map in earth_day earth_night; do
  sips --resampleWidth 1024 ../app/src/main/res/drawable-nodpi/$map.jpg --out Generated/${map}_small.jpg > /dev/null
done
xcodegen generate > /dev/null
