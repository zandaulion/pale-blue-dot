#!/usr/bin/env python3
"""Copies the guided journeys out of the Android app's journeys_v1.json, with each text replaced by
its translation key from JourneyStrings.kt. Run after strings.py."""
import json, pathlib, re

IOS = pathlib.Path(__file__).resolve().parent.parent
APP = IOS.parent / "app/src/main"
keys = dict(re.findall(r'"([a-z_0-9/]+)" to R\.string\.(\w+)', (APP / "java/com/globe/app/explore/JourneyStrings.kt").read_text()))
english = (IOS / "Generated/Strings/en.lproj/Localizable.strings").read_text()
root = json.loads((APP / "assets/journeys_v1.json").read_text())
assert root["schema"] == 1


def key(path):
    assert f'"{keys[path]}" = ' in english, f"{path} has no translated text"
    return keys[path]


for journey in root["journeys"]:
    here = journey["id"]
    journey["title"] = key(f"{here}/title")
    for step in journey["steps"]:
        for field in ("title", "instruction", "action", "right", "wrong"):
            if field in step:
                step[field] = key(f"{here}/{step['id']}/{field}")
        if "options" in step:
            step["options"] = [key(f"{here}/{step['id']}/option_{i}") for i in range(len(step["options"]))]
(IOS / "Generated/journeys.json").write_text(json.dumps(root["journeys"]))
print(len(root["journeys"]), "journeys")
