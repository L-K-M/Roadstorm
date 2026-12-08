#!/usr/bin/env python3
"""Standard-library source gate for the course content cohort (courses.json).

This is deliberately narrower than RoadSourceDocument: it enforces the shared
exact keys and the cohort surface allowlist before Godot parses the sources.
Canonical hashes use sorted compact JSON with a trailing newline, independent
of source whitespace/key order. No generated assets or manifests are written.
"""
import hashlib
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
LAB = Path(__file__).resolve().parent
COHORT = json.loads((LAB / "courses.json").read_text())
KEYS = {"schema", "course_id", "revision", "closed", "knots", "sections"}
KNOT_KEYS = {"anchor", "handle_in", "handle_out", "width_m", "bank_deg"}
SECTION_KEYS = {"section_id", "surface_id", "feature_tags"}


def canonical(value):
    return json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=True) + "\n"


def digest(value):
    return hashlib.sha256(canonical(value).encode("utf-8")).hexdigest()


def finite_number(value):
    # Python's json accepts NaN, Infinity and -Infinity, and every comparison
    # with NaN is false, so a band check alone would pass a NaN. bool is an
    # int subclass, but JSON true and false are not numbers.
    return type(value) in (int, float) and -sys.float_info.max <= value <= sys.float_info.max


def finite_vector(value):
    return isinstance(value, list) and len(value) == 3 and all(finite_number(v) for v in value)


def validate(doc, allow_gravel=True):
    errors = []
    if not isinstance(doc, dict) or set(doc) != KEYS:
        return ["document keys differ from roadstorm.road_source.v1"]
    if doc["schema"] != "roadstorm.road_source.v1":
        errors.append("wrong schema")
    if not isinstance(doc["course_id"], str) or not doc["course_id"].strip():
        errors.append("bad course_id")
    if not isinstance(doc["revision"], str) or not doc["revision"].strip():
        errors.append("bad revision")
    if type(doc["closed"]) is not bool:
        errors.append("bad closed flag")
    knots, sections = doc["knots"], doc["sections"]
    if not isinstance(knots, list) or len(knots) < 3:
        errors.append("closed recipe needs at least three knots")
        return errors
    if not isinstance(sections, list) or len(sections) != len(knots):
        errors.append("closed recipe needs one section per knot")
    for i, knot in enumerate(knots):
        if not isinstance(knot, dict) or set(knot) != KNOT_KEYS:
            errors.append(f"knot {i} keys")
            continue
        for key in ("anchor", "handle_in", "handle_out"):
            if not finite_vector(knot[key]):
                errors.append(f"knot {i} {key}")
        if not finite_number(knot["width_m"]):
            errors.append(f"knot {i} width_m is not a finite number")
        elif not 9 <= knot["width_m"] <= 20:
            errors.append(f"knot {i} width outside design band")
        if not finite_number(knot["bank_deg"]):
            errors.append(f"knot {i} bank_deg is not a finite number")
        elif abs(knot["bank_deg"]) > 12:
            errors.append(f"knot {i} bank outside design band")
    seen = set()
    surfaces = set(COHORT["surface_ids"] if allow_gravel else ["asphalt", "concrete"])
    for i, section in enumerate(sections):
        if not isinstance(section, dict) or set(section) != SECTION_KEYS:
            errors.append(f"section {i} keys")
            continue
        sid = section["section_id"]
        if not isinstance(sid, str) or not sid or sid in seen:
            errors.append(f"section {i} id missing/duplicate")
        seen.add(sid)
        if section["surface_id"] not in surfaces:
            errors.append(f"section {i} invalid surface_id")
        if (not isinstance(section["feature_tags"], list)
                or not all(isinstance(tag, str) and tag for tag in section["feature_tags"])):
            errors.append(f"section {i} feature_tags")
    if not isinstance(doc["closed"], bool) or not doc["closed"]:
        errors.append("nonclosed geometry in closed-loop cohort")
    return errors


def main():
    errors = []
    records = []
    for course_id in COHORT["courses"]:
        path = ROOT / "content" / "courses" / f"{course_id}.json"
        doc = json.loads(path.read_text())
        failures = validate(doc)
        if doc["course_id"] != f"course.{course_id}":
            failures.append("course_id/path mismatch")
        errors.extend(f"{course_id}: {failure}" for failure in failures)
        records.append({"course_id": course_id, "path": str(path.relative_to(ROOT)),
                        "canonical_sha256": digest(doc), "pass": not failures})
    sample = json.loads((ROOT / "content/courses/alpine_switchback.json").read_text())
    nonclosed = json.loads(json.dumps(sample))
    nonclosed["closed"] = False
    bad_surface = json.loads(json.dumps(sample))
    bad_surface["sections"][0]["surface_id"] = "moon-dust"
    # json.loads("NaN") is what the parser yields for a NaN in a course file.
    nonfinite_bank = json.loads(json.dumps(sample))
    nonfinite_bank["knots"][0]["bank_deg"] = json.loads("NaN")
    nonfinite_width = json.loads(json.dumps(sample))
    nonfinite_width["knots"][0]["width_m"] = json.loads("NaN")
    oversized_anchor = json.loads(json.dumps(sample))
    oversized_anchor["knots"][0]["anchor"][0] = 10 ** 400
    controls = [
        {"name": "nonclosed_geometry", "authoritative_gate": "python",
         "detected": any("nonclosed geometry" in failure for failure in validate(nonclosed))},
        {"name": "duplicate_stations", "authoritative_gate": "godot", "detected": None},
        {"name": "invalid_surface_id", "authoritative_gate": "python",
         "detected": any("invalid surface_id" in failure for failure in validate(bad_surface))},
        {"name": "oversized_anchor", "authoritative_gate": "python",
         "detected": "knot 0 anchor" in validate(oversized_anchor)},
        {"name": "missing_start_grid", "authoritative_gate": "godot", "detected": None},
        {"name": "nonfinite_bank_deg", "authoritative_gate": "python",
         "detected": any("bank_deg is not a finite number" in failure for failure in validate(nonfinite_bank))},
        {"name": "nonfinite_width_m", "authoritative_gate": "python",
         "detected": any("width_m is not a finite number" in failure for failure in validate(nonfinite_width))},
    ]
    errors.extend(f"negative control {c['name']} not detected" for c in controls
                  if c["detected"] is False)
    summary = {"schema": "roadstorm.course_content_lab.source.v1", "pass": not errors,
               "courses": records, "errors": errors, "control_routing": controls}
    print(json.dumps(summary, sort_keys=True, separators=(",", ":")))
    return 0 if not errors else 1


if __name__ == "__main__":
    sys.exit(main())
