#!/usr/bin/env python3
"""Build app/src/main/assets/eclipses_v1.tsv from NASA's eclipse catalogs.

Eclipse Predictions by Fred Espenak (NASA's GSFC). Source pages:
  https://eclipse.gsfc.nasa.gov/SEcat5/SE{range}.html  (solar)
  https://eclipse.gsfc.nasa.gov/LEcat5/LE{range}.html  (lunar)

Usage:
  tools/generate_eclipse_catalog.py --download DIR     # fetch the six pages into DIR
  tools/generate_eclipse_catalog.py DIR                # parse DIR and write the asset

Output: one row per eclipse from 1900 to 2100, sorted by time. Columns:
  kind            S (solar) or L (lunar)
  greatest_utc_s  instant of greatest eclipse, Unix seconds UTC (NASA TD minus Delta T)
  delta_t_s       Delta T used by NASA, seconds
  type            NASA type code: T A H P (solar), T P N (lunar), plus a qualifier letter
  saros           Saros series number
  gamma           shadow axis distance from Earth's centre, Earth radii
  magnitude       solar: eclipse magnitude; lunar: umbral magnitude
  pen_magnitude   lunar penumbral magnitude ("" for solar)
  lat, lon        solar: point of greatest eclipse; lunar: Moon at zenith. Degrees, N/E positive
  duration_s      solar: central duration at greatest eclipse; lunar: totality ("" if none)
  partial_s       lunar umbral (partial phase) duration ("" if none or solar)
  penumbral_s     lunar penumbral duration ("" for solar)
  width_km        solar central path width ("" if none)
"""
import calendar
import html
import pathlib
import re
import sys
import urllib.request

RANGES = ("1801-1900", "1901-2000", "2001-2100")
FIRST_YEAR, LAST_YEAR = 1900, 2100
OUT = pathlib.Path(__file__).resolve().parent.parent / "app/src/main/assets/eclipses_v1.tsv"
MONTHS = {m: i for i, m in enumerate(calendar.month_abbr) if m}

ROW = re.compile(r"^\d{5}\s+(-?\d+) (\w{3}) (\d\d)\s+(\d\d):(\d\d):(\d\d)\s+(-?\d+)\s+(-?\d+)\s+(\d+)\s+(.*)$")


def pages(directory, prefix):
    for r in RANGES:
        text = (directory / f"{prefix}{r}.html").read_text(encoding="latin-1")
        text = html.unescape(re.sub(r"<[^>]*>", "", text))
        yield from text.splitlines()


def utc_seconds(year, mon, day, hh, mm, ss, delta_t):
    td = calendar.timegm((year, MONTHS[mon], day, hh, mm, ss, 0, 0, 0))
    return td - delta_t


def lat_lon(lat, lon):
    la = float(lat[:-1]) * (1 if lat[-1] == "N" else -1)
    lo = float(lon[:-1]) * (1 if lon[-1] == "E" else -1)
    return f"{la:g}", f"{lo:g}"


def solar(directory):
    for line in pages(directory, "SE"):
        m = ROW.match(line)
        if not m:
            continue
        year, mon, day, hh, mm, ss, dt, _luna, saros, rest = m.groups()
        year = int(year)
        if not FIRST_YEAR <= year <= LAST_YEAR:
            continue
        f = rest.split()
        # type, qle, gamma, mag, lat, lon, alt, [width], [duration]
        etype, gamma, mag, lat, lon = f[0], f[2], f[3], f[4], f[5]
        width = f[7] if len(f) > 7 and f[7] != "-" else ""
        d = re.fullmatch(r"(\d+)m(\d+)s", f[8]) if len(f) > 8 else None
        dur = str(int(d.group(1)) * 60 + int(d.group(2))) if d else ""
        la, lo = lat_lon(lat, lon)
        yield (utc_seconds(year, mon, int(day), int(hh), int(mm), int(ss), int(dt)),
               ["S", None, dt, etype, saros, gamma, mag, "", la, lo, dur, "", "", width])


def minutes(value):
    return "" if value == "-" else str(round(float(value) * 60))


def lunar(directory):
    for line in pages(directory, "LE"):
        m = ROW.match(line)
        if not m:
            continue
        year, mon, day, hh, mm, ss, dt, _luna, saros, rest = m.groups()
        year = int(year)
        if not FIRST_YEAR <= year <= LAST_YEAR:
            continue
        f = rest.split()
        # type, qse, gamma, penMag, umMag, pen, par, total, lat, lon
        etype, gamma, pen_mag, um_mag = f[0], f[2], f[3], f[4]
        pen, par, tot = f[5], f[6], f[7]
        la, lo = lat_lon(f[8], f[9])
        yield (utc_seconds(year, mon, int(day), int(hh), int(mm), int(ss), int(dt)),
               ["L", None, dt, etype, saros, gamma, um_mag, pen_mag, la, lo,
                minutes(tot), minutes(par), minutes(pen), ""])


def download(directory):
    directory.mkdir(parents=True, exist_ok=True)
    for prefix in ("SE", "LE"):
        for r in RANGES:
            url = f"https://eclipse.gsfc.nasa.gov/{prefix}cat5/{prefix}{r}.html"
            (directory / f"{prefix}{r}.html").write_bytes(urllib.request.urlopen(url, timeout=60).read())


def main(argv):
    if len(argv) == 3 and argv[1] == "--download":
        download(pathlib.Path(argv[2]))
        return 0
    if len(argv) != 2:
        print(__doc__)
        return 2
    directory = pathlib.Path(argv[1])
    rows = sorted(list(solar(directory)) + list(lunar(directory)), key=lambda r: r[0])
    header = ("kind", "greatest_utc_s", "delta_t_s", "type", "saros", "gamma", "magnitude",
              "pen_magnitude", "lat", "lon", "duration_s", "partial_s", "penumbral_s", "width_km")
    with OUT.open("w", encoding="utf-8", newline="\n") as out:
        out.write("# Eclipse Predictions by Fred Espenak (NASA's GSFC). Generated by tools/generate_eclipse_catalog.py\n")
        out.write("\t".join(header) + "\n")
        for t, cols in rows:
            cols[1] = str(t)
            out.write("\t".join(cols) + "\n")
    solar_n = sum(1 for _, c in rows if c[0] == "S")
    print(f"wrote {OUT.name}: {solar_n} solar, {len(rows) - solar_n} lunar")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
