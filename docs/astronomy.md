# Astronomy & Orbital Mechanics

## Coordinate Systems

All positions are ultimately expressed in **Earth-Centered Earth-Fixed (ECEF)** coordinates so they can be placed on the rotating globe mesh.

```
Step 1: Julian Date (JD) from current time
Step 2: Sun/Moon → Ecliptic longitude/latitude
Step 3: Ecliptic → Equatorial (RA, Dec)   [apply obliquity of ecliptic ε ≈ 23.45°]
Step 4: Equatorial → ECEF via GMST        [Greenwich Mean Sidereal Time]
```

---

## Sun and Moon positions (`astro/Ephemeris.kt`)

`SunPosition.calculate(timeMs)` and `MoonPosition.calculate(timeMs)` return unit
directions from `Ephemeris`, which wraps [Astronomy Engine](https://github.com/cosinekitty/astronomy)
(MIT, vendored unchanged as `io/github/cosinekitty/astronomy/astronomy.kt`, upstream commit `865d3da`).
The Sun uses truncated VSOP87 and the Moon a truncated ELP lunar theory, both well under an
arcminute; ΔT, precession, nutation and aberration are included. Equator-of-date vectors are
rotated into the Earth frame by Greenwich apparent sidereal time and kept in Earth equatorial
radii, so the true distances are available for eclipse geometry. The latest instant is cached
because every renderer in a frame asks for the same one.

---

## ISS Orbit (`ISSOrbitRenderer.kt`)

The ISS is modeled as a circular Keplerian orbit (no drag or J2 perturbation) with one empirically-derived correction: nodal regression.

| Parameter | Value |
|-----------|-------|
| Orbital period | 92.68 min |
| Semi-major axis | ~6,778 km (≈ 400 km altitude) |
| Inclination | 51.6° |
| RAAN precession | −5° / day |

**Per-frame calculation:**
```
elapsedMin  = (now − epoch) / 60000
meanAnomaly = 2π × (elapsedMin / 92.68)          // position along orbit
RAAN        = raan₀ + (elapsedDays × −5°)         // nodal regression
orbitalPos  = rotate(meanAnomaly around inclination axis)
ecefPos     = rotate(orbitalPos around polar axis by RAAN)
```

The ribbon visualizes a complete canonical orbit with a model rotation applied to the orbital plane. Its fixed parameters and reference epoch make it illustrative; no live ISS feed or updated TLE is used.

---

## Eclipses (`eclipse/`)

The scene draws the Moon at 30 and the Sun at 80 Earth radii; eclipse shading ignores those
and uses the true positions from `Ephemeris`.

- **Shared rule** — `discOverlap(r1, r2, d)` is the fraction of a disc of angular radius `r1`
  hidden by one of radius `r2` at separation `d`. Seen from a point on Earth, the Moon hides the
  Sun (solar); seen from a point on the Moon, Earth hides the Sun (lunar). The Earth and Moon
  fragment shaders evaluate it per pixel (`EclipseShading.GLSL`), and only while a shadow is
  actually near its target.
- **Constants** — Sun radius 696,000 km (NASA's 959.63″ at 1 AU), Moon 1,737.4 km, and
  Earth's shadow enlarged by 1/85 (Danjon), as in NASA's eclipse canon. Places sit on the
  WGS 84 ellipsoid.
- **Contacts** — `solarContacts` and `lunarContacts` find greatest eclipse by golden-section
  search and the penumbral and umbral contacts by bisection. `localSolar` gives what one place
  sees; `centralPath` traces the centre line and both limits of the path of totality or
  annularity once a minute.
- **Catalog** — `assets/eclipses_v1.tsv` lists the 913 eclipses from 1900 to 2100 (see
  [data provenance](data-credits.md)). `EclipseGeometryTest` checks every one against it:
  greatest eclipse within 20 s (in practice ≤ 15 s), gamma within 0.001, central duration
  within 6 %, path width within 8 % or 4 km, and lunar magnitudes within 0.005.
- **Detector** — `EclipseDetector.detect(timeMs)` reports a solar eclipse while the penumbra
  touches Earth and a lunar one while the Moon is in the penumbra; "near" means within half an
  Earth radius or one Moon diameter.

Earth is a sphere in the shader (the ellipsoid moves shadows by at most ~20 km), and the
sky close-up omits refraction.

---

## GMST Calculation

Greenwich Mean Sidereal Time converts from inertial (equatorial) to Earth-fixed (ECEF) coordinates by giving the rotation angle of the prime meridian relative to the vernal equinox.

```
θ_GMST (degrees) = 280.46061837
                 + 360.98564736629 × n
                 + 0.000387933 × T²
                 − T³ / 38710000
```

where `n` = Julian days since J2000, `T` = Julian centuries since J2000. The simplified form (first two terms) gives ~0.1° accuracy, sufficient for the app's ~1° sun/moon precision.

---

## Scene time and phase readouts

`GlobeRenderer` snapshots its supplied `SceneClock` once per frame. Sun, Moon,
lighting, ISS, arrows, and eclipse calculations receive that same instant.
`AppSceneClock` supports the temporary time offset and held/playing Explore
time; independent wallpaper/widget clocks use real time. There is no global
10-minute Sun/Moon cache to mix simulated and current scenes.

The faint-phase guide uses `MoonGuide.illumination = (1 − dot(moon, sun)) / 2`
(clamped input). It identifies New Moon at up to 1%, keeps a full outline through
3%, and fades the guide away by 12%. It preserves the existing surface sunlight.
See [Moon visibility](moon-visibility.md).

Today and widget phase names/percentages use `kids/MoonPhase`: a synodic-age
approximation referenced to Julian date 2451550.1 and a 29.530588853-day month.
This real-time briefing estimate is separate from the direction-based scene
guide; near a threshold their rounded labels/percentages can differ. Both are
educational approximations, not an ephemeris.

Saved-place sunrise/sunset uses the NOAA approximation with a 90.833° apparent
zenith and the place's time zone/local date, including DST. Polar day/night and
an unset zone are named states. Horizon and atmospheric conditions can change
observed times. See [data credits](data-credits.md) for the source.
