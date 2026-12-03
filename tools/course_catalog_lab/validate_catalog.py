#!/usr/bin/env python3
"""Standard-library strict validator for the source-only course catalog."""
import hashlib
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SCHEMA = "roadstorm.course_catalog.v1"
ENTRY_KEYS = {"course_id", "display_name", "source_path", "revision",
              "file_sha256", "status", "release_included"}
EXPECTED_IDS = ["course.riviera_run", "course.alpine_switchback",
                "course.emerald_rally", "course.canyon_voltage",
                "course.metro_sunset", "course.stormpeak_finale"]


def _pairs(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("duplicate-json-key: " + key)
        result[key] = value
    return result


def _constant(value):
    raise ValueError("non-finite-number: " + value)


def parse(text):
    return json.loads(text, object_pairs_hook=_pairs, parse_constant=_constant)


def finite_tree(value):
    if isinstance(value, float):
        return math.isfinite(value)
    if isinstance(value, dict):
        return all(finite_tree(child) for child in value.values())
    if isinstance(value, list):
        return all(finite_tree(child) for child in value)
    return True


def validate(text, source_root):
    errors = []
    try:
        document = parse(text)
    except (ValueError, RecursionError) as error:
        return [("invalid-json", str(error))]
    if not isinstance(document, dict) or set(document) != {"schema", "entries"}:
        return [("catalog-fields", "catalog requires exactly schema and entries")]
    if document["schema"] != SCHEMA:
        errors.append(("catalog-schema", "unsupported schema"))
    if not isinstance(document["entries"], list):
        return errors + [("catalog-fields", "entries must be an array")]
    ids, paths = set(), set()
    root = Path(source_root).resolve()
    for index, entry in enumerate(document["entries"]):
        where = f"entries[{index}]"
        if not isinstance(entry, dict) or set(entry) != ENTRY_KEYS:
            errors.append(("entry-fields", where + " fields"))
            continue
        for key in ENTRY_KEYS - {"release_included"}:
            if not isinstance(entry[key], str) or not entry[key] or entry[key].strip() != entry[key]:
                errors.append(("entry-type", where + "." + key))
        if any(not isinstance(entry[key], str) or not entry[key]
               for key in ENTRY_KEYS - {"release_included"}):
            continue
        if type(entry["release_included"]) is not bool:
            errors.append(("entry-type", where + ".release_included"))
            continue
        course_id = entry["course_id"]
        slug = course_id.removeprefix("course.")
        if (not course_id.startswith("course.") or not slug
                or any(c not in "abcdefghijklmnopqrstuvwxyz0123456789_" for c in slug)):
            errors.append(("course-id", where + ".course_id"))
            continue
        expected = f"content/courses/{slug}.json"
        if entry["source_path"] != expected:
            errors.append(("source-path", where + ".source_path"))
        if (not all(part.isdigit() and part.isascii() for part in entry["revision"].split("."))
                or len(entry["revision"].split(".")) < 3):
            errors.append(("entry-type", where + ".revision"))
        digest = entry["file_sha256"]
        if len(digest) != 64 or any(c not in "0123456789abcdef" for c in digest):
            errors.append(("entry-type", where + ".file_sha256"))
        if entry["status"] not in ("provisional", "release_ready"):
            errors.append(("status", where + ".status"))
        if entry["status"] == "provisional" and entry["release_included"]:
            errors.append(("release-included", where + ".release_included"))
        if course_id in ids:
            errors.append(("duplicate-id", where + ".course_id"))
        ids.add(course_id)
        if entry["source_path"] in paths:
            errors.append(("duplicate-path", where + ".source_path"))
        paths.add(entry["source_path"])
        if entry["source_path"] != expected:
            continue
        path = root / expected
        if not path.is_file():
            errors.append(("source-missing", where + ".source_path"))
            continue
        data = path.read_bytes()
        if hashlib.sha256(data).hexdigest() != digest:
            errors.append(("stale-hash", where + ".file_sha256"))
        try:
            source = json.loads(data, parse_constant=_constant)
        except (ValueError, UnicodeError) as error:
            errors.append(("source-invalid", where + ": " + str(error)))
            continue
        if (not isinstance(source, dict) or not finite_tree(source)
                or source.get("schema") != "roadstorm.road_source.v1"
                or source.get("course_id") != course_id
                or source.get("revision") != entry["revision"]):
            errors.append(("source-identity", where + " source identity or finite values"))
    actual_ids = [entry.get("course_id") for entry in document["entries"]
                  if isinstance(entry, dict)]
    if len(actual_ids) != len(EXPECTED_IDS) or set(actual_ids) != set(EXPECTED_IDS):
        errors.append(("catalog-cohort", "expected exactly the six current sources"))
    return errors


def load(path=ROOT / "content/courses/catalog.json", source_root=ROOT):
    text = Path(path).read_text(encoding="utf-8")
    return parse(text), validate(text, source_root)
