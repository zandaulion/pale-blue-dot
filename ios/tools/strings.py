#!/usr/bin/env python3
"""Turns the Android app's strings.xml files into the iOS app's Localizable.strings, so each
translation has one source. ios/Localization/overrides.json holds the texts that must differ on
iOS, by key and language. Texts that name Android or its wallpaper are left out unless they are
overridden there, and every key the Swift code names must exist in every language."""
import json, pathlib, re, shutil, sys, xml.etree.ElementTree as ET

IOS = pathlib.Path(__file__).resolve().parent.parent
RES = IOS.parent / "app/src/main/res"
OUT = IOS / "Generated/Strings"
LANGUAGES = {"values": "en", "values-ar": "ar", "values-de-rDE": "de", "values-es-rES": "es", "values-fr-rFR": "fr",
             "values-hi-rIN": "hi", "values-ja-rJP": "ja", "values-ko-rKR": "ko", "values-pt-rBR": "pt-BR",
             "values-ro": "ro", "values-uk": "uk", "values-zh-rCN": "zh-Hans"}


def unescape(text):
    """Android's escapes; its double quotes only protect the spaces."""
    out, i = [], 0
    while i < len(text):
        c = text[i]
        if c == "\\":
            i += 1
            c = text[i]
            if c == "u":
                out.append(chr(int(text[i + 1:i + 5], 16)))
                i += 4
            else:
                out.append({"n": "\n", "t": "\t"}.get(c, c))
        elif c != '"':
            out.append(c)
        i += 1
    return "".join(out)


overrides = json.loads((IOS / "Localization/overrides.json").read_text())
source = "\n".join(p.read_text() for folder in ("PaleBlueDot", "PaleBlueDotWidget", "Shared")
                   for p in (IOS / folder).rglob("*.swift"))
used = set(re.findall(r'\bL\("([a-z0-9_]+)"', source))
bad, dropped = [], {n.get("name") for n in ET.parse(RES / "values/strings.xml").getroot()
                    if n.get("name").startswith("wallpaper_") or re.search(r"android|wallpaper|google", n.text or "", re.I)}
dropped |= {k for k in used if k in overrides}
shutil.rmtree(OUT, ignore_errors=True)
english = {}
for folder, language in LANGUAGES.items():
    root = ET.parse(RES / folder / "strings.xml").getroot()
    values = {}
    for node in root.iter("string"):
        key, text = node.get("name"), unescape("".join(node.itertext()))
        if key in dropped or node.get("translatable") == "false":
            continue
        if node.get("formatted") != "false":
            text = re.sub(r"%(\d+)\$s", r"%\1$@", text)
            text = re.sub(r"%(\d+)\$d", r"%\1$lld", text)
            if key == "text_year_timeline_1_s":
                text = text.replace("%1$lld", "%1$@")  # a year is not written as 2,026
        values[key] = text
    for key, texts in overrides.items():
        if language in texts:
            values[key] = texts[language]
        else:
            bad.append(f"{language}: no override for {key}")
    bad += [f"{language}: {key} is missing" for key in sorted(used - values.keys())]
    bad += [f"{language}: {key} names Android" for key, text in values.items()
            if re.search(r"android|google", text, re.I)]
    english = english or values
    formats = lambda t: sorted(re.findall(r"%\d+\$(?:lld|@)", t))
    bad += [f"{language}: {key} has other placeholders than English" for key in values.keys() & english.keys()
            if formats(values[key]) != formats(english[key])]
    target = OUT / f"{language}.lproj"
    target.mkdir(parents=True)
    escape = lambda t: t.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")
    (target / "Localizable.strings").write_text(
        "".join(f'"{k}" = "{escape(v)}";\n' for k, v in sorted(values.items())))
if bad:
    sys.exit("\n".join(bad[:60]))
print(f"{len(english)} texts in {len(LANGUAGES)} languages, {len(used)} named in the code")
