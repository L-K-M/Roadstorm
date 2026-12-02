#!/usr/bin/env python3
"""Render a proof/contact sheet from the actual Roadstorm TTF with Pillow."""
from __future__ import annotations

import argparse
import hashlib
import json
import sys
from pathlib import Path

import PIL
from fontTools.ttLib import TTFont
from PIL import Image, ImageDraw, ImageFont

ALPHABET_UPPER = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
ALPHABET_LOWER = "abcdefghijklmnopqrstuvwxyz"
DIGITS = "0123456789"
PUNCTUATION = ".,:;-/()%+'?!_°"
HUD_STRINGS = [
    "km/h   mph   R",
    "GRIP   DRIFT ENTRY   SUSTAINED DRIFT",
    "RECOVERY   AIRBORNE",
    "QUALIFYING DRIFT   REVERSE",
    "0   1   2   3   4   5   6   7   8   9",
    "SUSTAINED DRIFT -999°",
    "125% stress",
]
MENU_STRINGS = [
    "Roadstorm Racer!",
    "Driving Lab (graybox)",
    "Quit",
    "Esc - back to menu",
    "M0 shell - Driving Lab (graybox) is playable; other modes are not implemented yet.",
]


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def wrap_pixels(draw: ImageDraw.ImageDraw, text: str, font: ImageFont.FreeTypeFont, width: int) -> list[str]:
    words = text.split(" ")
    lines: list[str] = []
    current = ""
    for word in words:
        candidate = word if not current else f"{current} {word}"
        if draw.textlength(candidate, font=font) <= width:
            current = candidate
            continue
        if current:
            lines.append(current)
        current = word
    if current:
        lines.append(current)
    return lines


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--font", type=Path, default=Path("assets/fonts/roadstorm_ui.ttf"))
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--native-size", type=int, default=32)
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    try:
        with TTFont(args.font) as font:
            cmap = set(font.getBestCmap() or {})
        samples = [
            "Roadstorm Geometric UI Regular",
            f"Native {args.native_size} px",
            f"150% {round(args.native_size * 1.5)} px",
            "Uppercase",
            "Lowercase",
            "Digits",
            "Punctuation",
            "HUD strings",
            "Menu strings",
            ALPHABET_UPPER,
            ALPHABET_LOWER,
            DIGITS,
            PUNCTUATION,
            *HUD_STRINGS,
            *MENU_STRINGS,
            f"TTF SHA256 {sha256(args.font)}",
        ]
        missing = sorted({character for sample in samples for character in sample if ord(character) not in cmap})
        if missing:
            raise ValueError(f"font lacks proof-sheet characters: {missing!r}")
        if args.native_size <= 0:
            raise ValueError("native size must be positive")

        width = 1600
        margin = 56
        background = (8, 15, 27, 255)
        panel = (15, 28, 46, 255)
        foreground = (238, 245, 252, 255)
        muted = (139, 165, 190, 255)
        accent = (80, 220, 210, 255)
        image = Image.new("RGBA", (width, 3600), background)
        draw = ImageDraw.Draw(image)
        native = ImageFont.truetype(str(args.font), args.native_size)
        large = ImageFont.truetype(str(args.font), round(args.native_size * 1.5))
        title_font = ImageFont.truetype(str(args.font), args.native_size + 8)
        y = margin

        def line(text: str, font: ImageFont.FreeTypeFont, color: tuple[int, int, int, int], gap: int = 12) -> None:
            nonlocal y
            draw.text((margin, y), text, font=font, fill=color)
            y += font.size + gap

        line("Roadstorm Geometric UI Regular", title_font, accent, 6)
        line(f"TTF SHA256 {sha256(args.font)}", native, muted, 28)

        for label, font, accent_color in (
            (f"Native {args.native_size} px", native, accent),
            (f"150% {round(args.native_size * 1.5)} px", large, (255, 190, 92, 255)),
        ):
            draw.rounded_rectangle((margin - 18, y - 8, width - margin + 18, y + font.size + 12), radius=12, fill=panel)
            line(label, font, accent_color, 22)
            line("Uppercase", font, muted, 4)
            line(ALPHABET_UPPER, font, foreground, 18)
            line("Lowercase", font, muted, 4)
            line(ALPHABET_LOWER, font, foreground, 18)
            line("Digits", font, muted, 4)
            line(DIGITS, font, foreground, 18)
            line("Punctuation", font, muted, 4)
            line(PUNCTUATION, font, foreground, 24)
            line("HUD strings", font, muted, 6)
            for sample in HUD_STRINGS:
                line(sample, font, foreground, 8)
            y += 12
            line("Menu strings", font, muted, 6)
            for sample in MENU_STRINGS:
                for wrapped in wrap_pixels(draw, sample, font, width - 2 * margin):
                    line(wrapped, font, foreground, 8)
            y += 34

        final_height = y + margin
        image = image.crop((0, 0, width, final_height))
        args.output.parent.mkdir(parents=True, exist_ok=True)
        image.save(args.output, format="PNG", optimize=True)
        metadata = {
            "status": "rendered-not-visually-approved",
            "font": str(args.font),
            "font_sha256": sha256(args.font),
            "output": str(args.output),
            "output_sha256": sha256(args.output),
            "width": image.width,
            "height": image.height,
            "native_size_px": args.native_size,
            "scaled_size_px": round(args.native_size * 1.5),
            "scale_percent": 150,
            "pillow_version": PIL.__version__,
            "samples": samples,
        }
        metadata_path = args.output.with_suffix(".json")
        metadata_path.write_text(json.dumps(metadata, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        print(json.dumps(metadata, indent=2, sort_keys=True))
        return 0
    except Exception as error:
        print(f"render_proof: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
