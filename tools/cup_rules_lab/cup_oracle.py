"""Independent Python oracle and case generator for the cup rules lab.

`standings()` restates docs/GAME_DESIGN.md cup points and tie-breaks with a
single sort key (points, wins, then event places from latest to earliest)
instead of the pairwise comparison used by src/progression/cup_standings.gd.
`catalog_cases()` derives deliberately broken catalogs from the committed one,
each paired with the refusal code the GDScript loader must report.
"""
import copy
import json
import random

POINTS = [10, 8, 6, 5, 4, 3, 2, 1]
DNF_PLACE = 9

DESIGN_CUPS = [
    {"cup_id": "cup.coastal", "display_name": "Coastal Cup",
     "course_ids": ["course.riviera_run", "course.emerald_rally"], "laps": 3,
     "career_requires": [], "awards": {"completion": "car.trailbox", "podium": "car.longshot"},
     "career_ai_upgrades": {"engine": 0, "tires": 0, "chassis": 0}},
    {"cup_id": "cup.highlands", "display_name": "Highlands Cup",
     "course_ids": ["course.alpine_switchback", "course.canyon_voltage"], "laps": 3,
     "career_requires": ["cup.coastal"], "awards": {"completion": "car.meridian", "podium": "car.rook"},
     "career_ai_upgrades": {"engine": 1, "tires": 0, "chassis": 0}},
    {"cup_id": "cup.skyline", "display_name": "Skyline Cup",
     "course_ids": ["course.metro_sunset", "course.stormpeak_finale"], "laps": 3,
     "career_requires": ["cup.highlands"], "awards": {"completion": "car.sandhammer", "podium": "car.prism"},
     "career_ai_upgrades": {"engine": 1, "tires": 1, "chassis": 1}},
    {"cup_id": "cup.storm_tour", "display_name": "Storm Tour",
     "course_ids": ["course.riviera_run", "course.emerald_rally", "course.alpine_switchback",
                    "course.canyon_voltage", "course.metro_sunset", "course.stormpeak_finale"],
     "laps": 3, "career_requires": ["cup.coastal", "cup.highlands", "cup.skyline"],
     "awards": {"completion": "car.vortex", "podium": "car.arrowhead", "victory": "car.thunderbrick"},
     "career_ai_upgrades": {"engine": 2, "tires": 1, "chassis": 1}},
]
DESIGN_STARTERS = ["car.sparrow", "car.balanced_starter", "car.slidewinder"]


def check_design(catalog):
    """The committed catalog must equal the GAME_DESIGN table exactly."""
    problems = []
    if catalog.get("starter_car_ids") != DESIGN_STARTERS:
        problems.append("starter cars differ from GAME_DESIGN")
    if catalog.get("cups") != DESIGN_CUPS:
        problems.append("cups differ from GAME_DESIGN")
    return problems


def standings(participants, events):
    places = {p: [] for p in participants}
    for event in events:
        for p in participants:
            order = event["finish_order"]
            places[p].append(order.index(p) + 1 if p in order else DNF_PLACE)
    summary = {}
    for p in participants:
        points = sum(POINTS[x - 1] if x <= 8 else 0 for x in places[p])
        summary[p] = {"points": points, "wins": places[p].count(1), "event_places": places[p]}

    def key(p):
        s = summary[p]
        return (-s["points"], -s["wins"], tuple(reversed(s["event_places"])))

    rows = []
    for p in participants:
        better = sum(1 for q in participants if key(q) < key(p))
        shared = any(q != p and key(q) == key(p) for q in participants)
        place = better + 1
        rows.append({"participant_id": p, **summary[p], "cup_place": place, "shared": shared,
                     "podium": place <= 3, "victory": place == 1})
    rows.sort(key=lambda row: (row["cup_place"], row["participant_id"]))
    return rows


def fuzz_cases(count, seed):
    """Seeded random cups biased toward ties and DNFs."""
    rng = random.Random(seed)
    cases = []
    for index in range(count):
        participants = [f"p{rng.randrange(100):02d}.{n}" for n in range(8)]
        rng.shuffle(participants)
        dnf_rate = rng.choice([0.0, 0.2, 0.5, 0.9])
        events = []
        for _ in range(rng.randint(1, 6)):
            order = participants[:]
            rng.shuffle(order)
            finishers = [p for p in order if rng.random() >= dnf_rate]
            dnf = [p for p in order if p not in finishers]
            rng.shuffle(dnf)
            events.append({"finish_order": finishers, "dnf": dnf})
        cases.append({"name": f"fuzz-{index}", "participants": participants, "events": events,
                      "rows": standings(participants, events)})
    return cases


