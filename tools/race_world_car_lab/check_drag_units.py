#!/usr/bin/env python3
"""Aerodynamic drag unit and top-speed gate for the catalog car recipes.

``ArcadeMotor.propose`` (src/simulation/arcade_motor.gd) adds the clamped
acceleration curve evaluated at the pre-drag speed, then removes
``drag.rolling + drag.aerodynamic * |v|^2`` (m/s^2). ``drag.aerodynamic`` is
therefore the quadratic coefficient k in 1/m, not a dimensionless drag
coefficient Cd. Two refusals follow:

* ``drag-*``: the value must satisfy the keywords that
  ``schemas/handling_config_v1_1.schema.json`` declares at
  ``properties.handling.properties.drag.properties.aerodynamic``
  (``type``, ``minimum``, ``maximum``). The bound is read from the schema,
  and a schema without a ``maximum`` there is itself refused.
* ``top-speed-*``: the motor's straight-line, full-throttle 60 Hz step must
  settle within ``TOP_SPEED_TOLERANCE`` of ``engine.top_speed_kmh``.

``--self-test`` also runs negative controls on in-memory copies. Standard
library only; the checkout is never written.
"""

from __future__ import annotations

import argparse
import copy
import json
import math
from pathlib import Path
import sys
from typing import Any

ROOT = Path(__file__).resolve().parents[2]
SCHEMA_PATH = "schemas/handling_config_v1_1.schema.json"
CATALOG_PATH = "content/cars/catalog.json"
DRAG_SCHEMA_KEYS = ("properties", "handling", "properties", "drag", "properties", "aerodynamic")
DT_S = 1.0 / 60.0
KMH_PER_M_S = 3.6
# The six-significant-figure k literals settle 0.04-0.07% below their declared
# speeds; a unit error or a doubled k misses by tens of percent.
TOP_SPEED_TOLERANCE = 0.005
SETTLE_EPSILON_M_S = 1e-9
MAX_SETTLE_TICKS = 60 * 60 * 10
RUNAWAY_SPEED_M_S = 1000.0
SELF_TEST_CAR = "car.longshot"
# The dimensionless value Longshot carried before the unit correction.
AUTHORED_CD = 0.42


class CheckerError(Exception):
    """The checker's own inputs (schema or catalog) are unusable."""


def _reject_constant(token: str) -> Any:
    raise ValueError(f"non-finite JSON constant {token}")


def load_json(path: Path) -> Any:
    return json.loads(path.read_text(encoding="utf-8"), parse_constant=_reject_constant)


def drag_keywords(schema: Any) -> dict[str, Any]:
    """The schema's keyword set for drag.aerodynamic; refuse a missing maximum."""
    node = schema
    for key in DRAG_SCHEMA_KEYS:
        if not isinstance(node, dict) or key not in node:
            raise CheckerError(f"schema has no {'.'.join(DRAG_SCHEMA_KEYS)}")
        node = node[key]
    maximum = node.get("maximum") if isinstance(node, dict) else None
    if not _is_number(maximum) or not math.isfinite(maximum) or maximum <= 0:
        raise CheckerError("schema declares no finite positive maximum for handling.drag.aerodynamic")
    return node


def _is_number(value: Any) -> bool:
    return isinstance(value, (int, float)) and not isinstance(value, bool)


def evaluate_acceleration(curve: list[tuple[float, float]], speed: float) -> float:
    """Mirror of ArcadeMotor.MotorTuning.evaluate_acceleration (clamped)."""
    if speed <= curve[0][0]:
        return curve[0][1]
    if speed >= curve[-1][0]:
        return curve[-1][1]
    for (low_speed, low_accel), (high_speed, high_accel) in zip(curve, curve[1:]):
        if low_speed <= speed <= high_speed:
            span = high_speed - low_speed
            if span <= 0:
                return high_accel
            return low_accel + (high_accel - low_accel) * (speed - low_speed) / span
    return curve[-1][1]


def derived_k(recipe: Any) -> float:
    """k = (a_top - rolling) / v_top^2 at the declared top speed."""
    handling = recipe["handling"]
    curve = [(float(p["speed_m_s"]), float(p["acceleration_m_s2"])) for p in handling["acceleration_curve"]]
    top = float(recipe["engine"]["top_speed_kmh"]) / KMH_PER_M_S
    return (evaluate_acceleration(curve, top) - float(handling["drag"]["rolling"])) / (top * top)


