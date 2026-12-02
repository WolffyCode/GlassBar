#!/usr/bin/env python3
"""Regenerates GlassBar's icons: the SVG sources beside this script and the images in the asset catalog.

    python3 docs/design/icons/generate.py

Needs rsvg-convert (brew install librsvg). Edit the drawings here, never the generated files.
"""

import json
import subprocess
from pathlib import Path

import app_icon
import menu_bar_icon

SOURCE_FOLDER = Path(__file__).resolve().parent
ASSET_CATALOG = SOURCE_FOLDER.parents[2] / "GlassBar" / "Assets.xcassets"
CATALOG_INFO = {"author": "xcode", "version": 1}
APP_ICON_POINT_SIDES = (16, 32, 128, 256, 512)
SCALES = (1, 2)


def scale_suffix(scale):
    return "" if scale == 1 else f"@{scale}x"


def render_png(source_name, png_path, pixel_side):
    subprocess.run(
        ["rsvg-convert", "-w", str(pixel_side), "-h", str(pixel_side), "-o", str(png_path), str(SOURCE_FOLDER / source_name)],
        check=True,
    )


def write_contents(folder, contents):
    folder.mkdir(parents=True, exist_ok=True)
    text = json.dumps({**contents, "info": CATALOG_INFO}, indent=2) + "\n"
    (folder / "Contents.json").write_text(text, encoding="utf-8")


def generate_app_icon():
    folder = ASSET_CATALOG / "AppIcon.appiconset"
    folder.mkdir(parents=True, exist_ok=True)
    images = []
    for point_side in APP_ICON_POINT_SIDES:
        for scale in SCALES:
            pixel_side = point_side * scale
            file_name = f"icon_{point_side}x{point_side}{scale_suffix(scale)}.png"
            render_png(app_icon.source_name(pixel_side), folder / file_name, pixel_side)
            images.append({"filename": file_name, "idiom": "mac", "scale": f"{scale}x", "size": f"{point_side}x{point_side}"})
    write_contents(folder, {"images": images})


def generate_menu_bar_icon():
    folder = ASSET_CATALOG / "MenuBarIcon.imageset"
    folder.mkdir(parents=True, exist_ok=True)
    images = []
    for scale in SCALES:
        file_name = f"menu-bar-icon{scale_suffix(scale)}.png"
        render_png(menu_bar_icon.SOURCES[scale], folder / file_name, menu_bar_icon.POINT_SIDE * scale)
        images.append({"filename": file_name, "idiom": "mac", "scale": f"{scale}x"})
    write_contents(folder, {"images": images, "properties": {"template-rendering-intent": "template"}})


def main():
    for file_name, markup in {**app_icon.sources(), **menu_bar_icon.sources()}.items():
        (SOURCE_FOLDER / file_name).write_text(markup, encoding="utf-8")
    write_contents(ASSET_CATALOG, {})
    generate_app_icon()
    generate_menu_bar_icon()


if __name__ == "__main__":
    main()
