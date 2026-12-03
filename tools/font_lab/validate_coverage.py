#!/usr/bin/env python3
"""Best-effort coverage check for literal Roadstorm user-facing strings.

The extractor intentionally favors a small, auditable set of source patterns
over a full GDScript parser. It covers scene text properties, UI-named string
constants, direct Label.text literals, _set_label_text literals, and
_show_diagnostic literals. Runtime formatting, concatenation, translation,
input-derived text, and strings built in other ways remain outside its proof.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Iterable

from fontTools.ttLib import TTFont

REQUIRED_CHARACTERS = (
    "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
    "abcdefghijklmnopqrstuvwxyz"
    "0123456789"
    " .,:;-/()%+'?!_°\"[]|"
)
# Godot's TextServer consumes U+000A as a mandatory line break and draws no
# glyph for it, so a literal line feed needs no cmap entry. Verified with the
# pinned engine: a Label rendering "MAIN MENU\nRace graybox closed" in this
# font, with system fallback disabled, breaks the line and draws no box.
LINE_BREAK_CHARACTERS = frozenset("\n")
UI_NAME_TOKENS = ("LABEL", "TEXT", "HINT")
STRING_PATTERN = r'''(?P<quote>["'])(?P<value>(?:\\.|(?!(?P=quote)).)*)(?P=quote)'''
SCENE_TEXT_RE = re.compile(r"^\s*text\s*=\s*" + STRING_PATTERN, re.MULTILINE)
DIRECT_TEXT_RE = re.compile(r"\.text\s*=\s*" + STRING_PATTERN)
SET_LABEL_RE = re.compile(r"_set_label_text\s*\(\s*[^,\n]+,\s*" + STRING_PATTERN)
SHOW_DIAGNOSTIC_RE = re.compile(r"_show_diagnostic\s*\(\s*" + STRING_PATTERN)
STRING_LITERAL_RE = re.compile(STRING_PATTERN)


@dataclass(frozen=True)
class Literal:
    path: str
    line: int
    text: str


def decode_gd_literal(value: str) -> str:
    replacements = {
        "n": "\n",
        "r": "\r",
        "t": "\t",
        '"': '"',
        "'": "'",
        "\\": "\\",
    }
    output: list[str] = []
    index = 0
    while index < len(value):
        character = value[index]
        if character != "\\":
            output.append(character)
            index += 1
            continue
        index += 1
        if index >= len(value):
            raise ValueError("trailing string escape")
        escape = value[index]
        if escape == "u" and index + 4 < len(value):
            digits = value[index + 1:index + 5]
            if not re.fullmatch(r"[0-9A-Fa-f]{4}", digits):
                raise ValueError("invalid Unicode escape")
            output.append(chr(int(digits, 16)))
            index += 5
            continue
        output.append(replacements.get(escape, escape))
        index += 1
    return "".join(output)


def line_number(text: str, offset: int) -> int:
    return text.count("\n", 0, offset) + 1


def literals_in_match(text: str, match: re.Match[str], path: str) -> Iterable[Literal]:
    value = decode_gd_literal(match.group("value"))
    yield Literal(path, line_number(text, match.start()), value)


def extract_file(path: Path, root: Path) -> list[Literal]:
    text = path.read_text(encoding="utf-8")
    relative = path.relative_to(root).as_posix()
    literals: list[Literal] = []
    if path.suffix == ".tscn":
        for match in SCENE_TEXT_RE.finditer(text):
            literals.extend(literals_in_match(text, match, relative))
        return literals

    for match in DIRECT_TEXT_RE.finditer(text):
        literals.extend(literals_in_match(text, match, relative))
    for match in SET_LABEL_RE.finditer(text):
        literals.extend(literals_in_match(text, match, relative))
    for match in SHOW_DIAGNOSTIC_RE.finditer(text):
        literals.extend(literals_in_match(text, match, relative))

    lines = text.splitlines()
    index = 0
    while index < len(lines):
        declaration = re.match(r"^const\s+([A-Z][A-Z0-9_]*)\b(.*)$", lines[index])
        if declaration is None or not any(token in declaration.group(1) for token in UI_NAME_TOKENS):
            index += 1
            continue
        block = [declaration.group(2)]
        start_line = index + 1
        balance = declaration.group(2).count("[") - declaration.group(2).count("]")
        index += 1
        while balance > 0 and index < len(lines):
            block.append(lines[index])
            balance += lines[index].count("[") - lines[index].count("]")
            index += 1
        block_text = "\n".join(block)
        for match in STRING_LITERAL_RE.finditer(block_text):
            value = decode_gd_literal(match.group("value"))
            literals.append(Literal(relative, start_line, value))
    return literals


def extract_literals(root: Path) -> list[Literal]:
    found: list[Literal] = []
    for directory in (root / "src", root / "scenes"):
        if not directory.is_dir():
            raise ValueError(f"required source directory is absent: {directory}")
        for path in sorted(directory.rglob("*")):
            if path.is_file() and path.suffix in {".gd", ".tscn"}:
                found.extend(extract_file(path, root))
    unique = sorted(set(found), key=lambda item: (item.path, item.line, item.text))
    if not unique:
        raise ValueError("no user-facing literals were extracted; coverage would be vacuous")
    return unique


def codepoint_label(character: str) -> str:
    names = {
        " ": "SPACE",
        "\n": "LINE FEED",
        "\r": "CARRIAGE RETURN",
        "\t": "TAB",
    }
    return f"{names.get(character, character)} (U+{ord(character):04X})"


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path.cwd())
    parser.add_argument("--font", type=Path, default=Path("assets/fonts/roadstorm_ui.ttf"))
    parser.add_argument("--json", action="store_true", help="print only the JSON report")
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    root = args.root.resolve()
    font_path = args.font if args.font.is_absolute() else root / args.font
    try:
        with TTFont(font_path) as font:
            cmap = {chr(codepoint) for codepoint in (font.getBestCmap() or {})}
        literals = extract_literals(root)
        literal_characters = {character for literal in literals for character in literal.text}
        ignored_line_breaks = sorted(literal_characters & LINE_BREAK_CHARACTERS, key=ord)
        extracted_characters = literal_characters - LINE_BREAK_CHARACTERS
        required = set(REQUIRED_CHARACTERS)
        missing_required = sorted(required - cmap, key=ord)
        unsupported = sorted(extracted_characters - cmap, key=ord)
        occurrences: dict[str, list[dict[str, object]]] = {}
        for character in unsupported:
            occurrences[character] = [
                {"path": literal.path, "line": literal.line, "text": literal.text}
                for literal in literals
                if character in literal.text
            ]
        report = {
            "status": "pass" if not missing_required and not unsupported else "fail",
            "font": str(font_path.relative_to(root)) if font_path.is_relative_to(root) else str(font_path),
            "font_cmap_characters": len(cmap),
            "required_characters": len(required),
            "extracted_files": sorted({literal.path for literal in literals}),
            "extracted_literal_count": len(literals),
            "extracted_unique_characters": len(extracted_characters),
            "extracted_characters": "".join(sorted(extracted_characters, key=ord)),
            "ignored_line_breaks": [codepoint_label(character) for character in ignored_line_breaks],
            "missing_required": [codepoint_label(character) for character in missing_required],
            "unsupported": [codepoint_label(character) for character in unsupported],
            "unsupported_occurrences": occurrences,
            "limits": [
                "Best-effort lexical extraction, not a GDScript parser or runtime string audit.",
                "Covers scene text properties, UI-named constants, direct .text literals, _set_label_text literals, and _show_diagnostic literals.",
                "Does not resolve concatenation, formatting substitutions, translation, resource strings, or input-derived text.",
                "Literal line feeds (U+000A) are line breaks, not glyphs, and are reported under ignored_line_breaks instead of requiring a cmap entry.",
            ],
        }
        if args.json:
            print(json.dumps(report, indent=2, sort_keys=True))
        else:
            print(f"coverage: {report['status']}")
            print(f"font cmap characters: {report['font_cmap_characters']}")
            print(f"required characters: {report['required_characters']}")
            print(f"extracted literals: {report['extracted_literal_count']} from {len(report['extracted_files'])} files")
            print(f"extracted characters: {report['extracted_unique_characters']}")
            if missing_required:
                print("missing required: " + ", ".join(report["missing_required"]))
            if unsupported:
                print("unsupported: " + ", ".join(report["unsupported"]))
            if report["status"] == "pass":
                print("all required and extracted literal characters are supported")
        return 0 if report["status"] == "pass" else 1
    except Exception as error:
        print(f"validate_coverage: {error}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