def settled_speed_m_s(curve: list[tuple[float, float]], rolling: float, k: float) -> float | None:
    """Straight-line full-throttle fixed point of the motor's longitudinal step.

    Returns None when the speed runs away or does not settle in the budget.
    """
    speed = 0.0
    for _ in range(MAX_SETTLE_TICKS):
        driven = speed + evaluate_acceleration(curve, speed) * DT_S
        drag = (rolling + k * driven * driven) * DT_S
        following = max(0.0, driven - drag)
        if following > RUNAWAY_SPEED_M_S:
            return None
        if abs(following - speed) < SETTLE_EPSILON_M_S:
            return following
        speed = following
    return None


def check_recipe(recipe: Any, keywords: dict[str, Any]) -> tuple[list[tuple[str, str]], dict[str, Any]]:
    """Findings as (code, message) plus a measurement record."""
    findings: list[tuple[str, str]] = []
    record: dict[str, Any] = {}
    try:
        handling = recipe["handling"]
        drag = handling["drag"]["aerodynamic"]
        rolling = handling["drag"]["rolling"]
        declared_kmh = recipe["engine"]["top_speed_kmh"]
        curve = [(float(p["speed_m_s"]), float(p["acceleration_m_s2"])) for p in handling["acceleration_curve"]]
    except (KeyError, TypeError, ValueError) as error:
        return [("recipe-shape", f"missing or malformed motor input: {error!r}")], record
    record["drag_aerodynamic"] = drag
    if not _is_number(drag) or not math.isfinite(drag):
        findings.append(("drag-type", f"handling.drag.aerodynamic must be a finite number, got {drag!r}"))
        return findings, record
    minimum = keywords.get("minimum")
    maximum = keywords["maximum"]
    if _is_number(minimum) and drag < minimum:
        findings.append(("drag-below-minimum", f"{drag!r} is below the schema minimum {minimum!r}"))
    if drag > maximum:
        findings.append(("drag-above-maximum", f"{drag!r} is above the schema maximum {maximum!r} (k in 1/m, not Cd)"))
    if not _is_number(rolling) or not _is_number(declared_kmh) or not curve:
        findings.append(("top-speed-inputs", "rolling drag, declared top speed and curve must be numbers"))
        return findings, record
    settled = settled_speed_m_s(curve, float(rolling), float(drag))
    record["declared_top_speed_kmh"] = declared_kmh
    if settled is None:
        findings.append(("top-speed-unsettled", "full-throttle speed does not settle; drag cannot balance the curve"))
        return findings, record
    settled_kmh = settled * KMH_PER_M_S
    error = settled_kmh / declared_kmh - 1.0
    record["settled_top_speed_kmh"] = round(settled_kmh, 4)
    record["relative_error"] = round(error, 6)
    if abs(error) > TOP_SPEED_TOLERANCE:
        findings.append((
            "top-speed-mismatch",
            f"motor settles at {settled_kmh:.3f} km/h, declared {declared_kmh} km/h ({error:+.2%})",
        ))
    return findings, record


def check_catalog(root: Path, keywords: dict[str, Any]) -> list[dict[str, Any]]:
    catalog = load_json(root / CATALOG_PATH)
    entries = catalog.get("entries") if isinstance(catalog, dict) else None
    if not isinstance(entries, list) or not entries:
        raise CheckerError("car catalog has no entries")
    results = []
    for entry in entries:
        source = root / str(entry["source_path"])
        recipe = load_json(source)
        findings, record = check_recipe(recipe, keywords)
        results.append({
            "car_id": entry["car_id"], "source_path": entry["source_path"], **record,
            "findings": [{"code": code, "message": message} for code, message in findings],
        })
    return results


