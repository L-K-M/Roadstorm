"""Cross-check an economy simulation report and render its pacing tables.

Usage (standard library only):

    python3 -I tools/economy_pacing_lab/check_report.py REPORT.json [--tables OUT.md]

Every payout, expectation and per-lap figure in the report is recomputed with
the independent Fraction-based oracle in tools/reward_rules_lab/reward_oracle.py.
Reference durations are recomputed from the committed content files, and every
duration source must name the SHA-256 of the course file as it is on disk now
and the engine pinned in TimeAttackMedalCatalog.ENGINE_REVISION.
The production reference and safety cap are recomputed from GAME_DESIGN's
max(600 s, 3 x reference) with the allowance read from EventConfig. The
script exits 1 on any disagreement or stale source and prints
`ECONOMY_REPORT_CHECK {json}`.
"""
import argparse
import hashlib
import importlib.util
import json
import math
import pathlib
import re
import sys
from fractions import Fraction

ROOT = pathlib.Path(__file__).resolve().parents[2]
ORACLE_PATH = ROOT / "tools" / "reward_rules_lab" / "reward_oracle.py"
MEDALS_PATH = ROOT / "content" / "progression" / "time_attack_medals.json"
RUSH_PATH = ROOT / "content" / "progression" / "arcade_rush_references.json"
COURSE_CATALOG_PATH = ROOT / "content" / "courses" / "catalog.json"
EVENT_CONFIG_PATH = ROOT / "src" / "modes" / "event_config.gd"
RACE_STATE_PATH = ROOT / "src" / "race" / "race_state.gd"
MEDAL_CATALOG_PATH = ROOT / "src" / "modes" / "time_attack_medal_catalog.gd"
REFERENCE_CAR = "car.balanced_starter"
COURSE_ORDER = [
    "course.riviera_run", "course.emerald_rally", "course.alpine_switchback",
    "course.canyon_voltage", "course.metro_sunset", "course.stormpeak_finale",
]
SHORT = {
    "course.riviera_run": "Riviera", "course.emerald_rally": "Emerald",
    "course.alpine_switchback": "Alpine", "course.canyon_voltage": "Canyon",
    "course.metro_sunset": "Metro", "course.stormpeak_finale": "Stormpeak",
}
CAR_NAMES = {
    "car.trailbox": "Trailbox", "car.longshot": "Longshot", "car.meridian": "Meridian",
    "car.rook": "Rook", "car.sandhammer": "Sandhammer", "car.prism": "Prism",
    "car.vortex": "Vortex", "car.arrowhead": "Arrowhead", "car.thunderbrick": "Thunderbrick",
}


def load_oracle():
    # Loading the oracle by path must not write bytecode into the source tree.
    sys.dont_write_bytecode = True
    spec = importlib.util.spec_from_file_location("reward_oracle", ORACLE_PATH)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    module.self_check()
    return module


class Checker:
    def __init__(self):
        self.checks = 0
        self.failures = []

    def check(self, condition, message):
        self.checks += 1
        if not condition:
            self.failures.append(message)


def oracle_credits(oracle, mode, place, laps, style):
    ok, code, credits = oracle.race_credits(mode, oracle.FINISHED, place, laps, float(style * 10))
    assert ok and code == "paid", (mode, place, laps, style, code)
    return credits


def check_payouts(report, oracle, checker):
    for laps, by_style in report["payout_table"].items():
        for style, row in by_style.items():
            for index, credits in enumerate(row):
                expected = oracle_credits(oracle, oracle.QUICK_RACE_SOLO, index + 1, int(laps), int(style))
                checker.check(credits == expected, f"payout laps={laps} style={style} place={index + 1}: {credits} != {expected}")
    for name, credits in report["non_reward_modes"].items():
        if name in ("QUICK_RACE_SOLO", "CAREER_SOLO"):
            continue
        checker.check(credits == 0, f"non-reward {name} paid {credits}")


