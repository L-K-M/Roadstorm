#!/usr/bin/env python3
"""Standard-library checker for roadstorm.course_scenery.v1 recipes.

Checks, in order: strict JSON text (duplicate keys, nonfinite constants and
the recipe number-spelling limits), the JSON Schema document in this directory
(a draft 2020-12 subset evaluator), and the semantic rules that need no road
geometry: record-ID uniqueness, references between records, set-piece
membership, strictly increasing LOD distances, fog order, grid slot count,
section IDs present in the current road source (stale references), file name
versus course_id, and the three GAME_DESIGN set pieces and palette words.

Geometry (station bounds against section lengths, corridor intersection,
sign coverage and direction, grid and gate layout) belongs to
src/course/course_scenery_source.gd and its lab.

Exit status: 0 when every recipe passes, 1 when any finding is reported, 2
when a required recipe, road source or contract document is missing.
"""
import argparse
import hashlib
import json
import math
from pathlib import Path
import re
import sys

HERE = Path(__file__).resolve().parent
DEFAULT_ROOT = HERE.parents[1]
SCHEMA_PATH = HERE / "course_scenery.schema.json"
SCHEMA_ID = "roadstorm.course_scenery.v1"
MAX_FRACTION_DIGITS = 6
MAX_SIGNIFICANT_DIGITS = 15
MICRO_UNITS = 1000000
MIN_GRID_SLOTS = 8
SET_PIECE_COUNT = 3


class Finding(Exception):
    def __init__(self, code, message):
        super().__init__(message)
        self.code = code
        self.message = message


# --- Strict text -------------------------------------------------------------------


def _no_duplicates(pairs):
    seen = {}
    for key, value in pairs:
        if key in seen:
            raise Finding("invalid-json", "duplicate JSON object key %r" % key)
        seen[key] = value
    return seen


def _no_constants(token):
    raise Finding("invalid-json", "nonfinite JSON constant %s" % token)


def number_spelling_error(text):
    """Mirror of the loader's lexical guard: plain decimals only."""
    index = 0
    in_string = False
    while index < len(text):
        character = text[index]
        if in_string:
            if character == "\\":
                index += 2
                continue
            if character == '"':
                in_string = False
            index += 1
            continue
        if character == '"':
            in_string = True
            index += 1
            continue
        if character != "-" and not ("0" <= character <= "9"):
            index += 1
            continue
        start = index
        digits = fraction_digits = 0
        in_fraction = False
        while index < len(text):
            token = text[index]
            if "0" <= token <= "9":
                digits += 1
                if in_fraction:
                    fraction_digits += 1
            elif token == ".":
                in_fraction = True
            elif token in "eE":
                return "number at offset %d uses exponent notation" % start
            elif not (token == "-" and index == start):
                break
            index += 1
        if fraction_digits > MAX_FRACTION_DIGITS:
            return "number at offset %d has more than %d fractional digits" % (start, MAX_FRACTION_DIGITS)
        if digits > MAX_SIGNIFICANT_DIGITS:
            return "number at offset %d has more than %d digits" % (start, MAX_SIGNIFICANT_DIGITS)
    return ""


def strict_load(text):
    try:
        document = json.loads(text, object_pairs_hook=_no_duplicates, parse_constant=_no_constants)
    except json.JSONDecodeError as error:
        raise Finding("invalid-json", str(error))
    spelling = number_spelling_error(text)
    if spelling:
        raise Finding("number-spelling", spelling)
    return document


# --- Canonical form ----------------------------------------------------------------


def canonical_string(value):
    out = ['"']
    for character in value:
        code = ord(character)
        if character == '"':
            out.append('\\"')
        elif character == "\\":
            out.append("\\\\")
        elif code < 0x20:
            out.append("\\u%04x" % code)
        else:
            out.append(character)
    out.append('"')
    return "".join(out)


