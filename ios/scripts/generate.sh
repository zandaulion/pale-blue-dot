#!/usr/bin/env bash
# Makes the Xcode project and the texts it needs. Both are left out of git.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 tools/strings.py
python3 tools/cities.py
python3 tools/journeys.py
xcodegen generate > /dev/null