def check_expectations(report, oracle, checker):
    for row in report["expectations"]:
        weights = report["distributions"][row["distribution"]]
        total = sum(weights)
        mean = Fraction(sum(w * oracle_credits(oracle, oracle.QUICK_RACE_SOLO, i + 1, row["laps"], row["style"])
                            for i, w in enumerate(weights)), total)
        checker.check(Fraction(row["numerator"], row["denominator"]) == mean,
                      f"expectation {row['distribution']}/{row['style']}/{row['laps']}")
        # The tables render `mean`, so it must be the same exact value.
        checker.check(abs(row["mean"] - float(mean)) < 1e-9,
                      f"expectation {row['distribution']}/{row['style']}/{row['laps']} mean {row['mean']} != {float(mean)}")
        for key, cost in (("first_upgrade", 800), ("design_full_car", 7200),
                          ("current_full_car", report["prices"]["purchasable_per_car"]["cost"]),
                          ("design_full_garage", 12 * 7200)):
            whole = math.ceil(Fraction(cost) / mean)
            checker.check(row[key]["whole"] == whole, f"{key} {row['distribution']}/{row['style']}/{row['laps']}: {row[key]['whole']} != {whole}")
    reference = next(r for r in report["expectations"]
                     if r["distribution"] == "uniform" and r["style"] == 50 and r["laps"] == 3)
    checker.check(Fraction(reference["numerator"], reference["denominator"]) == 975, "uniform/50 reference is 975")


def check_per_lap(report, oracle, checker):
    for laps in ("1", "5"):
        worst = max(
            Fraction(oracle_credits(oracle, oracle.QUICK_RACE_SOLO, place, int(laps), style), int(laps))
            - Fraction(oracle_credits(oracle, oracle.QUICK_RACE_SOLO, place, 3, style), 3)
            for place in range(1, 9) for style in range(0, 101))
        checker.check(abs(float(worst) - report["per_lap"][laps]["excess"]) < 1e-9,
                      f"per-lap worst excess for {laps} laps: {report['per_lap'][laps]['excess']} != {float(worst)}")


def gd_float_constant(path, name):
    match = re.search(rf"^const {name} := ([0-9.]+)$", path.read_text(), re.MULTILINE)
    if match is None:
        raise SystemExit(f"{path}: constant {name} not found")
    return float(match.group(1))


def gd_string_constant(path, name):
    match = re.search(rf'^const {name} := "([^"]*)"$', path.read_text(), re.MULTILINE)
    if match is None:
        raise SystemExit(f"{path}: constant {name} not found")
    return match.group(1)


def course_files():
    """Current course id -> (SHA-256 of the file on disk, catalog revision, catalog SHA-256)."""
    catalog = json.loads(COURSE_CATALOG_PATH.read_text())
    out = {}
    for entry in catalog["entries"]:
        path = ROOT / entry["source_path"].removeprefix("res://")
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        out[entry["course_id"]] = (digest, entry["revision"], entry["file_sha256"])
    return out


def content_durations():
    medals = json.loads(MEDALS_PATH.read_text())
    rush = json.loads(RUSH_PATH.read_text())
    files = course_files()
    engine = gd_string_constant(MEDAL_CATALOG_PATH, "ENGINE_REVISION")
    out = {}
    for entry in medals["entries"]:
        course = entry["course_id"]
        rush_entry = rush["entries"].get(f"{course}/{REFERENCE_CAR}", {})
        standing = sum(rush_entry.get("sector_us", [])) / 1e6
        digest, revision, catalog_sha = files.get(course, ("", "", ""))
        stale = []
        if not digest:
            stale.append("not in the course catalog")
        if catalog_sha != digest:
            stale.append(f"catalog SHA-256 {catalog_sha[:12]} is not the file's {digest[:12]}")
        if entry.get("course_source_sha256") != digest or entry.get("course_revision") != revision:
            stale.append(f"Time Attack median names {entry.get('course_source_sha256', '')[:12]}@{entry.get('course_revision')}, "
                         f"file is {digest[:12]}@{revision}")
        if rush_entry.get("course_sha256") != digest:
            stale.append(f"Arcade Rush standing lap names {rush_entry.get('course_sha256', '')[:12]}, file is {digest[:12]}")
        if medals.get("engine_revision") != engine:
            stale.append(f"Time Attack medians name engine {medals.get('engine_revision')}, pinned is {engine}")
        if rush_entry.get("engine_revision") != engine:
            stale.append(f"Arcade Rush standing lap names engine {rush_entry.get('engine_revision')}, pinned is {engine}")
        out[course] = {"flying": entry["flying_lap_median_us"] / 1e6, "standing": standing,
                       "medal_revision": entry.get("source_revision", medals["source_revision"]),
                       "rush_revision": rush["source_revision"], "course_sha256": digest, "stale": stale}
    for course in files:
        if course not in out:
            out[course] = {"stale": ["no Time Attack median"]}
    return out