def canonical_number(value):
    micro = int(round(float(value) * MICRO_UNITS))
    if micro == 0:
        return "0"
    magnitude = abs(micro)
    text = str(magnitude // MICRO_UNITS)
    fraction = magnitude % MICRO_UNITS
    if fraction:
        text += "." + ("%06d" % fraction).rstrip("0")
    return ("-" if micro < 0 else "") + text


def canonical_json(value):
    if isinstance(value, dict):
        return "{" + ",".join(canonical_string(key) + ":" + canonical_json(value[key])
                              for key in sorted(value)) + "}"
    if isinstance(value, list):
        return "[" + ",".join(canonical_json(item) for item in value) + "]"
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, (int, float)):
        if not math.isfinite(value):
            raise ValueError("nonfinite number in canonical form")
        return canonical_number(value)
    if isinstance(value, str):
        return canonical_string(value)
    raise TypeError("unsupported canonical value %r" % (value,))


def canonical_sha256(document):
    return hashlib.sha256(canonical_json(document).encode("utf-8")).hexdigest()


# --- JSON Schema subset ------------------------------------------------------------


def _is_number(value):
    return isinstance(value, (int, float)) and not isinstance(value, bool)


def schema_errors(instance, schema, root, path="$"):
    """Draft 2020-12 subset: the keywords course_scenery.schema.json uses."""
    if "$ref" in schema:
        reference = schema["$ref"]
        if not reference.startswith("#/$defs/"):
            raise ValueError("unsupported $ref " + reference)
        return schema_errors(instance, root["$defs"][reference[len("#/$defs/"):]], root, path)
    if "oneOf" in schema:
        results = [schema_errors(instance, branch, root, path) for branch in schema["oneOf"]]
        matches = sum(1 for errors in results if not errors)
        if matches == 1:
            return []
        if matches == 0:
            closest = min(results, key=len)
            return closest if len(closest) == 1 else [(path, "matches none of the oneOf branches; closest: %s" % closest[0][1])]
        return [(path, "matches %d oneOf branches" % matches)]
    errors = []
    if "const" in schema and instance != schema["const"]:
        return [(path, "must be %r" % schema["const"])]
    if "enum" in schema and instance not in schema["enum"]:
        return [(path, "must be one of %s" % schema["enum"])]
    expected = schema.get("type")
    if expected == "object" and not isinstance(instance, dict):
        return [(path, "must be an object")]
    if expected == "array" and not isinstance(instance, list):
        return [(path, "must be an array")]
    if expected == "string" and not isinstance(instance, str):
        return [(path, "must be a string")]
    if expected == "boolean" and not isinstance(instance, bool):
        return [(path, "must be a boolean")]
    if expected in ("number", "integer") and not _is_number(instance):
        return [(path, "must be a number")]
    if expected == "integer" and float(instance) != math.floor(instance):
        return [(path, "must be an integer")]
    if _is_number(instance):
        if "minimum" in schema and instance < schema["minimum"]:
            errors.append((path, "must be >= %s" % schema["minimum"]))
        if "maximum" in schema and instance > schema["maximum"]:
            errors.append((path, "must be <= %s" % schema["maximum"]))
        if "exclusiveMinimum" in schema and instance <= schema["exclusiveMinimum"]:
            errors.append((path, "must be > %s" % schema["exclusiveMinimum"]))
        if "exclusiveMaximum" in schema and instance >= schema["exclusiveMaximum"]:
            errors.append((path, "must be < %s" % schema["exclusiveMaximum"]))
    if isinstance(instance, str):
        if "maxLength" in schema and len(instance) > schema["maxLength"]:
            errors.append((path, "is longer than %d" % schema["maxLength"]))
        if "pattern" in schema and not re.search(schema["pattern"], instance):
            errors.append((path, "does not match %s" % schema["pattern"]))
    if isinstance(instance, dict):
        properties = schema.get("properties", {})
        for key in schema.get("required", []):
            if key not in instance:
                errors.append((path, "missing required key %r" % key))
        for key, value in instance.items():
            if key in properties:
                errors.extend(schema_errors(value, properties[key], root, "%s.%s" % (path, key)))
            elif schema.get("additionalProperties") is False:
                errors.append((path, "unknown key %r" % key))
        if "minProperties" in schema and len(instance) < schema["minProperties"]:
            errors.append((path, "needs at least %d properties" % schema["minProperties"]))
    if isinstance(instance, list):
        if "minItems" in schema and len(instance) < schema["minItems"]:
            errors.append((path, "needs at least %d items" % schema["minItems"]))
        if "maxItems" in schema and len(instance) > schema["maxItems"]:
            errors.append((path, "allows at most %d items" % schema["maxItems"]))
        if "items" in schema:
            for index, item in enumerate(instance):
                errors.extend(schema_errors(item, schema["items"], root, "%s[%d]" % (path, index)))
    return errors


