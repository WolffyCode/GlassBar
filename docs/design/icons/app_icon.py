"""The app icon: a glass menu bar with a glass capsule of tiles dropped below it.

The full drawing is for 64 px and up. Its glass and fine marks turn to mush at 16 and 32 px, so those
sizes have their own flat drawings with every edge on the pixel grid.
"""

from dataclasses import dataclass

from svg_shapes import (
    GlassStyle, blur_filter, circle_path, continuous_rect_path, glass, glow, linear_gradient, rounded_rect_path,
    svg_document,
)

SKY_STOPS = ((0, "#4f95ff", 1), (0.5, "#3552dc", 1), (1, "#1f1766", 1))
ROSE, VIOLET, AQUA, DAYLIGHT = "#ff80b5", "#b068ff", "#86e6ff", "#dcebff"
# (lit colour, deep colour) of the three tiles in the capsule.
TILE_COLOURS = (("#ff9d8c", "#ff3f6c"), ("#ffd76a", "#ff8c00"), ("#7af5bd", "#0fae6a"))

# The full drawing, on the grid macOS 26 draws system app icons on: an 824 body centred on a 1024 canvas.
CANVAS = 1024
BODY_ORIGIN = 100
BODY_SIDE = 824
BODY_RADIUS = 216

STRIP_BOTTOM = 292
STRIP_CENTER_Y = 204
CAPSULE_LEFT, CAPSULE_TOP, CAPSULE_WIDTH, CAPSULE_HEIGHT = 178, 446, 668, 284
TILE_SIDE = 164
TILE_RADIUS = 50
TILE_STEP = 198

STRIP_GLASS = GlassStyle(
    frost=30, tint_stops=((0, "#ffffff", 0.3), (1, "#ffffff", 0.16)), rim_width=4, edge_glow=0.2,
    shadow_colour="#06102e", shadow_opacity=0.24, shadow_offset=16, shadow_sigma=18,
)
CAPSULE_GLASS = GlassStyle(
    frost=34, tint_stops=((0, "#ffffff", 0.52), (0.5, "#ffffff", 0.24), (1, "#ffffff", 0.34)), rim_width=7,
    edge_glow=0.55, shadow_colour="#0a0a46", shadow_opacity=0.5, shadow_offset=42, shadow_sigma=34,
)


@dataclass(frozen=True)
class SmallLayout:
    """A hand-placed drawing on a canvas of one unit per pixel. Rectangles are (x, y, width, height)."""

    side: int
    body: tuple
    body_radius: float
    strip_height: int
    menu_title: tuple
    pressed_item: tuple
    capsule: tuple
    tiles: tuple
    tile_radius: float


SMALL_32 = SmallLayout(
    side=32, body=(3, 3, 26, 26), body_radius=6.8, strip_height=6,
    menu_title=(7, 5, 6, 2), pressed_item=(21, 4, 4, 4), capsule=(4, 12, 24, 12),
    tiles=((6, 15, 6, 6), (13, 15, 6, 6), (20, 15, 6, 6)), tile_radius=1.75,
)
SMALL_16 = SmallLayout(
    side=16, body=(1, 1, 14, 14), body_radius=3.7, strip_height=4,
    menu_title=(3, 2, 3, 2), pressed_item=(10, 2, 2, 2), capsule=(2, 7, 12, 6),
    tiles=((4, 9, 2, 2), (7, 9, 2, 2), (10, 9, 2, 2)), tile_radius=0.4,
)

SMALL_LAYOUTS = {layout.side: layout for layout in (SMALL_16, SMALL_32)}


def source_name(pixel_side):
    """The drawing to rasterise for a bitmap of this many pixels."""
    return f"app-icon-{pixel_side}.svg" if pixel_side in SMALL_LAYOUTS else "app-icon.svg"


def sources():
    """Every drawing as file name to SVG markup."""
    small_drawings = {source_name(side): small_drawing(layout) for side, layout in SMALL_LAYOUTS.items()}
    return {source_name(CANVAS): full_drawing(), **small_drawings}