def check_durations(report, checker):
    content = content_durations()
    allowance = gd_float_constant(EVENT_CONFIG_PATH, "STANDING_START_ALLOWANCE_SECONDS")
    floor = gd_float_constant(RACE_STATE_PATH, "DEFAULT_SAFETY_CAP_SECONDS")
    checker.check(report.get("standing_start_allowance_s") == allowance,
                  f"report allowance {report.get('standing_start_allowance_s')} != EventConfig {allowance}")
    checker.check(set(report["durations"]) == set(content), "report covers exactly the catalog courses")
    for course in COURSE_ORDER:
        checker.check(not content.get(course, {"stale": ["missing"]})["stale"],
                      f"{course} duration source is stale: {content.get(course, {}).get('stale')}")
    for course, data in report["durations"].items():
        if course not in content or "flying" not in content[course]:
            continue
        source = data["source"]
        checker.check(source["current"] and source["course_sha256"] == content[course]["course_sha256"],
                      f"{course}: report built from course {source['course_sha256'][:12]}, file is {content[course]['course_sha256'][:12]}")
        checker.check(abs(source["flying_s"] - content[course]["flying"]) < 1e-6, f"{course} flying lap")
        checker.check(abs(source["standing_s"] - content[course]["standing"]) < 1e-6, f"{course} standing lap")
        for laps, row in data["laps"].items():
            expected = content[course]["standing"] + (int(laps) - 1) * content[course]["flying"]
            checker.check(abs(row["reference_race_s"] - expected) < 1e-6, f"{course} {laps}-lap reference")
            production = int(laps) * content[course]["flying"] + allowance
            cap = max(floor, 3.0 * production)
            checker.check(abs(row["production_reference_s"] - production) < 1e-6,
                          f"{course} {laps}-lap production reference {row['production_reference_s']} != {production}")
            checker.check(abs(row["safety_cap_s"] - cap) < 1e-6, f"{course} {laps}-lap safety cap {row['safety_cap_s']} != {cap}")
            for band, pace in row["paces"].items():
                checker.check(pace["within_safety_cap"] == (pace["race_s"] < cap), f"{course} {laps}-lap {band} cap verdict")
    return content


# ---------------------------------------------------------------------------
# Tables
# ---------------------------------------------------------------------------

def fmt(value, digits=1):
    if value is None:
        return "n/a"
    if isinstance(value, float) and value < 0:
        return "not reached"
    return f"{value:.{digits}f}" if isinstance(value, float) else str(value)


def stat_cell(stats, digits=0, scale=1.0):
    if "median" not in stats:
        return f"not reached ({stats['missing']}/{stats['n']})"
    median = stats["median"] * scale
    lo = stats["p10"] * scale
    hi = stats["p90"] * scale
    text = f"{median:.{digits}f} ({lo:.{digits}f}-{hi:.{digits}f})" if stats["n"] > 1 else f"{median:.{digits}f}"
    if stats["missing"]:
        text += f", {stats['missing']}/{stats['n']} not reached"
    return text