# --- Design and road context ---------------------------------------------------------


def load_design_courses(root):
    """{display name: (set pieces, palette words)} from GAME_DESIGN "Courses"."""
    text = (root / "docs/GAME_DESIGN.md").read_text(encoding="utf-8")
    section = text.split("\n## Courses\n", 1)[1].split("\n### ", 1)[0]
    courses = {}
    for line in section.splitlines():
        cells = [cell.strip() for cell in line.strip().strip("|").split("|")]
        if len(cells) != 3 or cells[0] in ("Course", "---") or ";" not in cells[2]:
            continue
        pieces, palette = cells[2].split(";", 1)
        courses[cells[0]] = ([piece.strip() for piece in pieces.split(",")],
                             [word.strip() for word in palette.split(",")])
    return courses


def load_display_names(root):
    catalog = json.loads((root / "content/courses/catalog.json").read_text(encoding="utf-8"))
    return {entry["course_id"]: entry["display_name"] for entry in catalog["entries"]}


def iter_section_refs(document):
    """(path, section_id) for every section-keyed reference."""
    def walk(value, path):
        if isinstance(value, dict):
            if "section_id" in value and ("fraction" in value or "offset_m" in value or path.endswith(".grid")):
                yield path, value["section_id"]
            for key, child in value.items():
                yield from walk(child, "%s.%s" % (path, key))
        elif isinstance(value, list):
            for index, child in enumerate(value):
                yield from walk(child, "%s[%d]" % (path, index))
    yield from walk(document, "$")


# --- Semantic rules ------------------------------------------------------------------


def semantic_findings(document, recipe_path, root, design, display_names):
    findings = []

    def add(code, message):
        findings.append((code, message))

    slug = recipe_path.stem
    if document["course_id"] != "course." + slug:
        add("course-file-mismatch", "course_id %s does not match file %s" % (document["course_id"], recipe_path.name))

    ids = {}
    records = [("generator_overrides", "override_id"), ("landmarks", "landmark_id"),
               ("spectacles", "spectacle_id"), ("set_pieces", "set_piece_id"),
               ("audio_zones", "zone_id"), ("camera_hints", "hint_id")]
    collected = [(key, index, record[id_key]) for key, id_key in records
                 for index, record in enumerate(document[key])]
    collected += [("sign_policy.decision_points", index, record["decision_id"])
                  for index, record in enumerate(document["sign_policy"]["decision_points"])]
    for key, index, record_id in collected:
        if record_id in ids:
            add("duplicate-id", "%s[%d] reuses record ID %s from %s" % (key, index, record_id, ids[record_id]))
        ids.setdefault(record_id, "%s[%d]" % (key, index))

    landmarks = {record["landmark_id"] for record in document["landmarks"]}
    spectacles = {record["spectacle_id"] for record in document["spectacles"]}
    owners = {}
    texts = set()
    for index, piece in enumerate(document["set_pieces"]):
        if not piece["landmark_ids"] and not piece["spectacle_ids"]:
            add("set-piece", "set_pieces[%d] has no members" % index)
        if piece["design_text"].lower() in texts:
            add("set-piece", "set_pieces[%d] repeats a design text" % index)
        texts.add(piece["design_text"].lower())
        for key, known in (("landmark_ids", landmarks), ("spectacle_ids", spectacles)):
            for member in piece[key]:
                if member not in known:
                    add("unknown-record-reference", "set_pieces[%d].%s names unknown %s" % (index, key, member))
                elif member in owners:
                    add("set-piece", "%s belongs to set_pieces[%d] and set_pieces[%d]" % (member, owners[member], index))
                owners.setdefault(member, index)
    for index, hint in enumerate(document["camera_hints"]):
        if hint["kind"] == "landmark_framing" and hint["target_id"] not in landmarks | spectacles:
            add("unknown-record-reference", "camera_hints[%d].target_id names unknown %s" % (index, hint["target_id"]))
        if hint["kind"] == "exposure_shift" and hint["exposure_ev"] == 0:
            add("exposure-zero", "camera_hints[%d].exposure_ev is zero" % index)
    for index, landmark in enumerate(document["landmarks"]):
        distances = landmark["lod_distances_m"]
        if any(later <= earlier for earlier, later in zip(distances, distances[1:])):
            add("lod-order", "landmarks[%d].lod_distances_m must strictly increase" % index)
    environment = document["environment"]
    if environment["fog"]["end_m"] <= environment["fog"]["start_m"]:
        add("fog-order", "environment.fog.end_m must exceed start_m")
    if len(set(environment["palette_keywords"])) != len(environment["palette_keywords"]):
        add("palette-keywords", "environment.palette_keywords repeat a word")
    grid = document["race_layout"]["grid"]
    if grid["columns"] * grid["rows"] < MIN_GRID_SLOTS:
        add("grid-slots", "the grid has fewer than %d slots" % MIN_GRID_SLOTS)

    road_path = root / "content/courses" / (slug + ".json")
    if not road_path.is_file():
        raise Finding("missing-road", "road source %s is missing" % road_path)
    road = json.loads(road_path.read_text(encoding="utf-8"))
    sections = {section["section_id"] for section in road["sections"]}
    for path, section_id in iter_section_refs(document):
        if section_id not in sections:
            add("stale-reference", "%s names section %s, which road revision %s does not have"
                % (path, section_id, road["revision"]))

    name = display_names.get(document["course_id"])
    if name not in design:
        add("design-mismatch", "GAME_DESIGN has no Courses row for %s" % document["course_id"])
    else:
        pieces, palette = design[name]
        authored = [piece["design_text"] for piece in document["set_pieces"]]
        if authored != pieces:
            add("design-mismatch", "set pieces %s do not match GAME_DESIGN %s" % (authored, pieces))
        if environment["palette_keywords"] != palette:
            add("design-mismatch", "palette keywords %s do not match GAME_DESIGN %s"
                % (environment["palette_keywords"], palette))
    return findings


