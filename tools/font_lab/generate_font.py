#!/usr/bin/env python3
"""Build the original Roadstorm Geometric UI TrueType font from JSON recipes.

The glyph JSON is the editable design source. This program only interprets its
polygon/quadratic recipes, applies consistent winding and metrics, and writes a
deterministic font plus a machine-readable provenance manifest.
"""
from __future__ import annotations

import argparse
import hashlib
import io
import json
import sys
from pathlib import Path
from typing import Any

import fontTools
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.reverseContourPen import ReverseContourPen
from fontTools.pens.ttGlyphPen import TTGlyphPen

# The contour gate lives beside this script; resolve it explicitly so the
# generator also works under `python -P`/`-I`, which drop the script directory.
sys.path.insert(0, str(Path(__file__).resolve().parent))
from validate_contours import validate_font_bytes  # noqa: E402

FAMILY = "Roadstorm Geometric UI"
STYLE = "Regular"
VERSION = "1.001"
UNIQUE_ID = "RoadstormGeometricUI-Regular-1.001-20261203"
POSTSCRIPT_NAME = "RoadstormGeometricUI-Regular"
VENDOR = "RSTR"
ARTIFACT_DATE = "2026-12-03T00:00:00Z"
# 2026-12-03 00:00:00 UTC expressed in the OpenType/Mac epoch (1904-01-01).
FONT_TIMESTAMP = 3870579200
REQUIRED_CHARACTERS = (
    "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
    "abcdefghijklmnopqrstuvwxyz"
    "0123456789"
    " .,:;-/()%+'?!_°\"[]|"
)


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    return sha256_bytes(path.read_bytes())


def _command_points(commands: list[list[Any]]) -> list[tuple[float, float]]:
    points: list[tuple[float, float]] = []
    current: tuple[float, float] | None = None
    for command in commands:
        op = command[0]
        values = command[1:]
        if op == "M":
            if len(values) != 2:
                raise ValueError("M requires x y")
            current = (float(values[0]), float(values[1]))
            points.append(current)
        elif op == "L":
            if len(values) != 2 or current is None:
                raise ValueError("L requires a current point and x y")
            current = (float(values[0]), float(values[1]))
            points.append(current)
        elif op == "Q":
            if len(values) != 4 or current is None:
                raise ValueError("Q requires a current point, control x y, and end x y")
            current = (float(values[2]), float(values[3]))
            points.append(current)
        elif op == "Z":
            current = None
        else:
            raise ValueError(f"unsupported contour command: {op}")
    return points


def _signed_area(points: list[tuple[float, float]]) -> float:
    if len(points) < 3:
        return 0.0
    return 0.5 * sum(
        points[i][0] * points[(i + 1) % len(points)][1]
        - points[(i + 1) % len(points)][0] * points[i][1]
        for i in range(len(points))
    )


def _draw_or_reverse(
    pen: TTGlyphPen,
    contour: dict[str, Any],
    *,
    reverse: bool,
) -> None:
    if "points" in contour:
        points = [(float(x), float(y)) for x, y in contour["points"]]
        if len(points) < 3:
            raise ValueError("a polygon contour needs at least three points")
        if reverse:
            points.reverse()
        pen.moveTo(points[0])
        for point in points[1:]:
            pen.lineTo(point)
        pen.closePath()
        return

    commands = contour.get("commands")
    if not isinstance(commands, list) or not commands:
        raise ValueError("a curved contour needs a nonempty commands list")
    target = ReverseContourPen(pen) if reverse else pen
    started = False
    for command in commands:
        op = command[0]
        values = [float(value) for value in command[1:]]
        if op == "M" and len(values) == 2:
            target.moveTo(tuple(values))
            started = True
        elif op == "L" and len(values) == 2 and started:
            target.lineTo(tuple(values))
        elif op == "Q" and len(values) == 4 and started:
            target.qCurveTo(tuple(values[0:2]), tuple(values[2:4]))
        elif op == "Z":
            target.closePath()
            started = False
        else:
            raise ValueError(f"invalid contour command: {command!r}")


def build_glyph(recipe: dict[str, Any]) -> Any:
    pen = TTGlyphPen(None)
    for contour in recipe["contours"]:
        if "points" in contour:
            points = [(float(x), float(y)) for x, y in contour["points"]]
        else:
            points = _command_points(contour["commands"])
        area = _signed_area(points)
        if abs(area) < 1e-9:
            raise ValueError("degenerate contour")
        # TrueType uses clockwise outer contours and counterclockwise holes.
        # `area` is a y-up shoelace sum, so clockwise contours are negative.
        reverse = area < 0 if contour.get("hole", False) else area > 0
        _draw_or_reverse(pen, contour, reverse=reverse)
    return pen.glyph()


def _notdef_glyph() -> Any:
    pen = TTGlyphPen(None)
    outer = [(60, 0), (60, 700), (580, 700), (580, 0)]
    inner = [(145, 85), (145, 615), (495, 615), (495, 85)]
    for points in (outer, inner):
        pen.moveTo(points[0])
        for point in points[1:]:
            pen.lineTo(point)
        pen.closePath()
    return pen.glyph()


