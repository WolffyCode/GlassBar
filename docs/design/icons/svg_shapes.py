"""SVG building blocks shared by the icon drawings."""

from dataclasses import dataclass

# Apple's continuous corner, in units of the radius: top-left corner, from the top edge to the left edge.
CORNER_EDGE = 1.52866498
CORNER_CURVES = [
    ((1.08849296, 0.0), (0.86840694, 0.0), (0.63149379, 0.07491139)),
    ((0.37282383, 0.16905956), (0.16905956, 0.37282383), (0.07491139, 0.63149379)),
    ((0.0, 0.86840694), (0.0, 1.08849296), (0.0, CORNER_EDGE)),
]


@dataclass(frozen=True)
class GlassStyle:
    frost: float
    tint_stops: tuple
    rim_width: float
    edge_glow: float
    shadow_colour: str
    shadow_opacity: float
    shadow_offset: float
    shadow_sigma: float


def number(value):
    return f"{round(value, 3):g}"


def svg_document(side, defs, body):
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" '
        f'width="{side}" height="{side}" viewBox="0 0 {side} {side}">'
        f'<defs>{defs}</defs>{body}</svg>\n'
    )


def continuous_rect_path(x, y, width, height, radius):
    right, bottom = x + width, y + height
    starts = [(CORNER_EDGE, 0.0)] + [curve[2] for curve in CORNER_CURVES[:-1]]
    reversed_curves = [
        (second_control, first_control, start)
        for start, (first_control, second_control, _) in zip(reversed(starts), reversed(CORNER_CURVES))
    ]

    def corner(curves, corner_x, corner_y, direction_x, direction_y):
        segments = []
        for curve in curves:
            points = [
                f"{number(corner_x + direction_x * u * radius)},{number(corner_y + direction_y * v * radius)}"
                for u, v in curve
            ]
            segments.append("C" + " ".join(points))
        return "".join(segments)

    inset = CORNER_EDGE * radius
    return "".join([
        f"M{number(x + inset)},{number(y)}",
        f"L{number(right - inset)},{number(y)}",
        corner(CORNER_CURVES, right, y, -1, 1),
        f"L{number(right)},{number(bottom - inset)}",
        corner(reversed_curves, right, bottom, -1, -1),
        f"L{number(x + inset)},{number(bottom)}",
        corner(CORNER_CURVES, x, bottom, 1, -1),
        f"L{number(x)},{number(y + inset)}",
        corner(reversed_curves, x, y, 1, 1),
        "Z",
    ])


def rounded_rect_path(x, y, width, height, radius):
    """Circular corners, for capsules and pixel-aligned shapes."""
    r = number(radius)
    return (
        f"M{number(x + radius)},{number(y)}"
        f"H{number(x + width - radius)}A{r},{r} 0 0 1 {number(x + width)},{number(y + radius)}"
        f"V{number(y + height - radius)}A{r},{r} 0 0 1 {number(x + width - radius)},{number(y + height)}"
        f"H{number(x + radius)}A{r},{r} 0 0 1 {number(x)},{number(y + height - radius)}"
        f"V{number(y + radius)}A{r},{r} 0 0 1 {number(x + radius)},{number(y)}Z"
    )


def circle_path(center_x, center_y, radius):
    r = number(radius)
    return (
        f"M{number(center_x - radius)},{number(center_y)}"
        f"A{r},{r} 0 1 1 {number(center_x + radius)},{number(center_y)}"
        f"A{r},{r} 0 1 1 {number(center_x - radius)},{number(center_y)}Z"
    )


def blur_filter(filter_id, sigma):
    return (
        f'<filter id="{filter_id}" filterUnits="userSpaceOnUse" x="-128" y="-128" width="1280" height="1280" '
        f'color-interpolation-filters="sRGB"><feGaussianBlur stdDeviation="{number(sigma)}"/></filter>'
    )


def linear_gradient(gradient_id, start, end, stops):
    """stops: (offset, colour, opacity); start and end are canvas coordinates."""
    stop_markup = "".join(
        f'<stop offset="{number(offset)}" stop-color="{colour}" stop-opacity="{number(opacity)}"/>'
        for offset, colour, opacity in stops
    )
    return (
        f'<linearGradient id="{gradient_id}" gradientUnits="userSpaceOnUse" x1="{number(start[0])}" '
        f'y1="{number(start[1])}" x2="{number(end[0])}" y2="{number(end[1])}">{stop_markup}</linearGradient>'
    )


def glow(gradient_id, canvas_side, center, radius, colour, opacity):
    """A soft radial light over the whole canvas, returned as (defs, body)."""
    defs = (
        f'<radialGradient id="{gradient_id}" gradientUnits="userSpaceOnUse" cx="{number(center[0])}" '
        f'cy="{number(center[1])}" r="{number(radius)}">'
        f'<stop offset="0" stop-color="{colour}" stop-opacity="{number(opacity)}"/>'
        f'<stop offset="0.55" stop-color="{colour}" stop-opacity="{number(opacity * 0.45)}"/>'
        f'<stop offset="1" stop-color="{colour}" stop-opacity="0"/></radialGradient>'
    )
    body = f'<rect width="{canvas_side}" height="{canvas_side}" fill="url(#{gradient_id})"/>'
    return defs, body


def glass(name, shape_path, bounds, backdrop_id, style):
    """A frosted slab over the element backdrop_id, returned as (defs, body).

    From the back: cast shadow, blurred copy of the backdrop, tint, inner light and specular rim.
    bounds is (left, top, right, bottom) of the shape; it orients the tint and rim gradients.
    """
    left, top, right, bottom = bounds
    defs = "".join([
        f'<clipPath id="{name}-clip"><path d="{shape_path}"/></clipPath>',
        blur_filter(f"{name}-frost", style.frost),
        blur_filter(f"{name}-shadow", style.shadow_sigma),
        blur_filter(f"{name}-edge", 12),
        linear_gradient(f"{name}-tint", (left, top), (left, bottom), style.tint_stops),
        linear_gradient(f"{name}-rim", (left, top), (right, bottom), [
            (0, "#ffffff", 1), (0.32, "#ffffff", 0.42), (0.62, "#ffffff", 0.2), (1, "#ffffff", 0.8),
        ]),
    ])
    body = (
        f'<path d="{shape_path}" fill="{style.shadow_colour}" opacity="{number(style.shadow_opacity)}" '
        f'transform="translate(0 {number(style.shadow_offset)})" filter="url(#{name}-shadow)"/>'
        f'<g clip-path="url(#{name}-clip)">'
        f'<g filter="url(#{name}-frost)"><use xlink:href="#{backdrop_id}"/></g>'
        f'<path d="{shape_path}" fill="url(#{name}-tint)"/>'
        f'<path d="{shape_path}" fill="none" stroke="#ffffff" stroke-width="34" opacity="{number(style.edge_glow)}" '
        f'filter="url(#{name}-edge)"/>'
        f'<path d="{shape_path}" fill="none" stroke="url(#{name}-rim)" stroke-width="{number(style.rim_width * 2)}"/>'
        f'</g>'
    )
    return defs, body