def self_test(root: Path, schema: Any, keywords: dict[str, Any]) -> list[dict[str, Any]]:
    """Negative controls on in-memory copies; each must produce its code."""
    catalog = load_json(root / CATALOG_PATH)
    entry = next(e for e in catalog["entries"] if e["car_id"] == SELF_TEST_CAR)
    base = load_json(root / str(entry["source_path"]))
    maximum = keywords["maximum"]
    # Controls start from the k implied by the declared top speed, so they do
    # not depend on the committed literal being correct.
    k = derived_k(base)

    def mutated(value: Any) -> Any:
        recipe = copy.deepcopy(base)
        recipe["handling"]["drag"]["aerodynamic"] = value
        return recipe

    cases = [
        ("authored-cd-value", mutated(AUTHORED_CD), {"drag-above-maximum", "top-speed-mismatch"}),
        # At the bound no recipe can hold its declared speed, so both refuse.
        ("just-above-maximum", mutated(math.nextafter(maximum, math.inf)), {"drag-above-maximum", "top-speed-mismatch"}),
        ("doubled-k-within-maximum", mutated(2.0 * k), {"top-speed-mismatch"}),
        ("negative-drag", mutated(-k), {"drag-below-minimum", "top-speed-unsettled"}),
        ("string-drag", mutated(str(k)), {"drag-type"}),
        ("zero-drag-runaway", mutated(0.0), {"top-speed-unsettled"}),
    ]
    results = []
    for name, recipe, expected in cases:
        findings, record = check_recipe(recipe, keywords)
        codes = {code for code, _ in findings}
        results.append({"name": name, "expected": sorted(expected), "codes": sorted(codes),
                        "pass": codes == expected, **record})
    unbounded = copy.deepcopy(schema)
    node = unbounded
    for key in DRAG_SCHEMA_KEYS:
        node = node[key]
    node.pop("maximum", None)
    try:
        drag_keywords(unbounded)
        refused = False
    except CheckerError:
        refused = True
    results.append({"name": "schema-without-maximum", "expected": ["checker-error"],
                    "codes": ["checker-error"] if refused else [], "pass": refused})
    return results


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--root", type=Path, default=ROOT, help="project root (default: this checkout)")
    parser.add_argument("--recipe", type=Path, action="append", default=[],
                        help="check these recipe files instead of the catalog entries")
    parser.add_argument("--self-test", action="store_true", help="also run the in-memory negative controls")
    parser.add_argument("--summary-out", type=Path, help="write the JSON summary here")
    args = parser.parse_args(argv)
    root = args.root.resolve()
    try:
        schema = load_json(root / SCHEMA_PATH)
        keywords = drag_keywords(schema)
        if args.recipe:
            results = []
            for path in args.recipe:
                findings, record = check_recipe(load_json(path), keywords)
                results.append({"source_path": str(path), **record,
                                "findings": [{"code": c, "message": m} for c, m in findings]})
        else:
            results = check_catalog(root, keywords)
        controls = self_test(root, schema, keywords) if args.self_test else []
    except (OSError, ValueError, KeyError, StopIteration, CheckerError) as error:
        print(f"check_drag_units: cannot check: {error!r}", file=sys.stderr)
        return 2
    refused = [r for r in results if r["findings"]]
    failed_controls = [c for c in controls if not c["pass"]]
    summary = {
        "schema": "roadstorm.drag_unit_gate.v1",
        "pass": not refused and not failed_controls,
        "schema_drag_maximum": keywords["maximum"],
        "top_speed_tolerance": TOP_SPEED_TOLERANCE,
        "recipes": results, "negative_controls": controls,
    }
    for result in results:
        label = result.get("car_id", result["source_path"])
        if result["findings"]:
            for finding in result["findings"]:
                print(f"REFUSED {label}: {finding['code']}: {finding['message']}")
        else:
            print(f"ok {label}: k={result['drag_aerodynamic']!r} settles {result['settled_top_speed_kmh']} km/h"
                  f" (declared {result['declared_top_speed_kmh']}, {result['relative_error']:+.4%})")
    for control in controls:
        print(f"{'control-ok' if control['pass'] else 'CONTROL-FAILED'} {control['name']}: {control['codes']}")
    if args.summary_out:
        args.summary_out.write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
    print(f"DRAG_UNIT_GATE {'PASS' if summary['pass'] else 'FAIL'} recipes={len(results)}"
          f" refused={len(refused)} controls={len(controls)} control_failures={len(failed_controls)}")
    return 0 if summary["pass"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