def _load_recipe(path: Path) -> dict[str, Any]:
    recipe = json.loads(path.read_text(encoding="utf-8"))
    if recipe.get("schema_version") != 1:
        raise ValueError("unsupported glyph recipe schema")
    if recipe.get("units_per_em") != 1000:
        raise ValueError("this generator requires 1000 units per em")
    glyphs = recipe.get("glyphs")
    if not isinstance(glyphs, dict):
        raise ValueError("glyphs must be an object")
    missing = [character for character in REQUIRED_CHARACTERS if character not in glyphs]
    if missing:
        raise ValueError(f"missing required glyph recipes: {missing!r}")
    if recipe.get("seed") is not None:
        raise ValueError("the deterministic recipe must have a null seed")
    for character, glyph in glyphs.items():
        if len(character) != 1:
            raise ValueError(f"glyph key is not one character: {character!r}")
        if not isinstance(glyph.get("advance"), int) or glyph["advance"] <= 0:
            raise ValueError(f"invalid advance for {character!r}")
        if not isinstance(glyph.get("contours"), list):
            raise ValueError(f"invalid contours for {character!r}")
        if character != " " and not glyph["contours"]:
            raise ValueError(f"non-space glyph has no contours: {character!r}")
        if character == " " and glyph["contours"]:
            raise ValueError("space must not have contours")
    return recipe


def build_font(recipe: dict[str, Any]) -> tuple[bytes, dict[str, Any]]:
    glyphs = recipe["glyphs"]
    glyph_order = [".notdef", *glyphs.keys()]
    fb = FontBuilder(1000, isTTF=True)
    fb.setupGlyphOrder(glyph_order)
    fb.setupCharacterMap({ord(character): character for character in glyphs})
    fb.setupGlyf({".notdef": _notdef_glyph(), **{name: build_glyph(value) for name, value in glyphs.items()}})

    metrics: dict[str, tuple[int, int]] = {}
    glyph_bounds: dict[str, dict[str, int] | None] = {}
    for name in glyph_order:
        glyph = fb.font["glyf"][name]
        if glyph.numberOfContours == 0:
            metrics[name] = (280 if name == " " else 640, 0)
            glyph_bounds[name] = None
            continue
        advance = 640 if name == ".notdef" else glyphs[name]["advance"]
        if glyph.xMin < 0 or glyph.xMax > advance:
            raise ValueError(
                f"glyph {name!r} escapes its advance width: "
                f"x={glyph.xMin}..{glyph.xMax}, advance={advance}"
            )
        if glyph.yMin < -200 or glyph.yMax > 800:
            raise ValueError(
                f"glyph {name!r} escapes the font vertical metrics: "
                f"y={glyph.yMin}..{glyph.yMax}"
            )
        metrics[name] = (advance, glyph.xMin)
        glyph_bounds[name] = {
            "xMin": glyph.xMin,
            "yMin": glyph.yMin,
            "xMax": glyph.xMax,
            "yMax": glyph.yMax,
        }

    fb.setupHorizontalMetrics(metrics)
    fb.setupHorizontalHeader(ascent=800, descent=-200, lineGap=0)
    fb.setupNameTable(
        {
            "familyName": FAMILY,
            "styleName": STYLE,
            "uniqueFontIdentifier": UNIQUE_ID,
            "fullName": f"{FAMILY} {STYLE}",
            "psName": POSTSCRIPT_NAME,
            "version": f"Version {VERSION}",
            "typographicFamily": FAMILY,
            "typographicSubfamily": STYLE,
        }
    )
    fb.setupOS2(
        version=4,
        sTypoAscender=800,
        sTypoDescender=-200,
        sTypoLineGap=0,
        usWinAscent=800,
        usWinDescent=200,
        sxHeight=500,
        sCapHeight=700,
        usWeightClass=500,
        usWidthClass=5,
        fsType=0,
        fsSelection=0x40,
        achVendID=VENDOR,
        usFirstCharIndex=min(ord(character) for character in glyphs),
        usLastCharIndex=max(ord(character) for character in glyphs),
        xAvgCharWidth=round(sum(value[0] for value in metrics.values()) / len(metrics)),
    )
    fb.setupPost(italicAngle=0.0, underlinePosition=-100, underlineThickness=50, isFixedPitch=0)
    fb.setupHead(
        tableVersion=1.0,
        fontRevision=float(VERSION),
        created=FONT_TIMESTAMP,
        modified=FONT_TIMESTAMP,
        lowestRecPPEM=8,
        fontDirectionHint=2,
    )
    fb.setupMaxp()

    output = io.BytesIO()
    fb.save(output)
    font_bytes = output.getvalue()
    font_summary = {
        "family": FAMILY,
        "style": STYLE,
        "version": VERSION,
        "units_per_em": 1000,
        "glyph_count": len(glyph_order),
        "cmap_character_count": len(glyphs),
        "ascender": 800,
        "descender": -200,
        "cap_height": 700,
        "x_height": 500,
        "characters": "".join(glyphs.keys()),
        "glyph_bounds": glyph_bounds,
    }
    return font_bytes, font_summary


