"""The menu bar template icon: three dots in a ring, the usual sign for "more"."""

from dataclasses import dataclass

from svg_shapes import circle_path, svg_document

POINT_SIDE = 18
TEMPLATE_INK = "#000000"


@dataclass(frozen=True)
class GlyphLayout:
    """Placed on the 18 pt canvas, centred on (9, 9). Lengths are in points."""

    ring_radius: float
    stroke: float
    dot_centers: tuple
    dot_radius: float


# At 2x the ring's outer and inner edges and the dots' sides all fall on whole pixels: half points.
RETINA = GlyphLayout(ring_radius=7.5, stroke=2, dot_centers=(5.5, 9, 12.5), dot_radius=1)
# Half points would blur at 1x, so this drawing is a point smaller all round, its edges on whole points.
STANDARD = GlyphLayout(ring_radius=7, stroke=2, dot_centers=(6, 9, 12), dot_radius=1)

SOURCES = {1: "menu-bar-icon-1x.svg", 2: "menu-bar-icon.svg"}


def sources():
    """Every drawing as file name to SVG markup."""
    return {SOURCES[1]: drawing(STANDARD), SOURCES[2]: drawing(RETINA)}


def drawing(layout):
    outer = circle_path(9, 9, layout.ring_radius)
    inner = circle_path(9, 9, layout.ring_radius - layout.stroke)
    dots = "".join(circle_path(center_x, 9, layout.dot_radius) for center_x in layout.dot_centers)
    # One even-odd path: asset catalogs and AppKit render it without masks.
    path = f'<path fill="{TEMPLATE_INK}" fill-rule="evenodd" d="{outer}{inner}{dots}"/>'
    return svg_document(POINT_SIDE, "", path)
