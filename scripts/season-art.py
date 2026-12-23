#!/usr/bin/env python3
"""Turns art/season/*.svg into the iOS image sets and the Android vector drawables. The web app uses the SVGs directly.
Run it from the repository's root after changing a drawing."""
import json
import re
import shutil
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
IOS = ROOT / "BrewCurve/Resources/Assets.xcassets/Season"
ANDROID = ROOT / "android/app/src/main/res/drawable"
INFO = {"author": "xcode", "version": 1}

IOS.mkdir(parents=True, exist_ok=True)
(IOS / "Contents.json").write_text(json.dumps({"info": INFO}, indent=2) + "\n")
for svg in sorted((ROOT / "art/season").glob("*.svg")):
    source, name = svg.read_text(), svg.stem
    folder = IOS / f"{name}.imageset"
    folder.mkdir(exist_ok=True)
    shutil.copyfile(svg, folder / svg.name)
    (folder / "Contents.json").write_text(json.dumps({
        "images": [{"filename": svg.name, "idiom": "universal"}], "info": INFO,
        "properties": {"preserves-vector-representation": True}}, indent=2) + "\n")

    width, height = re.search(r'viewBox="0 0 (\S+) (\S+)"', source).groups()
    paths = []
    for tag in re.findall(r"<path[^>]*>", source):
        attrs = dict(re.findall(r'([\w-]+)="([^"]*)"', tag))
        rule = ' android:fillType="evenOdd"' if attrs.get("fill-rule") == "evenodd" else ""
        paths.append(f'    <path android:fillColor="{attrs["fill"]}"{rule} android:pathData="{attrs["d"]}" />\n')
    (ANDROID / f"season_{name}.xml").write_text(
        f'<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="{width}dp" android:height="{height}dp"\n'
        f'    android:viewportWidth="{width}" android:viewportHeight="{height}">\n{"".join(paths)}</vector>\n')
    print(name)
