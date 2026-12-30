#!/usr/bin/env python3
"""Builds ios/store/listing.json: the App Store text in the app's 12 languages.
Descriptions come from the Play listing (store/listing.md), with the lines about Android-only
features changed as extra.json says; the fields only Apple has are in extra.json too. Fails on
a missing language, a text over Apple's limit, or a mention of another platform."""
import json, pathlib, re, sys

HERE = pathlib.Path(__file__).resolve().parent
NAME = "Pale Blue Dot: Live Earth"
APPLE = {"en-US": "en-US", "ar": "ar-SA", "zh-CN": "zh-Hans", "fr-FR": "fr-FR", "de-DE": "de-DE",
         "hi-IN": "hi", "ja-JP": "ja", "ko-KR": "ko", "pt-BR": "pt-BR", "ro": "ro", "es-ES": "es-ES", "uk": "uk"}
LIMITS = {"name": 30, "subtitle": 30, "promotionalText": 170, "keywords": 100, "description": 4000}

listing = (HERE.parent.parent / "store/listing.md").read_text()
play = dict(re.findall(r"^## ([\w-]+)\n(.*?)(?=^## |\Z)", listing, re.S | re.M))
extra = json.loads((HERE / "extra.json").read_text())
out, bad = {}, []
for loc, apple in APPLE.items():
    text = dict(extra[apple])
    voice, widget = text.pop("voice"), text.pop("widget")
    description = play[loc].split("### Full description")[1].strip()
    if description.count(voice[0]) != 1:
        bad.append(f"{apple}: the voice phrase is not in the Play text once")
    description = description.replace(*voice)
    lines = description.split("\n")
    last = max(i for i, line in enumerate(lines) if line.startswith("•"))
    if "Earth Today" not in lines[last] and "Earth-Today" not in lines[last]:
        bad.append(f"{apple}: the last point is not about the widget")
    lines[last] = "• " + widget
    out[apple] = {"name": NAME, **text, "description": "\n".join(lines)}
    for field, limit in LIMITS.items():
        value = out[apple][field]
        if not value or len(value) > limit:
            bad.append(f"{apple} {field}: {len(value)} of {limit}")
        if re.search(r"android|google|play store", value, re.I):
            bad.append(f"{apple} {field}: names another platform")
    words = out[apple]["keywords"].split(",")
    if any(w != w.strip() or not w for w in words) or len(set(words)) != len(words):
        bad.append(f"{apple} keywords: a space, a gap or a repeat")
    shown = re.split(r"[\s,:.!、，]+", (NAME + " " + out[apple]["subtitle"]).lower())
    bad += [f"{apple} keywords: {w} is already in the name or subtitle" for w in words if w.lower() in shown]
    print(apple.ljust(8), " ".join(f"{f} {len(out[apple][f])}/{l}" for f, l in LIMITS.items()))
if bad:
    sys.exit("\n".join(bad))
(HERE / "listing.json").write_text(json.dumps(out, ensure_ascii=False, indent=1) + "\n")
