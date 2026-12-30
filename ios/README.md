# Pale Blue Dot for iPhone and iPad

A native port of the Android app: SwiftUI for the interface, Metal for the globe. Android stays the
reference; its maps, recordings, texts and eclipse catalogue are shared, not copied.

iOS 17 or later, iPhone and iPad in every orientation and window size. The live wallpaper is not
ported, because iOS has no equivalent.

## Steps

- [x] Astronomy and eclipse calculations (`GlobeCore`)
- [x] Globe, Moon, stars and touch, with Simulator screenshots
- [x] First TestFlight build
- [x] Panels, languages, narration, live events and journeys, with iPad layouts
- [x] Eclipse explorer and Earth Today widget
- [ ] App Store page

## GlobeCore

A Swift package without screen code. `ios/GlobeCore/test.sh` runs its tests on a Mac, or in a
container on Linux. They check every eclipse from 1900 to 2100 against NASA's catalogue, and compare
positions, local eclipse times and daylight with values written by the Kotlin code. After changing
that Kotlin, run `ios/tools/reference/generate.sh` and port the change.

`Sources/CAstronomy` is Astronomy Engine's C version, unchanged, from the same upstream commit
(`865d3da`) as the Kotlin version Android uses.

## The Earth Today widget

`PaleBlueDotWidget` works on its own and shares no data with the app, so it needs no app group. Its
place is one of the app's cities, at first one in the device's time zone. Widgets may not use the
GPU, so `GlobePicture` in `GlobeCore` draws the globe on the processor, from small copies of the maps
that `scripts/generate.sh` makes. Code both use is in `Shared`.