def validate_text(text, recipe_path, root, schema, design, display_names):
    """Returns (findings, canonical sha256 or None)."""
    try:
        document = strict_load(text)
    except Finding as finding:
        return [(finding.code, finding.message)], None
    errors = schema_errors(document, schema, schema)
    if errors:
        return [("schema", "%s: %s" % error) for error in errors], None
    findings = semantic_findings(document, recipe_path, root, design, display_names)
    return findings, (None if findings else canonical_sha256(document))


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--root", type=Path, default=DEFAULT_ROOT, help="checkout root")
    parser.add_argument("--json", action="store_true", help="print one JSON summary")
    parser.add_argument("recipes", nargs="*", type=Path, help="recipes (default: the six catalog courses)")
    args = parser.parse_args(argv)
    root = args.root.resolve()
    try:
        schema = json.loads(SCHEMA_PATH.read_text(encoding="utf-8"))
        design = load_design_courses(root)
        display_names = load_display_names(root)
    except (OSError, IndexError, KeyError, ValueError) as error:
        print("COURSE_SCENERY_SCHEMA_MISSING %s" % error, file=sys.stderr)
        return 2
    recipes = args.recipes or [root / "content/courses/scenery" / (course_id.split(".", 1)[1] + ".json")
                               for course_id in display_names]
    missing = [str(path) for path in recipes if not path.is_file()]
    if missing:
        print("COURSE_SCENERY_RECIPE_MISSING %s" % ", ".join(missing), file=sys.stderr)
        return 2
    results = []
    for path in recipes:
        try:
            findings, digest = validate_text(path.read_text(encoding="utf-8"), path, root, schema, design, display_names)
        except Finding as finding:
            print("COURSE_SCENERY_RECIPE_MISSING %s" % finding.message, file=sys.stderr)
            return 2
        results.append({"recipe": str(path), "pass": not findings, "canonical_sha256": digest,
                        "findings": [{"code": code, "message": message} for code, message in findings]})
    passed = all(result["pass"] for result in results)
    if args.json:
        print(json.dumps({"pass": passed, "results": results}, indent=2, sort_keys=True))
    else:
        for result in results:
            print("%s %s %s" % ("PASS" if result["pass"] else "FAIL", result["recipe"],
                                result["canonical_sha256"] or json.dumps(result["findings"])))
    return 0 if passed else 1


if __name__ == "__main__":
    sys.exit(main())