def render(report, content):
    out = []
    pace = report["pace_factors"]
    out.append("### Payout per finish (RewardRules, solo Quick Race; Career equals the 3-lap row)\n")
    out.append("| Laps | Style | 1st | 2nd | 3rd | 4th | 5th-8th |")
    out.append("| ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
    for laps in ("1", "3", "5"):
        for style in ("0", "50", "100"):
            row = report["payout_table"][laps][style]
            out.append(f"| {laps} | {style} | {row[0]} | {row[1]} | {row[2]} | {row[3]} | {row[4]} |")
    out.append("")
    out.append("### Expected finishes to afford (exact expectation, three laps)\n")
    purchasable = report["prices"]["purchasable_per_car"]["cost"]
    out.append(f"| Distribution | Style | Mean credits | First upgrade (800) | Purchasable car today ({purchasable:,}) | Design full car (7,200) | Design full garage (86,400) |")
    out.append("| --- | ---: | ---: | ---: | ---: | ---: | ---: |")
    for row in report["expectations"]:
        if row["laps"] != 3:
            continue
        out.append(f"| {row['distribution']} | {row['style']} | {row['mean']:.1f} | {row['first_upgrade']['whole']} | "
                   f"{row['current_full_car']['whole']} ({row['current_full_car']['ratio']:.2f}) | "
                   f"{row['design_full_car']['whole']} ({row['design_full_car']['ratio']:.2f}) | "
                   f"{row['design_full_garage']['whole']} |")
    out.append("")
    out.append("### Lap-count scaling (uniform places, 50 style)\n")
    out.append("| Laps | Mean credits | Credits per lap | Finishes for first upgrade | Finishes for design full car |")
    out.append("| ---: | ---: | ---: | ---: | ---: |")
    for row in report["expectations"]:
        if row["distribution"] == "uniform" and row["style"] == 50:
            out.append(f"| {row['laps']} | {row['mean']:.2f} | {row['mean'] / row['laps']:.2f} | "
                       f"{row['first_upgrade']['whole']} | {row['design_full_car']['whole']} |")
    out.append("")
    per_lap = report["per_lap"]
    out.append(f"Largest per-lap advantage over three laps from the single rounding: one lap "
               f"{per_lap['1']['excess']:.3f} credits/lap (place {per_lap['1']['place']}, style {per_lap['1']['style']}), "
               f"five laps {per_lap['5']['excess']:.3f} credits/lap.\n")
    out.append("### Quick Race grind milestones (finishes; median, 10th-90th percentile over seeded runs)\n")
    out.append(f"| Distribution | Style | Laps | Policy | Runs | First upgrade | Purchasable car ({purchasable:,}) | Design full car (credits >= 7,200) | Purchasable starters | Design three starters (21,600) |")
    out.append("| --- | ---: | ---: | --- | ---: | --- | --- | --- | --- | --- |")
    for row in report["quick_race"]:
        m = row["milestones"]
        starters = stat_cell(m["current_full_starters"]) if row["policy"] == "spread" else "n/a"
        out.append(f"| {row['distribution']} | {row['style']} | {row['laps']} | {row['policy']} | {row['runs']} | "
                   f"{stat_cell(m['first_upgrade'])} | {stat_cell(m['current_full_car'])} | {stat_cell(m['design_full_car'])} | "
                   f"{starters} | {stat_cell(m['design_full_starters'])} |")
    out.append("")
    out.append("### Reference race durations (derived from measured scripted Comet laps)\n")
    out.append("| Course | Course SHA-256 | Standing lap s | Flying lap s | 1 lap s | 3 laps s | 5 laps s | Sources current |")
    out.append("| --- | --- | ---: | ---: | ---: | ---: | ---: | --- |")
    for course in COURSE_ORDER:
        data = report["durations"][course]
        src = data["source"]
        out.append(f"| {SHORT[course]} | `{src['course_sha256'][:12]}` | {src['standing_s']:.1f} | {src['flying_s']:.1f} | "
                   f"{data['laps']['1']['reference_race_s']:.1f} | {data['laps']['3']['reference_race_s']:.1f} | "
                   f"{data['laps']['5']['reference_race_s']:.1f} | {'yes' if src['current'] else 'no'} |")
    out.append("")
    out.append("### Safety cap check (production reference and cap from EventConfig.apply_reference_duration)\n")
    out.append(f"Production reference = laps x flying lap + {report['standing_start_allowance_s']:.1f} s standing-start allowance; "
               "cap = max(600 s, 3 x production reference). Human race time = pace factor x the measured standing-start race. "
               "`DNF` would mean that pace cannot finish before the cap.\n")
    out.append("| Course | Laps | Measured race s | Production reference s | Cap s | " + " | ".join(f"{b} x{pace[b]:.2f}" for b in ("reference", "gold", "silver", "bronze")) + " |")
    out.append("| --- | ---: | ---: | ---: | ---: | --- | --- | --- | --- |")
    for course in COURSE_ORDER:
        for laps in ("1", "3", "5"):
            data = report["durations"][course]["laps"][laps]
            cells = []
            for band in ("reference", "gold", "silver", "bronze"):
                p = data["paces"][band]
                cells.append(f"{p['race_s']:.0f}" + ("" if p["within_safety_cap"] else " DNF"))
            out.append(f"| {SHORT[course]} | {laps} | {data['reference_race_s']:.0f} | {data['production_reference_s']:.1f} | "
                       f"{data['safety_cap_s']:.0f} | " + " | ".join(cells) + " |")
    out.append("")
    out.append("### Standard Finish window (45 s after the first finisher) as a share of a reference-pace winner's race\n")
    out.append("| Course | 1 lap | 3 laps | 5 laps |")
    out.append("| --- | ---: | ---: | ---: |")
    for course in COURSE_ORDER:
        laps = report["durations"][course]["laps"]
        out.append(f"| {SHORT[course]} | " + " | ".join(f"{100 * laps[l]['standard_window_ratio']:.1f}%" for l in ("1", "3", "5")) + " |")
    out.append("")
    out.append(f"### Estimated credits per minute (uniform places, 50 style; {report['overhead_seconds']:.0f} s overhead per event)\n")
    out.append("| Course | Laps | " + " | ".join(("reference", "gold", "silver", "bronze")) + " | Racing only, silver |")
    out.append("| --- | ---: | ---: | ---: | ---: | ---: | ---: |")
    index = {(r["distribution"], r["laps"], r["course"], r["pace"]): r for r in report["credits_per_minute"]}
    for course in COURSE_ORDER:
        for laps in (1, 3, 5):
            cells = [f"{index[('uniform', laps, course, b)]['with_overhead']:.0f}" for b in ("reference", "gold", "silver", "bronze")]
            out.append(f"| {SHORT[course]} | {laps} | " + " | ".join(cells)
                       + f" | {index[('uniform', laps, course, 'silver')]['racing_only']:.0f} |")
    out.append("")
    out.append("### Estimated credits per minute by place distribution (three laps, silver pace, 50 style, with overhead)\n")
    out.append("| Course | Beginner | Uniform | Intermediate |")
    out.append("| --- | ---: | ---: | ---: |")
    for course in COURSE_ORDER:
        out.append(f"| {SHORT[course]} | " + " | ".join(
            f"{index[(d, 3, course, 'silver')]['with_overhead']:.0f}" for d in ("beginner", "uniform", "intermediate")) + " |")
    out.append("")
    out.append("### Per-attempt cup odds (CupStandings; AI in a uniformly random order each round)\n")
    out.append("| Distribution | Two-round regional cup podium | Regional victory | Six-round Storm Tour podium | Storm Tour victory |")
    out.append("| --- | ---: | ---: | ---: | ---: |")
    odds = {(r["distribution"], r["cup"]): r for r in report["cup_odds"]}
    for name in report["distributions"]:
        c = odds[(name, "cup.coastal")]
        t = odds[(name, "cup.storm_tour")]
        out.append(f"| {name} | {100 * c['podium']:.1f}% | {100 * c['victory']:.1f}% | {100 * t['podium']:.1f}% | {100 * t['victory']:.1f}% |")
    out.append("")
    out.append("### Career from a fresh profile (style 50, focus policy; events, then estimated minutes at silver pace)\n")
    car_keys = ["unlock:" + c for c in CAR_NAMES]
    out.append("| Distribution | Runs | Collections completed | First cup | " + " | ".join(CAR_NAMES.values()) + " | Full collection |")
    out.append("| --- | ---: | ---: | --- | " + " | ".join("---" for _ in CAR_NAMES) + " | --- |")
    for row in report["career"]:
        if row["policy"] != "focus":
            continue
        marks = row["marks"]
        cells = [stat_cell(marks["first_cup:events"])] + [stat_cell(marks[k + ":events"]) for k in car_keys] + [stat_cell(marks["full_collection:events"])]
        out.append(f"| {row['distribution']} | {row['runs']} | {row['complete_runs']} | " + " | ".join(cells) + " |")
    out.append("")
    out.append("| Distribution | First cup min | First upgrade min | Purchasable favourite min | Full collection min (reference / silver / bronze) |")
    out.append("| --- | --- | --- | --- | --- |")
    for row in report["career"]:
        if row["policy"] != "focus":
            continue
        m = row["marks"]
        full = " / ".join(stat_cell(m[f"full_collection:minutes:{b}"]) for b in ("reference", "silver", "bronze"))
        out.append(f"| {row['distribution']} | {stat_cell(m['first_cup:minutes:silver'], 1)} | {stat_cell(m['first_upgrade:minutes:silver'], 1)} | "
                   f"{stat_cell(m['favourite_current_full:minutes:silver'], 1)} | {full} |")
    out.append("")
    out.append("### Career playable in this build (cups CareerLaunch can launch; focus policy, 50 style)\n")
    out.append("| Distribution | Runs | Excluded cups | Cars reachable | Completed | Events | Minutes (reference / silver / bronze) |")
    out.append("| --- | ---: | --- | ---: | ---: | --- | --- |")
    for row in report.get("career_playable", []):
        m = row["marks"]
        minutes = " / ".join(stat_cell(m[f"playable_collection:minutes:{b}"]) for b in ("reference", "silver", "bronze"))
        excluded = ", ".join(f"{k}: {v}" for k, v in row["excluded_cups"].items()) or "none"
        out.append(f"| {row['distribution']} | {row['runs']} | {excluded} | {row['max_owned']} | {row['complete_runs']} | "
                   f"{stat_cell(m['playable_collection:events'])} | {minutes} |")
    out.append("")
    out.append("| Distribution | Policy | Runs | First upgrade (events) | Purchasable favourite (events) | Launch blocked | Rules-level cups |")
    out.append("| --- | --- | ---: | --- | --- | --- | --- |")
    for row in report["career"]:
        m = row["marks"]
        out.append(f"| {row['distribution']} | {row['policy']} | {row['runs']} | {stat_cell(m['first_upgrade:events'])} | "
                   f"{stat_cell(m['favourite_current_full:events'])} | {', '.join(f'{k}: {v}' for k, v in row['launch_blocked'].items()) or 'none'} | "
                   f"{', '.join(f'{k}: {v}' for k, v in row['rules_level_cups'].items()) or 'none'} |")
    out.append("")
    return "\n".join(out)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("report")
    parser.add_argument("--tables")
    args = parser.parse_args()
    report = json.loads(pathlib.Path(args.report).read_text())
    oracle = load_oracle()
    checker = Checker()
    checker.check(not report.get("failures"), f"report recorded failures: {report.get('failures')}")
    check_payouts(report, oracle, checker)
    check_expectations(report, oracle, checker)
    check_per_lap(report, oracle, checker)
    content = check_durations(report, checker)
    if args.tables:
        pathlib.Path(args.tables).write_text(render(report, content) + "\n")
    passed = not checker.failures
    print("ECONOMY_REPORT_CHECK " + json.dumps({"pass": passed, "checks": checker.checks,
                                                 "failed": len(checker.failures), "failures": checker.failures[:10]}))
    return 0 if passed else 1


if __name__ == "__main__":
    sys.exit(main())
