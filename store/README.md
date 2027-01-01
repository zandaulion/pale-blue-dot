# Store assets

Play Store listing materials for Pale Blue Dot
(https://play.google.com/store/apps/details?id=com.zandaulion.palebluedot).

## Release notes

One file per release in `release-notes/`, named `<versionName>.txt`, in the
Play Console paste format:

```
<en-US>
Notes for this release (max 500 characters)
</en-US>
```

Historical numbered files describe their original releases. Keep them unchanged.
**3.14/code 16** was sent to Google Play on 2027-01-01 (production, full rollout, in review):
[3.14.txt](release-notes/3.14.txt) has its notes in all 12 app languages (satellite
clouds the right way round, a second satellite when a picture is blank, readable
event sources, clearer translations).
It is also the [v3.14 GitHub APK](https://github.com/zandaulion/pale-blue-dot/releases/tag/v3.14)
(2027-01-01, signed with the direct-distribution key).

**3.13/code 15** is in production (full rollout, published 2026-12-25):
[3.13.txt](release-notes/3.13.txt) has its notes in all 12 app languages (Explore hub, eclipse filter and navigation, lunar
visibility map, solar slowdown, path fixes near the poles, sharing removed).
It is also the [v3.13 GitHub APK](https://github.com/zandaulion/pale-blue-dot/releases/tag/v3.13)
(2026-12-25, signed with the direct-distribution key).
Before it, [3.12.txt](release-notes/3.12.txt) (code 14, the eclipse explorer
release) was uploaded to Play closed testing (Alpha) on 2026-12-21, and
3.11/code 13 was also published as a GitHub APK.
[unreleased.md](release-notes/unreleased.md) holds changes after 3.14.

The 3.14 bundle (`app-release.aab`, built 2027-01-01 14:54 from commit b34f80d,
signed with this app's Play upload key, certificate SHA-1
`89:CB:A2:6B:CA:EE:AC:C3:0A:35:24:C4:9B:96:FE:02:78:B3:F9:B2`) has SHA-256
`322d93dd5d536e2335d104d5cef2bda42b787f047248e8342c52660e5a877651`.

The 3.13 bundle (`app-release.aab`, built 2026-12-23 09:16 from commit a50a65f,
signed with this app's Play upload key, certificate SHA-1
`89:CB:A2:6B:CA:EE:AC:C3:0A:35:24:C4:9B:96:FE:02:78:B3:F9:B2`) has SHA-256
`3c933eef733083d45060f219748a8b35ff543cc0054d94e8c2c5eab939a5725f`. It replaces
the first 3.13 build (cfe768b), which predates the tablet layout fix and was
never uploaded.

The 3.12 bundle (`app-release.aab`, built 2026-12-21 16:49 from commit 445fd4e,
signed with this app's Play upload key, certificate SHA-1
`89:CB:A2:6B:CA:EE:AC:C3:0A:35:24:C4:9B:96:FE:02:78:B3:F9:B2`) has SHA-256
`cb23dfb60a670fca966733293df4ef34f12700c399047d710beb7b78a4c7fca9`.

The 3.14 notes have a `<locale>` block for each of the app's 12 languages.
Translation and pronunciation still need independent native-speaker review.
The app's bundled languages do not automatically localize the store listing;
the translated listing text must be added separately in Play Console.

## Store listing

`listing.md` holds the name, short description, and full description for all
12 app languages to review and paste into Play Console. Update it whenever the
app's positioning changes. The current draft includes the language picker, faint-Moon
guide, and Talia opt-in. These additions have been tested in a sideload build;
the narration has not been published to Play. See [build/release](../docs/build-release.md)
for signing and release checks, and [voiceover](../docs/voiceover.md) for exact
coverage. The refreshed English screenshot sets below show the current sideload
build, including its language and independent voice settings and touch-and-hold lessons.

| versionName | versionCode | Highlights |
|---|---|---|
| 3.1 | 3 | Last release before repo housekeeping |
| 3.2 | 4 | Share-to-social, package identity fix |
| 3.3 | 5 | Fly-to-location, idle auto-rotation, haptics, persistence, scrubber flicker fix |
| 3.4 | 6 | Tap-to-identify markers, wildfire + storm layers, seamless UI buttons |
| 3.5 | 7 | Teacher Approved kids update: tap-to-learn, discovery journal, Today panel, challenges, onboarding, read-aloud; location removed, parental-gated sharing |
| 3.6 | 8 | Large-screen support, legend close (X), resource shrinking (uploaded early / superseded by 3.7) |
| 3.7 | 9 | Tappable ISS/Sun/Moon, working music + volume slider, cloud cycling (off default), volcano fetch fix, large-screen support, legend close (X), resource shrinking |
| 3.8 | 10 | Target Android 16 (API 36) to satisfy Play's target-API policy |
| 3.9 | 11 | Earth Today widget, live wallpaper (parallax, Material You colors), saved places with a 303-city offline catalog and time-zone suggestions, guided journeys, Field notebook, plate boundaries, explore time/seasons; lower texture memory for widget and wallpaper |
| 3.10 | 12 | Full widget Earth background with readable overlays and responsive layouts; wallpaper location selection from saved places or city search, remembered viewpoints, expandable framing controls, and an always-visible preview button |
| 3.11 | 13 | 12-language interface and optional offline Talia narration; new Moon guide, compact journey cards, independent latitude guides, and quieter discovery cards |
| 3.12 (closed testing) | 14 | Eclipse explorer for every solar and lunar eclipse from 1900 to 2100, with the path of totality, a sky close-up from any point, and precise Sun and Moon positions |
| 3.13 (production, 2026-12-25) | 15 | Explore hub with live countdowns; eclipse filter by city or country and previous/next navigation; lunar visibility map; solar eclipses open in Sky view with automatic slowdown; correct paths near the poles; image sharing removed |
| 3.14 (in review, 2027-01-01) | 16 | Satellite clouds drawn the right way round, with other satellites used when one has no picture; readable event source pages; clearer wording in 11 languages |

## Eclipse video

The website shows a 58-second screen recording of the total solar eclipse of
2 August 2027 seen from Luxor (Sky view, Auto speed, from 75 minutes before
Luxor's maximum to 70 minutes after it), recorded 2026-12-25. The opt-in
`StoreScreenshotTest#recordLuxorEclipse` test plays the scene and records it
with `screenrecord` to `/data/local/tmp/pbd-luxor-eclipse.mp4`:

```sh
adb shell am instrument -w -e storeVideo true \
  -e class com.globe.app.store.StoreScreenshotTest#recordLuxorEclipse \
  com.zandaulion.palebluedot.test/androidx.test.runner.AndroidJUnitRunner
```

Use the same display and settings backup and restore as for screenshots, pull
the file, delete it from the device, then encode it for the web without audio or
metadata (H.264, 30 fps, `-movflags +faststart`, `-map_metadata -1`).

### Play listing video

Play takes a YouTube link, not a file (Main store listing, Graphics, Video).
[video/pale-blue-dot-luxor-eclipse-2027-1080p.mp4](video/pale-blue-dot-luxor-eclipse-2027-1080p.mp4)
is the YouTube upload: the same scene recorded in the 10-inch tablet profile
(display set to 2560 × 1440 at 320 dpi, landscape, as for the tablet-10
screenshots), so it shows the app's wide layout with the globe beside the Sky and
eclipse cards. 1920 × 1080, 30 fps, 58.9 s, no audio, recorded 2026-12-26.
Add `-e videoSize 1920x1080` to the command above so `screenrecord` scales the
display to 1080p, and wait about 8 s after changing the display size before
starting the test, or the app opens in the old portrait layout. Encode with:

```sh
ffmpeg -i RECORDING.mp4 -map 0:v:0 -an -map_metadata -1 -vf "fps=30,format=yuv420p" \
  -c:v libx264 -preset medium -crf 18 -profile:v high -level 4.1 -movflags +faststart OUT.mp4
```

Upload it as public or unlisted with ads off, then paste its URL into the listing.


Eight English screenshots per Play Console device slot, regenerated on 2026-12-23
(foldable sets added 2026-12-25):

| Upload slot | Folder | Dimensions | Presentation |
|---|---|---|---|
| Phone | [screenshots/phone](screenshots/phone/) | 1080 × 1920 | Native portrait captures with short captions |
| 7-inch tablet | [screenshots/tablet-7](screenshots/tablet-7/) | 1920 × 1080 | Native landscape app UI |
| 10-inch tablet | [screenshots/tablet-10](screenshots/tablet-10/) | 2560 × 1440 | Native landscape app UI |
| Foldable, unfolded 1:1 | [screenshots/fold-square](screenshots/fold-square/) | 1840 × 1840 | Native square app UI |
| Foldable, unfolded 4:3 | [screenshots/fold-43](screenshots/fold-43/) | 2160 × 1620 | Native landscape app UI |
| Foldable, outer screen 10:16 | [screenshots/fold-outer](screenshots/fold-outer/) | 1080 × 1728 | Native portrait app UI |

Play's foldable slot takes 3–8 screenshots and requires one each at 1:1, 4:3
(unfolded) and 10:16 (outer screen, portrait). Upload `01-eclipse-sky.png` from
each of the three foldable folders first, then add others from any of them.

Upload the eight numbered PNGs from each phone and tablet folder to its matching
slot, in filename order. All are RGB (24-bit) PNGs without alpha or metadata. The tablet and foldable images
contain no marketing captions or frames, following the
[Play preview-asset guidance](https://support.google.com/googleplay/android-developer/answer/9866151?hl=en).
These are English listing assets; the app's other 11 languages need separate
localized listing captures if desired.

The sequence opens with the total solar eclipse of 2 August 2027 seen from
Luxor at its local maximum (6 min 22 s of totality): the Sky view with the
corona, then the Space view with the path of totality across Egypt. Luxor is
not in the offline city catalog, so the capture test names the pin "Luxor".
It continues with Earth, an event card, seasons, language and Talia settings,
live wallpaper setup, and Today. The
event is explicitly labelled “Example earthquake” / “Sample data · illustration”;
“Sample place” is fictional. Today may include public observations from the
app's normal feeds. No personal saved places, notebook records, notifications,
accounts, device identifiers, or infrastructure details are included.

### Reproduce

Captures run on the authorized Android test phone with these logical display
profiles. Tablet and foldable sets demonstrate native layouts using display
overrides; they are not captures from physical tablets or foldables.

| Capture profile | Display pixels | Density | Approximate window dp |
|---|---|---|---|
| phone | 1080 × 2400 | 420 dpi | 411 × 914 |
| tablet-7 | 1920 × 1080 | 288 dpi | 1067 × 600 |
| tablet-10 | 2560 × 1440 | 320 dpi | 1280 × 720 |
| fold-square | 1840 × 1840 | 360 dpi | 818 × 818 |
| fold-43 | 2160 × 1620 | 360 dpi | 960 × 720 |
| fold-outer | 1080 × 1728 | 420 dpi | 411 × 658 |

1. Build/install the current app and its instrumentation APK using the
   [build workflow](../docs/build-release.md). Preserve existing data with an
   in-place install.
2. Back up the app preferences and the device's display size, density, rotation,
   font scale, app locale, and the system `immersive_mode_confirmations` setting
   outside the repository. Temporarily set that setting to `confirmed` to suppress
   Android’s first-use full-screen hint during captures. Set font scale to 1.0,
   automatic rotation off, rotation 0, and the profile's display size/density.
3. For each profile run the opt-in capture test, replacing `PROFILE` with the
   table's profile name:

   ```sh
   adb shell am instrument -w \
     -e storeScreenshots true -e storeProfile PROFILE \
     -e class com.globe.app.store.StoreScreenshotTest \
     com.zandaulion.palebluedot.test/androidx.test.runner.AndroidJUnitRunner
   ```

   The harness uses English and a fixed UTC display timezone, temporarily hides
   system bars, protects its task against navigation interruptions, seeds only
   fictional place/event fixtures, checks visible text layout, and restores
   preferences, locale and process timezone in `finally`. Capture tests are opt-in
   and do nothing in the normal instrumentation suite.
4. Pull `Android/data/com.zandaulion.palebluedot/files/store-screenshots/PROFILE`
   into a private `RAW_ROOT/PROFILE` directory outside the Git checkout. Always
   restore the original display/rotation/font/full-screen-hint settings and
   backed-up preferences in an outer `finally`, including on a failed capture.
   Never uninstall or run
   `pm clear` to prepare a screenshot.
5. Compose and review the complete set:

   ```sh
   python tools/make_store_screenshots.py RAW_ROOT
   ```

   The composer requires Python 3 and Pillow. Font discovery supports Android
   Studio on Windows and common DejaVu font
   locations on Linux. Other hosts can pass `--font-bold` and `--font-regular`.
   The phone composer scales the entire capture proportionally under the caption;
   tablet and foldable captures are exported at their original resolution.
6. Inspect every image for clipping, overlays and private content, and verify
   dimensions, RGB mode and absence of metadata before upload or a GitHub write.
   Keep raw captures, preference backups, logs and contact sheets outside Git.
