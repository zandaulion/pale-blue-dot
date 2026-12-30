#!/usr/bin/env python3
"""Copies the city list out of the Android app's CityCatalog.kt, so there is one list. The names
come from the translations, under city_<id>. Run after strings.py."""
import json, pathlib, re

IOS = pathlib.Path(__file__).resolve().parent.parent
source = (IOS.parent / "app/src/main/java/com/globe/app/places/CityCatalog.kt").read_text()
rows = re.findall(r'SavedPlace\("(city:[a-z0-9-]+)", "([^"]+)", (-?[\d.]+), (-?[\d.]+), "([^"]+)"\)', source)
assert len(rows) == source.count("SavedPlace(\"") > 200, "every city was read"
english = (IOS / "Generated/Strings/en.lproj/Localizable.strings").read_text()
missing = [i for i, *_ in rows if f'"{i.replace(":", "_").replace("-", "_")}" = ' not in english]
assert not missing, f"cities without a translated name: {missing}"
(IOS / "Generated/cities.json").write_text(json.dumps(
    [{"id": i, "name": n, "at": {"lat": float(a), "lon": float(o)}, "zone": z} for i, n, a, o, z in rows], ensure_ascii=False))
print(len(rows), "cities")
