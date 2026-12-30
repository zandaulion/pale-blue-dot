#!/usr/bin/env bash
# Regenerates the Swift tests' reference values from the Kotlin code.
# Needs kotlinc and java on PATH, or KOTLINC and JAVA set.
set -euo pipefail
cd "$(dirname "$0")/../../.."
src=app/src/main/java
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
"${KOTLINC:-kotlinc}" -nowarn -d "$work/ref.jar" -include-runtime \
  "$src/io/github/cosinekitty/astronomy/astronomy.kt" \
  "$src/com/globe/app/astro/Ephemeris.kt" "$src/com/globe/app/earth/SunPosition.kt" \
  "$src/com/globe/app/places/Daylight.kt" \
  "$src/com/globe/app/eclipse/"{EclipseCatalog,EclipseDetector,EclipseGeometry,EclipseShading}.kt \
  "$src/com/globe/app/stars/StarsModel.kt" ios/tools/reference/Reference.kt
"${JAVA:-java}" -cp "$work/ref.jar" com.globe.app.places.ReferenceKt \
  app/src/main/assets/eclipses_v1.tsv ios/GlobeCore/Tests/GlobeCoreTests/Fixtures
