#!/usr/bin/env python3
"""python3 tools/make_app_icon.py -> Resources/Assets.xcassets/AppIcon.appiconset (PLAN 6.7).

Rasterises Design/AppIcon/icon-beacon.svg with headless Chromium into three 1024 px PNGs: default (opaque, full bleed,
no rounded corners), dark (same ring and dot on a deeper near-black field) and tinted (grey-scale glyph on transparent).
"""
import json, pathlib, re, shutil, subprocess, tempfile
from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parent.parent
SVG = (ROOT / "Design/AppIcon/icon-beacon.svg").read_text()
OUT = ROOT / "Resources/Assets.xcassets/AppIcon.appiconset"

# Dark: the same artwork on a deeper field with weaker glows.
DARK = (SVG.replace("#2B2250", "#0E0B1A").replace("#1A1630", "#07060D").replace("#110E1C", "#030206")
        .replace('stop-opacity=".55"', 'stop-opacity=".22"').replace('stop-opacity=".42"', 'stop-opacity=".16"')
        .replace('fill="#1D1836"', 'fill="#07060D"'))

# Tinted: only the ring and the dot, in greys, with the ring cut away around the dot; no background.
TINTED = """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024"><defs>
<mask id="cut"><rect width="1024" height="1024" fill="#fff"/><circle cx="679" cy="369" r="150" fill="#000"/></mask></defs>
<circle cx="512" cy="536" r="236" fill="none" stroke="#D2D2D2" stroke-width="96" mask="url(#cut)"/>
<circle cx="679" cy="369" r="112" fill="#FFFFFF"/></svg>"""


def render(svg: str, dest: pathlib.Path, transparent: bool) -> None:
    with tempfile.TemporaryDirectory() as tmp:
        html = pathlib.Path(tmp) / "icon.html"
        html.write_text(f'<!doctype html><html><body style="margin:0;background:{"transparent" if transparent else "#000"}">'
                        f'<div style="width:1024px;height:1024px;overflow:hidden">{svg}</div></body></html>')
        shot = pathlib.Path(tmp) / "shot.png"
        cmd = ["chromium", "--headless=new", "--no-sandbox", "--hide-scrollbars", "--force-device-scale-factor=1",
               "--window-size=1024,1024", f"--screenshot={shot}", html.as_uri()]
        if transparent:
            cmd.insert(-1, "--default-background-color=00000000")
        subprocess.run(cmd, check=True, capture_output=True, timeout=60)
        img = Image.open(shot)
        if not transparent:
            img = img.convert("RGB")  # an App Store icon has no alpha channel
        else:
            img = img.convert("RGBA")
        assert img.size == (1024, 1024), img.size
        img.save(dest, optimize=True)


def main() -> None:
    shutil.rmtree(OUT, ignore_errors=True)
    OUT.mkdir(parents=True)
    render(SVG, OUT / "icon-default.png", False)
    render(DARK, OUT / "icon-dark.png", False)
    render(TINTED, OUT / "icon-tinted.png", True)
    entry = lambda name, value=None: {
        **({"appearances": [{"appearance": "luminosity", "value": value}]} if value else {}),
        "filename": name, "idiom": "universal", "platform": "ios", "size": "1024x1024"}
    contents = {"images": [entry("icon-default.png"), entry("icon-dark.png", "dark"), entry("icon-tinted.png", "tinted")],
                "info": {"author": "xcode", "version": 1}}
    (OUT / "Contents.json").write_text(json.dumps(contents, indent=2) + "\n")
    (OUT.parent / "Contents.json").write_text(json.dumps({"info": {"author": "xcode", "version": 1}}, indent=2) + "\n")
    print("wrote", OUT)


if __name__ == "__main__":
    main()