def make_manifest(
    *,
    generator_path: Path,
    glyph_path: Path,
    recipe: dict[str, Any],
    font_bytes: bytes,
    font_summary: dict[str, Any],
    source_sha: str | None,
) -> dict[str, Any]:
    return {
        "schema_version": 1,
        "artifact": "roadstorm-ui-font",
        "artifact_date_utc": ARTIFACT_DATE,
        "repository_source_sha": source_sha,
        "family": FAMILY,
        "style": STYLE,
        "version": VERSION,
        "unique_font_identifier": UNIQUE_ID,
        "postscript_name": POSTSCRIPT_NAME,
        "rights": {
            "status": "candidate-for-later-CC0-dedication",
            "note": "Original project-authored recipes; no system font, font download, or named typeface copy was used.",
        },
        "generator": {
            "path": "tools/font_lab/generate_font.py",
            "sha256": sha256_file(generator_path),
            "fonttools_version": fontTools.__version__,
        },
        "inputs": [
            {
                "path": "assets/fonts/roadstorm_ui_glyphs.json",
                "sha256": sha256_file(glyph_path),
                "role": "editable polygon and quadratic glyph recipes",
            }
        ],
        "outputs": [
            {
                "path": "assets/fonts/roadstorm_ui.ttf",
                "sha256": sha256_bytes(font_bytes),
                "bytes": len(font_bytes),
            }
        ],
        "determinism": {
            "seed": recipe.get("seed"),
            "seed_note": recipe.get("seed_note"),
            "font_timestamp_mac_epoch": FONT_TIMESTAMP,
        },
        "font": font_summary,
        "limits": [
            "The font covers the authored Latin UI inventory, not general Unicode or localization.",
            "The generator validates recipe presence, advance containment, TrueType winding, contour validity (tools/font_lab/validate_contours.py), and build determinism; it does not prove perceptual readability or accessibility.",
        ],
    }


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--glyphs", type=Path, default=Path("assets/fonts/roadstorm_ui_glyphs.json"))
    parser.add_argument("--output", type=Path, default=Path("assets/fonts/roadstorm_ui.ttf"))
    parser.add_argument("--manifest", type=Path, default=Path("assets/fonts/roadstorm_ui_manifest.json"))
    parser.add_argument("--source-sha", default=None)
    parser.add_argument("--verify", action="store_true", help="verify current artifacts without writing")
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    generator_path = Path(__file__).resolve()
    try:
        recipe = _load_recipe(args.glyphs)
        source_sha = args.source_sha
        if args.verify and source_sha is None:
            if not args.manifest.is_file():
                raise ValueError("verification without --source-sha requires an existing manifest")
            recorded_manifest = json.loads(args.manifest.read_text(encoding="utf-8"))
            if not isinstance(recorded_manifest, dict):
                raise ValueError("recorded manifest must be a JSON object")
            if "repository_source_sha" not in recorded_manifest:
                raise ValueError("recorded manifest lacks repository_source_sha provenance")
            source_sha = recorded_manifest["repository_source_sha"]
        font_bytes, font_summary = build_font(recipe)
        contour_report = validate_font_bytes(font_bytes)
        if contour_report["status"] != "pass":
            raise ValueError(
                "contour validation failed for "
                f"{contour_report['failing_characters']!r}: {json.dumps(contour_report['failing_by_kind'], ensure_ascii=False)}"
            )
        manifest = make_manifest(
            generator_path=generator_path,
            glyph_path=args.glyphs,
            recipe=recipe,
            font_bytes=font_bytes,
            font_summary=font_summary,
            source_sha=source_sha,
        )
        manifest_bytes = (json.dumps(manifest, indent=2, sort_keys=True) + "\n").encode("utf-8")
        if args.verify:
            if not args.output.is_file() or not args.manifest.is_file():
                raise ValueError("verification requires existing font and manifest")
            if args.output.read_bytes() != font_bytes:
                raise ValueError("TTF differs from deterministic rebuild")
            if args.manifest.read_bytes() != manifest_bytes:
                raise ValueError("manifest differs from deterministic rebuild")
        else:
            args.output.parent.mkdir(parents=True, exist_ok=True)
            args.manifest.parent.mkdir(parents=True, exist_ok=True)
            args.output.write_bytes(font_bytes)
            args.manifest.write_bytes(manifest_bytes)
        print(json.dumps({
            "status": "verified" if args.verify else "generated",
            "font": str(args.output),
            "font_sha256": sha256_bytes(font_bytes),
            "font_bytes": len(font_bytes),
            "manifest": str(args.manifest),
            "manifest_sha256": sha256_bytes(manifest_bytes),
            "glyph_count": font_summary["glyph_count"],
            "cmap_character_count": font_summary["cmap_character_count"],
            "repository_source_sha": source_sha,
            "source_sha_role": "provenance; preserved from the recorded manifest during implicit verification",
            "fonttools_version": fontTools.__version__,
        }, indent=2, sort_keys=True))
        return 0
    except Exception as error:
        print(f"generate_font: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
