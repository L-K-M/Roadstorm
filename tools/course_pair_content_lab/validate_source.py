#!/usr/bin/env python3
"""Standard-library source and layout gate for the Emerald/Metro course pair.

This supplements, rather than duplicates, RoadSourceDocument. It enforces the
pair's design lengths, distinct topologies, widths, banks, surfaces, feature
metadata and a bounded dense-sampling layout screen. Godot remains the
authoritative parser/transport/bake/progress/clearance implementation.
"""
import copy
import hashlib
import json
import math
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
LAB = Path(__file__).resolve().parent
COHORT = json.loads((LAB / "courses.json").read_text())
KEYS = {"schema", "course_id", "revision", "closed", "knots", "sections"}
KNOT_KEYS = {"anchor", "handle_in", "handle_out", "width_m", "bank_deg"}
SECTION_KEYS = {"section_id", "surface_id", "feature_tags"}
TARGETS = {"emerald_rally": (3400.0, 3600.0), "metro_sunset": (3700.0, 3900.0)}
EXISTING = ["riviera_run", "alpine_switchback", "canyon_voltage", "stormpeak_finale"]


def canonical(value):
    return json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=True) + "\n"


def digest(value):
    return hashlib.sha256(canonical(value).encode()).hexdigest()


def finite_number(value):
    return type(value) in (int, float) and math.isfinite(value)


def finite_vector(value):
    return isinstance(value, list) and len(value) == 3 and all(finite_number(v) for v in value)


def add(a, b):
    return tuple(x + y for x, y in zip(a, b))


def sub(a, b):
    return tuple(x - y for x, y in zip(a, b))


def mul(a, k):
    return tuple(x * k for x in a)


def dot(a, b):
    return sum(x * y for x, y in zip(a, b))


def cubic(p0, p1, p2, p3, t):
    u = 1.0 - t
    return tuple(u ** 3 * a + 3 * u * u * t * b + 3 * u * t * t * c + t ** 3 * d
                 for a, b, c, d in zip(p0, p1, p2, p3))


def derivative(p0, p1, p2, p3, t):
    u = 1.0 - t
    return tuple(3 * u * u * (b - a) + 6 * u * t * (c - b) + 3 * t * t * (d - c)
                 for a, b, c, d in zip(p0, p1, p2, p3))


def sample_course(doc, per_span=160):
    points, spans = [], []
    for i, section in enumerate(doc["sections"]):
        a, b = doc["knots"][i], doc["knots"][(i + 1) % len(doc["knots"])]
        control = (a["anchor"], a["handle_out"], b["handle_in"], b["anchor"])
        start = len(points) - 1 if points else 0
        for step in range(per_span):
            points.append(cubic(*control, step / per_span))
            spans.append(i)
    points.append(doc["knots"][0]["anchor"])
    spans.append(len(doc["sections"]) - 1)
    lengths = [0.0]
    grades = []
    for i in range(1, len(points)):
        delta = sub(points[i], points[i - 1])
        distance = math.sqrt(dot(delta, delta))
        if distance <= 1e-9:
            raise ValueError("degenerate dense sample")
        lengths.append(lengths[-1] + distance)
        grades.append(abs(delta[1]) / distance)
    # Dense curvature screen on each cubic using sampled first/second derivatives.
    radii = []
    for i, section in enumerate(doc["sections"]):
        a = doc["knots"][i]
        b = doc["knots"][(i + 1) % len(doc["knots"])]
        control = (a["anchor"], a["handle_out"], b["handle_in"], b["anchor"])
        for step in range(1, per_span):
            t = step / per_span
            first = derivative(*control, t)
            h = 1e-4
            second = mul(sub(derivative(*control, min(1.0, t + h)),
                             derivative(*control, max(0.0, t - h))), 1.0 / (min(1.0, t + h) - max(0.0, t - h)))
            cross = (first[1] * second[2] - first[2] * second[1],
                     first[2] * second[0] - first[0] * second[2],
                     first[0] * second[1] - first[1] * second[0])
            denominator = dot(first, first) ** 1.5
            curvature = math.sqrt(dot(cross, cross))
            if curvature > 1e-12:
                radii.append(denominator / curvature)
    return points, spans, lengths, grades, radii


def point_segment_distance(point, a, b):
    ab = sub(b, a)
    denominator = dot(ab, ab)
    t = max(0.0, min(1.0, dot(sub(point, a), ab) / denominator))
    closest = add(a, mul(ab, t))
    return math.sqrt(dot(sub(point, closest), sub(point, closest)))


