#!/usr/bin/env python3
"""Deterministic generator for the original Roadstorm Racer! application icon.

The icon is drawn from explicit flat-shaded polygons: a storm-sunset sky, a
low-poly ridge, and a road that zigzags toward the horizon as a lightning bolt
("road" plus "storm"). No external image, font, gradient or downloaded artwork
is used, and no generation service is involved: the SVG below is the complete
source, produced by this standard-library script.

The output is original project artwork, dedicated under CC0-1.0 like the rest
of the project's creative material (licenses/README.md "CC0 asset notice").

Usage:
    python3 -I tools/release_package/icon.py --write assets/branding/roadstorm_icon.svg
    python3 -I tools/release_package/icon.py --check assets/branding/roadstorm_icon.svg

Exit codes: 0 = written / up to date, 1 = committed icon differs from the
generator output, 2 = usage or I/O error.
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

CANVAS = 1024
# macOS-style icon grid: an 824 px rounded square centred on the canvas leaves
# a transparent margin so the shape matches neighbouring Dock icons. Windows
# and Linux reuse the same image.
TILE_ORIGIN = 100
TILE_SIZE = 824
TILE_RADIUS = 184

# Flat palette (no gradients): every facet is one solid colour.
PALETTE = {
    "sky_top": "#1b1740",
    "sky_storm": "#2b2358",
    "sky_mid": "#5a2a80",
    "sky_glow": "#b8326e",
    "sky_horizon": "#ff7b3a",
    "ridge_far": "#3b2266",
    "ridge_near": "#24184a",
    "ground_left": "#10343a",
    "ground_right": "#0b2a30",
    "bolt_light": "#ffe45c",
    "bolt_dark": "#ffb000",
    "bolt_edge": "#fff6c8",
    "dash": "#fffdf0",
}

# Facets in normalised tile coordinates (0..1 across the 824 px tile), drawn in
# order. Each entry is (palette key, [(x, y), ...]).
SKY_FACETS = (
    ("sky_top", [(0.0, 0.0), (1.0, 0.0), (1.0, 0.20), (0.0, 0.27)]),
    ("sky_storm", [(0.0, 0.27), (1.0, 0.20), (1.0, 0.34), (0.55, 0.30), (0.0, 0.38)]),
    ("sky_mid", [(0.0, 0.38), (0.55, 0.30), (1.0, 0.34), (1.0, 0.46), (0.0, 0.48)]),
    ("sky_glow", [(0.0, 0.48), (1.0, 0.46), (1.0, 0.56), (0.0, 0.57)]),
    ("sky_horizon", [(0.0, 0.57), (1.0, 0.56), (1.0, 0.72), (0.0, 0.72)]),
)
RIDGE_FACETS = (
    ("ridge_far", [(0.0, 0.68), (0.10, 0.60), (0.22, 0.65), (0.36, 0.57), (0.50, 0.66),
                   (0.70, 0.58), (0.86, 0.64), (1.0, 0.59), (1.0, 0.72), (0.0, 0.72)]),
    ("ridge_near", [(0.0, 0.72), (0.16, 0.67), (0.30, 0.71), (0.62, 0.69), (0.80, 0.72),
                    (1.0, 0.68), (1.0, 0.75), (0.0, 0.75)]),
)
GROUND_FACETS = (
    ("ground_left", [(0.0, 0.75), (0.50, 0.75), (0.34, 1.0), (0.0, 1.0)]),
    ("ground_right", [(0.50, 0.75), (1.0, 0.75), (1.0, 1.0), (0.34, 1.0)]),
)

# The road-bolt: wide near the viewer, zigzagging to a tip at the horizon.
# Left boundary bottom-to-tip, then right boundary tip-to-bottom.
BOLT_LEFT = [(0.20, 1.0), (0.40, 0.66), (0.30, 0.66), (0.52, 0.30), (0.46, 0.30), (0.62, 0.06)]
BOLT_RIGHT = [(0.62, 0.06), (0.66, 0.30), (0.74, 0.30), (0.58, 0.62), (0.70, 0.62), (0.80, 1.0)]
# The shading seam follows the middle of each road segment, so the left (lit)
# half and the right (shaded) half read as one faceted solid.
BOLT_SEAM = [(0.50, 1.0), (0.555, 0.66), (0.452, 0.62), (0.63, 0.30), (0.56, 0.30), (0.62, 0.06)]
# Centre-line dashes: (segment start, segment end, road width at start, road
# width at end, [(t0, t1), ...]) with t measured from the near end. Widths are
# perspective-shortened with the road.
DASH_SEGMENTS = (
    ((0.50, 1.0), (0.555, 0.66), 0.60, 0.31, ((0.06, 0.34), (0.56, 0.80))),
    ((0.452, 0.62), (0.63, 0.30), 0.256, 0.22, ((0.18, 0.42), (0.62, 0.84))),
)
DASH_WIDTH_RATIO = 0.07


def _dashes():
    """Return dash quads in normalised tile coordinates."""
    quads = []
    for (x0, y0), (x1, y1), w0, w1, spans in DASH_SEGMENTS:
        for t0, t1 in spans:
            corners = []
            for t, side in ((t0, -1), (t0, 1), (t1, 1), (t1, -1)):
                cx = x0 + (x1 - x0) * t
                cy = y0 + (y1 - y0) * t
                half = (w0 + (w1 - w0) * t) * DASH_WIDTH_RATIO / 2.0
                corners.append((cx + side * half, cy))
            quads.append(corners)
    return quads


def _point(x: float, y: float) -> str:
    """Map a normalised tile point to integer canvas pixels."""
    px = TILE_ORIGIN + round(x * TILE_SIZE)
    py = TILE_ORIGIN + round(y * TILE_SIZE)
    return "%d,%d" % (px, py)


def _polygon(colour_key: str, points) -> str:
    return '    <polygon fill="%s" points="%s"/>' % (PALETTE[colour_key], " ".join(_point(x, y) for x, y in points))


def _bolt_halves():
    """Return the lit (left) and shaded (right) bolt polygons."""
    left_half = BOLT_LEFT + list(reversed(BOLT_SEAM))[1:]
    right_half = BOLT_SEAM + BOLT_RIGHT[1:]
    return left_half, right_half


def render_svg() -> str:
    """Return the complete icon SVG as text. Pure and deterministic."""
    left_half, right_half = _bolt_halves()
    outline = BOLT_LEFT + BOLT_RIGHT[1:]
    lines = [
        '<?xml version="1.0" encoding="UTF-8"?>',
        "<!-- Roadstorm Racer! application icon. Original project artwork, CC0-1.0.",
        "     Generated by tools/release_package/icon.py; edit the generator, not this file. -->",
        '<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d">' % (CANVAS, CANVAS, CANVAS, CANVAS),
        "  <defs>",
        '    <clipPath id="tile">',
        '      <rect x="%d" y="%d" width="%d" height="%d" rx="%d" ry="%d"/>' % (
            TILE_ORIGIN, TILE_ORIGIN, TILE_SIZE, TILE_SIZE, TILE_RADIUS, TILE_RADIUS),
        "    </clipPath>",
        "  </defs>",
        '  <g clip-path="url(#tile)">',
    ]
    for key, points in SKY_FACETS + RIDGE_FACETS + GROUND_FACETS:
        lines.append(_polygon(key, points))
    # A pale rim one step outside the bolt keeps the silhouette readable at
    # 16-32 px against the dark ground.
    lines.append('    <polygon fill="none" stroke="%s" stroke-width="18" stroke-linejoin="miter" points="%s"/>' % (
        PALETTE["bolt_edge"], " ".join(_point(x, y) for x, y in outline)))
    lines.append(_polygon("bolt_light", left_half))
    lines.append(_polygon("bolt_dark", right_half))
    for dash in _dashes():
        lines.append(_polygon("dash", dash))
    lines.append("  </g>")
    lines.append("</svg>")
    return "\n".join(lines) + "\n"


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--write", type=Path, metavar="SVG", help="write the generated icon")
    mode.add_argument("--check", type=Path, metavar="SVG", help="fail if the file differs from the generator")
    mode.add_argument("--stdout", action="store_true", help="print the generated icon")
    args = parser.parse_args(argv)
    expected = render_svg().encode("utf-8")
    if args.stdout:
        sys.stdout.write(expected.decode("utf-8"))
        return 0
    if args.write is not None:
        try:
            args.write.parent.mkdir(parents=True, exist_ok=True)
            args.write.write_bytes(expected)
        except OSError as exc:
            print("icon: cannot write %s: %s" % (args.write, exc), file=sys.stderr)
            return 2
        print("icon: wrote %s (%d bytes)" % (args.write, len(expected)))
        return 0
    try:
        actual = args.check.read_bytes()
    except OSError as exc:
        print("icon: cannot read %s: %s" % (args.check, exc), file=sys.stderr)
        return 2
    if actual != expected:
        print("icon: FAIL %s differs from tools/release_package/icon.py output; regenerate with --write" % args.check, file=sys.stderr)
        return 1
    print("icon: PASS %s matches the generator (%d bytes)" % (args.check, len(actual)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