def catalog_cases(text):
    catalog = json.loads(text)

    def changed(name, mutate, code):
        document = copy.deepcopy(catalog)
        mutate(document)
        return {"name": name, "code": code, "text": json.dumps(document, indent=2)}

    def cup(document, cup_id):
        return next(c for c in document["cups"] if c["cup_id"] == cup_id)

    cases = [
        changed("reordered-cups", lambda d: d["cups"].reverse(), "career-requires"),
        changed("self-requirement", lambda d: cup(d, "cup.highlands")["career_requires"].append("cup.highlands"), "career-requires"),
        changed("unknown-requirement", lambda d: cup(d, "cup.skyline")["career_requires"].append("cup.unknown"), "career-requires"),
        changed("duplicate-requirement", lambda d: cup(d, "cup.storm_tour")["career_requires"].append("cup.coastal"), "career-requires"),
        changed("non-string-requirement", lambda d: cup(d, "cup.highlands")["career_requires"].append(3), "career-requires"),
        changed("duplicate-cup", lambda d: d["cups"][1].update(cup_id="cup.coastal"), "duplicate-cup"),
        changed("bad-cup-id", lambda d: d["cups"][0].update(cup_id="Cup.Coastal"), "cup-id"),
        changed("unknown-course", lambda d: d["cups"][0]["course_ids"].append("course.moon_base"), "course-ids"),
        changed("repeated-course", lambda d: d["cups"][0]["course_ids"].append("course.riviera_run"), "course-ids"),
        changed("empty-schedule", lambda d: d["cups"][0].update(course_ids=[]), "course-ids"),
        changed("laps-five", lambda d: d["cups"][0].update(laps=5), "laps"),
        changed("laps-fraction", lambda d: d["cups"][0].update(laps=3.5), "laps"),
        changed("laps-string", lambda d: d["cups"][0].update(laps="3"), "laps"),
        changed("laps-bool", lambda d: d["cups"][0].update(laps=True), "laps"),
        changed("cup-entry-fee", lambda d: d["cups"][0].update(entry_fee=500), "cup-fields"),
        changed("cup-missing-field", lambda d: d["cups"][0].pop("career_ai_upgrades"), "cup-fields"),
        changed("root-price-table", lambda d: d.update(car_prices={"car.vortex": 9000}), "catalog-fields"),
        changed("missing-completion-award", lambda d: d["cups"][0]["awards"].pop("completion"), "awards"),
        changed("unknown-award-tier", lambda d: d["cups"][0]["awards"].update(winner="car.thunderbrick"), "awards"),
        changed("award-unknown-car", lambda d: d["cups"][0]["awards"].update(podium="car.aerion_gt"), "award-car"),
        changed("award-starter", lambda d: d["cups"][0]["awards"].update(podium="car.sparrow"), "award-starter"),
        changed("award-twice", lambda d: d["cups"][1]["awards"].update(podium="car.trailbox"), "award-duplicate"),
        changed("car-unreachable", lambda d: d["cups"][3]["awards"].pop("victory"), "car-coverage"),
        changed("ai-level-three", lambda d: d["cups"][3]["career_ai_upgrades"].update(engine=3), "ai-upgrades"),
        changed("ai-level-negative", lambda d: d["cups"][1]["career_ai_upgrades"].update(tires=-1), "ai-upgrades"),
        changed("ai-level-fraction", lambda d: d["cups"][1]["career_ai_upgrades"].update(engine=1.5), "ai-upgrades"),
        changed("ai-missing-category", lambda d: d["cups"][2]["career_ai_upgrades"].pop("chassis"), "ai-upgrades"),
        changed("wrong-schema", lambda d: d.update(schema="roadstorm.cup_catalog.v0"), "catalog-schema"),
        changed("schema-not-string", lambda d: d.update(schema=1), "catalog-schema"),
        changed("revision-two-part", lambda d: d.update(revision="1.0"), "catalog-revision"),
        changed("revision-leading-zero", lambda d: d.update(revision="01.0.0"), "catalog-revision"),
        changed("unknown-status", lambda d: d.update(status="final"), "catalog-status"),
        changed("unknown-starter", lambda d: d["starter_car_ids"].append("car.aerion_gt"), "starter-cars"),
        changed("duplicate-starter", lambda d: d["starter_car_ids"].append("car.sparrow"), "starter-cars"),
        changed("no-starters", lambda d: d.update(starter_car_ids=[]), "starter-cars"),
        changed("no-cups", lambda d: d.update(cups=[]), "cups-type"),
        changed("blank-display-name", lambda d: d["cups"][0].update(display_name=" "), "display-name"),
        {"name": "root-array", "code": "catalog-type", "text": "[]"},
        {"name": "duplicate-json-key", "code": "invalid-json",
         "text": text.replace('"revision":', '"revision": "0.1.0",\n  "revision":', 1)},
        {"name": "nan-level", "code": "invalid-json",
         "text": text.replace('"engine": 0', '"engine": NaN', 1)},
        {"name": "trailing-content", "code": "invalid-json", "text": text + "{}"},
    ]
    return cases
