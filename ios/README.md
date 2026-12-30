# Pale Blue Dot for iPhone and iPad

A native port of the Android app: SwiftUI for the interface, Metal for the globe. Android stays the
reference; its maps, recordings, texts and eclipse catalogue are shared, not copied.

iOS 17 or later, iPhone and iPad in every orientation and window size. The live wallpaper is not
ported, because iOS has no equivalent.

## Steps

- [x] Astronomy and eclipse calculations (`GlobeCore`)
- [x] Globe, Moon, stars and touch, with Simulator screenshots
- [ ] First TestFlight build
- [ ] Panels, languages, narration, live events and journeys, with iPad layouts
- [ ] Eclipse explorer and Earth Today widget
- [ ] App Store page

## GlobeCore

A Swift package without screen code. `ios/GlobeCore/test.sh` runs its tests on a Mac, or in a
container on Linux. They check every eclipse from 1900 to 2100 against NASA's catalogue, and compare
positions, local eclipse times and daylight with values written by the Kotlin code. After changing
that Kotlin, run `ios/tools/reference/generate.sh` and port the change.

`Sources/CAstronomy` is Astronomy Engine's C version, unchanged, from the same upstream commit
(`865d3da`) as the Kotlin version Android uses.
