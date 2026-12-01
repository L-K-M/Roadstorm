#!/usr/bin/env python3
"""Validate one bounded real-renderer result line, including the failure proof."""
import json
import math
import sys


def fail(message):
    print(f"FOUR_VIEW_RESULT_INVALID {message}", file=sys.stderr)
    return 1


def main():
    if len(sys.argv) != 3:
        return fail("usage: validate_result.py CASE LOG")
    case, path = sys.argv[1:]
    try:
        with open(path, encoding="utf-8") as stream:
            lines = [line for line in stream if line.startswith("FOUR_VIEW_BUDGET_RESULT ")]
    except OSError as error:
        return fail(str(error))
    if len(lines) != 1:
        return fail(f"expected one result line, found {len(lines)}")
    try:
        result = json.loads(lines[0].split(" ", 1)[1])
    except (ValueError, IndexError) as error:
        return fail(f"invalid JSON: {error}")
    if result.get("schema") != "roadstorm.four_view_budget.result.v1":
        return fail("schema")
    if result.get("real_renderer") is not True:
        return fail("no real renderer; no measurement is accepted")
    if result.get("pass") is not True and case != "probe":
        return fail(f"lab did not pass: {result.get('diagnostic')}")
    if result.get("m3_4_acceptance") is not False or result.get("m3_5_acceptance") is not False:
        return fail("acceptance claims are forbidden")
    frames = result.get("frames", {})
    if frames.get("measured") != 120 or len(frames.get("samples_ms", [])) != 120:
        return fail("expected 120 measured frames")
    for value in frames["samples_ms"]:
        if not isinstance(value, (int, float)) or not math.isfinite(value) or value <= 0:
            return fail("nonpositive or nonfinite frame interval")
    percentiles = result.get("percentiles_ms", {})
    for key in ("p50", "p95", "p99", "max"):
        value = percentiles.get(key)
        if not isinstance(value, (int, float)) or not math.isfinite(value) or value <= 0:
            return fail(key)
    ordered = sorted(frames["samples_ms"])
    if abs(percentiles["max"] - ordered[-1]) > 1e-9:
        return fail("max does not match samples")
    layout = result.get("layout", {})
    expected_views = 1 if case == "one_view" else 4
    if layout.get("rendered_views") != expected_views or layout.get("spare_rendered") is not False:
        return fail("active view count")
    if expected_views == 4 and len(layout.get("viewports", [])) != 4:
        return fail("four panel rectangles")
    if expected_views == 4 and any(rect[2:] != [960, 540] for rect in layout["viewports"]):
        return fail("four-player panels must be 960x540")
    positions = layout.get("camera_positions", [])
    if len(positions) != expected_views or any(len(point) != 3 for point in positions):
        return fail("camera positions")
    if len({tuple(point) for point in positions}) != expected_views:
        return fail("cameras must diverge")
    samples = result.get("submissions", {}).get("per_frame", [])
    if len(samples) != 120:
        return fail("per-frame submission count")
    peak_draws = 0
    peak_triangles = 0
    for sample in samples:
        render = sample["render"]
        draws = render["draw_calls"]
        triangles = render["triangles"]
        if type(draws) is not int or type(triangles) is not int or draws < 0 or triangles < 0:
            return fail("invalid render counters")
        if draws != sum(view["draw_calls"] for view in render["per_view"]):
            return fail("draw sum")
        if triangles != sum(view["triangles"] for view in render["per_view"]):
            return fail("triangle sum")
        peak_draws = max(peak_draws, draws)
        peak_triangles = max(peak_triangles, triangles)
    submissions = result["submissions"]
    if submissions["peak_draw_calls"] != peak_draws or submissions["peak_triangles"] != peak_triangles:
        return fail("submission peaks")
    probe = result.get("failure_probe", {})
    if case == "probe":
        if probe.get("requested") is not True or probe.get("pass") is not False:
            return fail("deliberate failure was not detected")
        if result.get("provisional_budgets_pass") is not False:
            return fail("deliberate zero-ceiling failure did not propagate")
        print("FOUR_VIEW_FAILURE_PROBE_PASS deliberate failure detected")
    else:
        if probe.get("requested") is not False or probe.get("pass") is not True:
            return fail("ordinary frame check failed")
        if result.get("budgets", {}).get("committed_numeric_render_budget_exists") is not False:
            return fail("numeric budgets must be marked provisional")
        print("FOUR_VIEW_MEASUREMENT_VALID real-renderer measurement")
    print(f"FOUR_VIEW_PERCENTILES_MS {percentiles['p50']:.6f} {percentiles['p95']:.6f} {percentiles['p99']:.6f} {percentiles['max']:.6f}")
    print(f"FOUR_VIEW_PEAK_SUBMISSIONS draws={peak_draws} triangles={peak_triangles}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