def full_drawing():
    body_path = continuous_rect_path(BODY_ORIGIN, BODY_ORIGIN, BODY_SIDE, BODY_SIDE, BODY_RADIUS)
    body_end = BODY_ORIGIN + BODY_SIDE
    defs = [
        f'<clipPath id="body-clip"><path d="{body_path}"/></clipPath>',
        blur_filter("body-shadow", 14),
        linear_gradient("body-rim", (BODY_ORIGIN, BODY_ORIGIN), (body_end, body_end), [
            (0, "#ffffff", 0.85), (0.3, "#ffffff", 0.22), (0.68, "#ffffff", 0.1), (1, "#ffffff", 0.55),
        ]),
        linear_gradient("sky", (200, 100), (760, 924), SKY_STOPS),
    ]

    scene = [f'<rect width="{CANVAS}" height="{CANVAS}" fill="url(#sky)"/>']
    for glow_id, center, radius, colour, opacity in [
        ("rose", (900, 880), 470, ROSE, 0.85),
        ("violet", (110, 760), 440, VIOLET, 0.7),
        ("aqua", (880, 150), 400, AQUA, 0.65),
        ("beam", (676, 270), 330, DAYLIGHT, 0.5),
    ]:
        glow_defs, glow_body = glow(glow_id, CANVAS, center, radius, colour, opacity)
        defs.append(glow_defs)
        scene.append(glow_body)
    artwork = [f'<g id="scene">{"".join(scene)}</g>']

    strip_path = f"M0,0H{CANVAS}V{STRIP_BOTTOM}H0Z"
    strip_bounds = (BODY_ORIGIN, BODY_ORIGIN, body_end, STRIP_BOTTOM)
    strip_defs, strip_body = glass("strip", strip_path, strip_bounds, "scene", STRIP_GLASS)
    defs.append(strip_defs)
    artwork.append(strip_body)

    # Laid out like a real menu bar, menus left and status items right, so nothing reads as a centred
    # screen cutout. The solid square is the pressed item the capsule has dropped from.
    artwork.append(f'<path d="{rounded_rect_path(238, STRIP_CENTER_Y - 17, 170, 34, 17)}" fill="#ffffff" opacity="0.55"/>')
    artwork.append(f'<path d="{continuous_rect_path(630, STRIP_CENTER_Y - 46, 92, 92, 28)}" fill="#ffffff"/>')
    for center_x in (554, 798):
        artwork.append(f'<path d="{circle_path(center_x, STRIP_CENTER_Y, 27)}" fill="#ffffff" opacity="0.62"/>')

    capsule_path = rounded_rect_path(CAPSULE_LEFT, CAPSULE_TOP, CAPSULE_WIDTH, CAPSULE_HEIGHT, CAPSULE_HEIGHT / 2)
    capsule_bounds = (CAPSULE_LEFT, CAPSULE_TOP, CAPSULE_LEFT + CAPSULE_WIDTH, CAPSULE_TOP + CAPSULE_HEIGHT)
    capsule_defs, capsule_body = glass("capsule", capsule_path, capsule_bounds, "scene", CAPSULE_GLASS)
    defs.append(capsule_defs)
    artwork.append(capsule_body)

    defs.append(blur_filter("tile-shadow", 12))
    tile_top = CAPSULE_TOP + CAPSULE_HEIGHT / 2 - TILE_SIDE / 2
    for index, (light, deep) in enumerate(TILE_COLOURS):
        tile_left = CANVAS / 2 - TILE_SIDE / 2 + (index - 1) * TILE_STEP
        tile_defs, tile_body = glossy_tile(index, tile_left, tile_top, light, deep)
        defs.append(tile_defs)
        artwork.append(tile_body)

    body = (
        f'<path d="{body_path}" fill="#000000" opacity="0.25" transform="translate(0 10)" filter="url(#body-shadow)"/>'
        f'<g clip-path="url(#body-clip)">{"".join(artwork)}'
        f'<path d="{body_path}" fill="none" stroke="url(#body-rim)" stroke-width="10"/></g>'
    )
    return svg_document(CANVAS, "".join(defs), body)