def nonlocal_separation(points, lengths):
    # Skip the adjacent 30 m of route on both sides. This is a screen for a
    # second road ribbon crossing the first, not a proof of legal intersections.
    minimum = float("inf")
    pair = None
    for i in range(0, len(points) - 1, 2):
        for j in range(i + 62, len(points) - 1, 2):
            circular_gap = min(abs(lengths[j] - lengths[i]), lengths[-1] - abs(lengths[j] - lengths[i]))
            if circular_gap < 40.0:
                continue
            distance = min(point_segment_distance(points[i], points[j], points[j + 1]),
                           point_segment_distance(points[i + 1], points[j], points[j + 1]),
                           point_segment_distance(points[j], points[i], points[i + 1]),
                           point_segment_distance(points[j + 1], points[i], points[i + 1]))
            if distance < minimum:
                minimum, pair = distance, [i, j]
    return minimum, pair


def topology_signature(doc):
    anchors = [tuple(k["anchor"][:2]) for k in doc["knots"]]
    centre = tuple(sum(p[axis] for p in anchors) / len(anchors) for axis in range(2))
    centered = [sub(p, centre) for p in anchors]
    scale = math.sqrt(sum(dot(p, p) for p in centered) / len(centered))
    normalized = [tuple(round(v / scale, 6) for v in p) for p in centered]
    candidates = []
    for direction in (1, -1):
        ordered = normalized if direction == 1 else list(reversed(normalized))
        for shift in range(len(ordered)):
            candidates.append(tuple(v for p in ordered[shift:] + ordered[:shift] for v in p))
    signature = min(candidates)
    return hashlib.sha256(repr(signature).encode()).hexdigest(), signature


def validate(doc):
    errors = []
    if not isinstance(doc, dict) or set(doc) != KEYS:
        return ["document keys differ from roadstorm.road_source.v1"], {}
    if doc["schema"] != "roadstorm.road_source.v1":
        errors.append("wrong schema")
    if not isinstance(doc["course_id"], str) or not doc["course_id"].strip():
        errors.append("bad course_id")
    if not isinstance(doc["revision"], str) or not doc["revision"].strip():
        errors.append("bad revision")
    if doc["closed"] is not True:
        errors.append("nonclosed geometry in closed-loop cohort")
    knots, sections = doc["knots"], doc["sections"]
    if not isinstance(knots, list) or len(knots) not in (15, 19):
        errors.append("pair topology needs the authored 15- or 19-knot loop")
        return errors, {}
    if not isinstance(sections, list) or len(sections) != len(knots):
        errors.append("closed recipe needs one section per knot")
        return errors, {}
    for i, knot in enumerate(knots):
        if not isinstance(knot, dict) or set(knot) != KNOT_KEYS:
            errors.append(f"knot {i} keys")
            continue
        for key in ("anchor", "handle_in", "handle_out"):
            if not finite_vector(knot[key]):
                errors.append(f"knot {i} {key}")
            elif key != "anchor" and knot[key] == knot["anchor"]:
                errors.append(f"knot {i} {key} coincides with anchor")
        if not finite_number(knot["width_m"]) or not 9 <= knot["width_m"] <= 20:
            errors.append(f"knot {i} width outside 9-20 m")
        if not finite_number(knot["bank_deg"]) or abs(knot["bank_deg"]) > 12:
            errors.append(f"knot {i} bank outside +/-12 degrees")
    seen, all_tags = set(), set()
    for i, section in enumerate(sections):
        if not isinstance(section, dict) or set(section) != SECTION_KEYS:
            errors.append(f"section {i} keys")
            continue
        sid = section["section_id"]
        if not isinstance(sid, str) or not sid or sid in seen:
            errors.append(f"section {i} id missing/duplicate")
        seen.add(sid)
        if section["surface_id"] not in COHORT["surface_ids"]:
            errors.append(f"section {i} invalid surface_id")
        tags = section["feature_tags"]
        if not isinstance(tags, list) or not all(isinstance(tag, str) and tag for tag in tags):
            errors.append(f"section {i} feature_tags")
        else:
            if len(tags) != len(set(tags)):
                errors.append(f"section {i} duplicate feature tag")
            all_tags.update(tags)
    start, finish = sections[0], sections[-1]
    for label, section, gate in (("start", start, "gate_start"), ("finish", finish, "gate_finish")):
        if "start_grid" not in section["feature_tags"] or gate not in section["feature_tags"]:
            errors.append(f"{label} grid/gate metadata missing")
        if "exclude_scenery_from_grid" not in section["feature_tags"]:
            errors.append(f"{label} scenery exclusion missing")
    if knots[0]["width_m"] != knots[-1]["width_m"] or knots[0]["bank_deg"] != knots[-1]["bank_deg"]:
        errors.append("seam width/bank mismatch")
    if start["surface_id"] != finish["surface_id"]:
        errors.append("seam surface mismatch")
    if errors:
        return errors, {}
    try:
        points, spans, lengths, grades, radii = sample_course(doc)
    except ValueError as error:
        return [str(error)], {}
    length = lengths[-1]
    course_id = doc["course_id"].removeprefix("course.")
    low, high = TARGETS[course_id]
    if not low <= length <= high:
        errors.append(f"length {length:.3f} outside {low:.0f}-{high:.0f} m")
    max_grade = max(grades)
    if max_grade > 0.120001:
        errors.append(f"dense grade {max_grade:.4f} exceeds 12 percent")
    min_radius = min(radii)
    if min_radius < 27.999:
        errors.append(f"dense curvature radius {min_radius:.3f} below 28 m")
    separation, pair = nonlocal_separation(points, lengths)
    if separation < 12.0:
        errors.append(f"nonlocal road ribbons closer than 12 m: {separation:.3f} at {pair}")
    topology, signature = topology_signature(doc)
    return errors, {"length_m": length, "max_grade": max_grade, "min_radius_m": min_radius,
                    "nonlocal_separation_m": separation, "nonlocal_sample_pair": pair,
                    "topology_sha256": topology, "topology_signature": signature,
                    "width_range_m": [min(k["width_m"] for k in knots), max(k["width_m"] for k in knots)],
                    "surface_ids": sorted(set(s["surface_id"] for s in sections)),
                    "feature_tags": sorted(all_tags)}


