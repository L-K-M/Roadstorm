#!/usr/bin/env python3
"""Standard-library strict validator for the source-only twelve-car catalog."""
import hashlib
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SCHEMA = "roadstorm.car_catalog.v1"
ENTRY_KEYS = {"car_id", "display_name", "role", "source_path", "revision",
              "file_sha256", "status", "release_included"}
ROLES = {"starter", "balanced", "drift", "high-speed", "rally", "muscle", "exotic"}
EXPECTED_IDS = ["car.sparrow", "car.balanced_starter", "car.slidewinder",
                "car.trailbox", "car.longshot", "car.meridian", "car.prism",
                "car.rook", "car.sandhammer", "car.arrowhead", "car.thunderbrick",
                "car.vortex"]
EXPECTED_PATHS = ["content/cars/starter/sparrow.json", "content/cars/starter/comet.json",
                  "content/cars/starter/slidewinder.json"] + [
                  f"content/cars/rewards_{group}/{name}.json" for group, name in (
                      ("a", "trailbox"), ("a", "longshot"), ("a", "meridian"),
                      ("b", "prism"), ("b", "rook"), ("b", "sandhammer"),
                      ("c", "arrowhead"), ("c", "thunderbrick"), ("c", "vortex"))]
# Starter roles come from the design table. Reward roles classify its explicit
# silhouette text using the existing recipe role vocabulary, not recipe metadata.
EXPECTED_ROLES = ["starter", "starter", "starter", "rally", "muscle", "exotic",
                  "exotic", "rally", "muscle", "exotic", "balanced", "exotic"]


def _pairs(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("duplicate-json-key: " + key)
        result[key] = value
    return result


def _constant(value):
    raise ValueError("non-finite-number: " + value)


def _float(value):
    number = float(value)
    if not math.isfinite(number):
        raise ValueError("non-finite-number: " + value)
    return number


def parse(text):
    return json.loads(text, object_pairs_hook=_pairs, parse_constant=_constant,
                      parse_float=_float)


def finite_tree(value):
    if isinstance(value, float):
        return math.isfinite(value)
    if isinstance(value, dict):
        return all(finite_tree(child) for child in value.values())
    if isinstance(value, list):
        return all(finite_tree(child) for child in value)
    return True


def validate(text, source_root):
    try:
        document = parse(text)
    except (ValueError, RecursionError) as error:
        return [("invalid-json", str(error))]
    if not isinstance(document, dict) or set(document) != {"schema", "entries"}:
        return [("catalog-fields", "catalog requires exactly schema and entries")]
    errors = []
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
        strings = ENTRY_KEYS - {"release_included"}
        for key in strings:
            if not isinstance(entry[key], str) or not entry[key] or entry[key].strip() != entry[key]:
                errors.append(("entry-type", where + "." + key))
        if any(not isinstance(entry[key], str) or not entry[key] for key in strings):
            continue
        if type(entry["release_included"]) is not bool:
            errors.append(("entry-type", where + ".release_included"))
            continue
        car_id = entry["car_id"]
        slug = car_id.removeprefix("car.")
        if (not car_id.startswith("car.") or not slug
                or any(c not in "abcdefghijklmnopqrstuvwxyz0123456789._-" for c in slug)):
            errors.append(("car-id", where + ".car_id"))
            continue
        if car_id in ids:
            errors.append(("duplicate-id", where + ".car_id"))
        ids.add(car_id)
        if entry["source_path"] in paths:
            errors.append(("duplicate-path", where + ".source_path"))
        paths.add(entry["source_path"])
        expected = EXPECTED_PATHS[index] if index < len(EXPECTED_PATHS) else ""
        if not expected or entry["source_path"] != expected:
            errors.append(("source-path", where + ".source_path"))
        if entry["role"] not in ROLES:
            errors.append(("role", where + ".role"))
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
            source = parse(data.decode("utf-8"))
        except (ValueError, UnicodeError, RecursionError) as error:
            errors.append(("source-invalid", where + ": " + str(error)))
            continue
        if (not isinstance(source, dict) or not finite_tree(source)
                or source.get("schema_version") != "1.1.0"
                or source.get("car_id") != car_id
                or source.get("display_name") != entry["display_name"]
                or source.get("revision") != entry["revision"]):
            errors.append(("source-identity", where + " source identity or finite values"))
            continue
        if source.get("status") != "provisional":
            errors.append(("source-status", where + " source must remain provisional"))
            continue
        garage = source.get("presentation", {}).get("garage")
        role = garage.get("role") if isinstance(garage, dict) else "starter"
        expected_role = EXPECTED_ROLES[index]
        if entry["role"] != expected_role or (isinstance(garage, dict) and role != expected_role):
            errors.append(("role", where + " launch role or source garage role mismatch"))
    actual_ids = [entry.get("car_id") for entry in document["entries"]
                  if isinstance(entry, dict)]
    if actual_ids != EXPECTED_IDS:
        code = "catalog-cohort" if len(actual_ids) != len(EXPECTED_IDS) or set(actual_ids) != set(EXPECTED_IDS) else "catalog-order"
        errors.append((code, "expected exactly twelve current IDs in declared order"))
    return errors


def load(path=ROOT / "content/cars/catalog.json", source_root=ROOT):
    text = Path(path).read_text(encoding="utf-8")
    return parse(text), validate(text, source_root)