def glossy_tile(index, left, top, light, deep):
    """One lit tile of the full drawing, returned as (defs, body)."""
    path = continuous_rect_path(left, top, TILE_SIDE, TILE_SIDE, TILE_RADIUS)
    defs = "".join([
        linear_gradient(f"tile{index}", (left, top), (left, top + TILE_SIDE), [(0, light, 1), (1, deep, 1)]),
        linear_gradient(f"tile-rim{index}", (left, top), (left + TILE_SIDE, top + TILE_SIDE), [
            (0, "#ffffff", 0.95), (0.45, "#ffffff", 0.1), (1, "#ffffff", 0.4),
        ]),
        f'<clipPath id="tile-clip{index}"><path d="{path}"/></clipPath>',
    ])
    body = (
        f'<path d="{path}" fill="{deep}" opacity="0.5" transform="translate(0 14)" filter="url(#tile-shadow)"/>'
        f'<path d="{path}" fill="url(#tile{index})"/>'
        f'<g clip-path="url(#tile-clip{index})"><path d="{path}" fill="none" stroke="url(#tile-rim{index})" stroke-width="9"/></g>'
    )
    return defs, body


def small_drawing(layout):
    body_x, body_y, body_width, body_height = layout.body
    body_path = continuous_rect_path(body_x, body_y, body_width, body_height, layout.body_radius)
    shadow_scale = layout.side / SMALL_32.side
    defs = [
        f'<clipPath id="body-clip"><path d="{body_path}"/></clipPath>',
        blur_filter("soft-shadow", shadow_scale),
        linear_gradient("sky", (body_x, body_y), (body_x + body_width * 0.7, body_y + body_height), SKY_STOPS),
    ]

    artwork = [f'<rect width="{layout.side}" height="{layout.side}" fill="url(#sky)"/>']
    for glow_id, center, colour, opacity in [
        ("rose", (body_x + body_width, body_y + body_height), ROSE, 0.85),
        ("violet", (body_x, body_y + body_height * 0.8), VIOLET, 0.7),
    ]:
        glow_defs, glow_body = glow(glow_id, layout.side, center, body_width * 0.55, colour, opacity)
        defs.append(glow_defs)
        artwork.append(glow_body)

    strip_bottom = body_y + layout.strip_height
    artwork.append(f'<rect x="{body_x}" y="{body_y}" width="{body_width}" height="{layout.strip_height}" fill="#ffffff" opacity="0.38"/>')
    for (x, y, width, height), opacity in [(layout.menu_title, 0.7), (layout.pressed_item, 1)]:
        corner = min(width, height) / 4
        artwork.append(f'<path d="{rounded_rect_path(x, y, width, height, corner)}" fill="#ffffff" opacity="{opacity}"/>')
    artwork.append(f'<rect x="{body_x}" y="{strip_bottom}" width="{body_width}" height="1" fill="#0b1250" opacity="0.22"/>')

    capsule_x, capsule_y, capsule_width, capsule_height = layout.capsule
    capsule_path = rounded_rect_path(capsule_x, capsule_y, capsule_width, capsule_height, capsule_height / 2)
    artwork.append(
        f'<path d="{capsule_path}" fill="#0a0a46" opacity="0.5" transform="translate(0 {shadow_scale * 1.5:g})" filter="url(#soft-shadow)"/>'
        f'<path d="{capsule_path}" fill="#ffffff" opacity="0.86"/>'
    )
    for (x, y, width, height), (_, deep) in zip(layout.tiles, TILE_COLOURS):
        artwork.append(f'<path d="{rounded_rect_path(x, y, width, height, layout.tile_radius)}" fill="{deep}"/>')

    body = (
        f'<path d="{body_path}" fill="#000000" opacity="0.28" transform="translate(0 {shadow_scale:g})" filter="url(#soft-shadow)"/>'
        f'<g clip-path="url(#body-clip)">{"".join(artwork)}</g>'
    )
    return svg_document(layout.side, "".join(defs), body)