def main():
    errors, records, signatures = [], [], {}
    for course_id in COHORT["courses"]:
        path = ROOT / "content/courses" / f"{course_id}.json"
        doc = json.loads(path.read_text())
        failures, metrics = validate(doc)
        if doc.get("course_id") != "course." + course_id:
            failures.append("course_id/path mismatch")
        if metrics:
            signatures[course_id] = metrics["topology_sha256"]
            for other in EXISTING:
                existing = json.loads((ROOT / "content/courses" / f"{other}.json").read_text())
                existing_hash, _ = topology_signature(existing)
                if existing_hash == metrics["topology_sha256"]:
                    failures.append("topology duplicates " + other)
            record = {"course_id": course_id, "path": str(path.relative_to(ROOT)),
                      "file_sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
                      "canonical_sha256": digest(doc), "pass": not failures,
                      "knot_count": len(doc["knots"]), "section_count": len(doc["sections"]),
                      **metrics}
            records.append(record)
        errors.extend(f"{course_id}: {failure}" for failure in failures)
    if len(set(signatures.values())) != len(signatures):
        errors.append("Emerald and Metro topology signatures are not distinct")
    sample = json.loads((ROOT / "content/courses/emerald_rally.json").read_text())
    nonclosed = copy.deepcopy(sample)
    nonclosed["closed"] = False
    bad_surface = copy.deepcopy(sample)
    bad_surface["sections"][3]["surface_id"] = "moon-dust"
    controls = [
        {"name": "nonclosed_geometry", "authoritative_gate": "python",
         "detected": any("nonclosed geometry" in e for e in validate(nonclosed)[0])},
        {"name": "duplicate_stations", "authoritative_gate": "godot", "detected": None},
        {"name": "invalid_surface_id", "authoritative_gate": "python",
         "detected": any("invalid surface_id" in e for e in validate(bad_surface)[0])},
        {"name": "missing_start_grid", "authoritative_gate": "godot", "detected": None},
    ]
    errors.extend(f"negative control {c['name']} not detected" for c in controls if c["detected"] is False)
    summary = {"schema": "roadstorm.course_pair_content_lab.source.v1", "pass": not errors,
               "courses": records, "errors": errors, "control_routing": controls,
               "layout_policy": {"length_bands_m": TARGETS, "max_abs_grade": 0.12,
                                 "min_dense_radius_m": 28.0, "min_nonlocal_separation_m": 12.0}}
    print(json.dumps(summary, sort_keys=True, separators=(",", ":")))
    return 0 if not errors else 1


if __name__ == "__main__":
    sys.exit(main())
