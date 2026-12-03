#!/usr/bin/env python3
"""Deterministic M4B v2 curriculum. Decision thresholds never truncate episodes.

Two seeds are deliberately separate (plan section 8, interface I5):

- ``seed`` is the preregistered PPO run seed (1811 or 1812). It keys the
  SHA-256 digest ``m4b-curriculum-v1|seed|episode_index|field`` and the PPO RNG.
- ``scenario_seed`` is the simulation reset seed, drawn from the committed
  training seeds 1101/1707/5505 with the same digest scheme (field
  ``scenario_seed``). The transport forwards it as the bridge reset seed.
"""
from __future__ import annotations

from collections import Counter
from dataclasses import dataclass
import hashlib
import math

TRAINING_SEEDS = (1101, 1707, 5505)
STAGE_SEEDS = (1811, 1812)
# Validation (plan section 11) and holdout (section 10) scenario seeds. A
# training reset on any of these is seed leakage and aborts immediately.
VALIDATION_SCENARIO_SEEDS = frozenset({1808, 1909, 4404})
HOLDOUT_SCENARIO_SEEDS = frozenset(range(9907, 10870, 37))
# Realized placements travel through float64 simulation state and JSON; a
# micrometre tolerance is far below any meaningful placement difference.
REALIZED_FLOAT_TOLERANCE = 1e-6
# off_line_recovery's defining condition (plan section 10): the ego starts this
# far beyond the legal corridor edge. Training uses the positive side, the side
# the committed validation arrangement uses; the corridor fraction does not apply.
OFF_LINE_EDGE_M = 0.8
STAGE_STEPS = 2048
TRAINING_DECISIONS = 8192
FAMILIES = ("slower_lead", "faster_pursuer", "off_line_recovery")
DIFFICULTIES = ("rookie", "racer", "expert")
PERSONALITIES = ("cautious", "balanced", "assertive")
STATIONS = (140, 180, 360, 580, 800)
LATERALS = (-0.6, 0.0, 0.6)
STAGE_A = (("slower_lead", "rookie"),) * 2 + (("faster_pursuer", "rookie"), ("slower_lead", "racer"))
STAGE_B = (("slower_lead", "racer"),) * 2 + (("faster_pursuer", "racer"), ("off_line_recovery", "racer"))
STAGE_C = (("off_line_recovery", "racer"),) * 2 + (("slower_lead", "expert"), ("faster_pursuer", "racer"))
STAGE_D = (("slower_lead", "expert"), ("faster_pursuer", "expert"),
           ("off_line_recovery", "expert"), ("slower_lead", "racer"),
           ("faster_pursuer", "racer"), ("off_line_recovery", "expert"),
           ("slower_lead", "rookie"), ("faster_pursuer", "expert"),
           ("off_line_recovery", "racer"))
STAGES = {"A": STAGE_A, "B": STAGE_B, "C": STAGE_C, "D": STAGE_D}


class CurriculumError(ValueError):
    pass


def digest_field(seed: int, episode_index: int, field: str) -> bytes:
    if type(seed) is not int or type(episode_index) is not int or episode_index < 0:
        raise CurriculumError("curriculum seed/index must be integers with nonnegative index")
    text = f"m4b-curriculum-v1|{seed}|{episode_index}|{field}"
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


@dataclass(frozen=True)
class EpisodeRecipe:
    seed: int
    scenario_seed: int
    episode_index: int
    stage: str
    stage_episode_index: int
    stage_decision_offset: int
    family: str
    difficulty: str
    personality: str
    style: str
    style_inputs: tuple[int, int]
    gap_m: int
    lateral_fraction: float
    station_m: int
    personality_id: int
    off_corridor_edge_m: float | None = None

    def as_dict(self) -> dict:
        data = {**self.__dict__, "style_inputs": list(self.style_inputs),
                "digest_prefix": "m4b-curriculum-v1", "full_episode": True,
                "decision_diagnostic_threshold": 300,
                "placement": "off_corridor_edge" if self.off_corridor_edge_m is not None else "corridor_fraction"}
        # The transport refuses an edge key on an in-corridor family.
        if self.off_corridor_edge_m is None:
            del data["off_corridor_edge_m"]
        return data

    def scenario_key(self) -> tuple:
        return (self.scenario_seed, self.family, self.difficulty, self.personality,
                self.style, self.gap_m, self.lateral_fraction, self.station_m)


class Curriculum:
    """Stage and episode are fixed at reset from cumulative decisions.

    Call advance_decisions after each decision, including terminal decisions.
    A crossing episode is never rescheduled or cut at 300/2048 decisions.
    """

    def __init__(self, seed: int) -> None:
        if seed not in STAGE_SEEDS:
            raise CurriculumError(f"unknown training seed {seed}")
        self.seed = seed
        self.cumulative_decisions = 0
        self.episode_index = 0
        self._active_stage = self.stage()
        self._stage_episode_index = 0
        self.realized: list[dict] = []

    def stage(self) -> str:
        index = min(self.cumulative_decisions // STAGE_STEPS, 3)
        return "ABCD"[index]

    def recipe(self) -> EpisodeRecipe:
        index = self.episode_index
        stage = self._active_stage
        cycle = STAGES[stage]
        cycle_index = self._stage_episode_index % len(cycle)
        family, difficulty = cycle[cycle_index]
        personality_index = int(digest_field(self.seed, index, "personality")[:8], 16) % 3
        gap = 12 + int(digest_field(self.seed, index, "initial_gap")[:8], 16) % 29
        lateral = LATERALS[int(digest_field(self.seed, index, "ego_lateral")[:8], 16) % 3]
        station = STATIONS[int(digest_field(self.seed, index, "ego_station")[:8], 16) % 5]
        scenario_seed = scenario_seed_for(self.seed, index)
        style = "surge" if index % 4 < 2 else "switch"
        return EpisodeRecipe(seed=self.seed, scenario_seed=scenario_seed, episode_index=index,
                             stage=stage, stage_episode_index=self._stage_episode_index,
                             stage_decision_offset=self.cumulative_decisions, family=family,
                             difficulty=difficulty, personality=PERSONALITIES[personality_index],
                             style=style, style_inputs=(1, 0) if style == "surge" else (0, 1),
                             gap_m=gap, lateral_fraction=lateral, station_m=station,
                             personality_id=personality_index,
                             off_corridor_edge_m=OFF_LINE_EDGE_M if family == "off_line_recovery" else None)

    def reset(self) -> EpisodeRecipe:
        next_stage = self.stage()
        if next_stage != self._active_stage:
            self._active_stage = next_stage
            self._stage_episode_index = 0
        recipe = self.recipe()
        self.episode_index += 1
        self._stage_episode_index += 1
        self.realized.append(recipe.as_dict())
        return recipe

    def advance_decisions(self, decisions: int = 1) -> None:
        if type(decisions) is not int or decisions < 0:
            raise CurriculumError("decision count must be a nonnegative integer")
        self.cumulative_decisions += decisions


def scenario_seed_for(run_seed: int, episode_index: int) -> int:
    """Deterministic committed training scenario seed for one curriculum episode."""
    if run_seed not in STAGE_SEEDS:
        raise CurriculumError(f"unknown training seed {run_seed}")
    seed = TRAINING_SEEDS[int(digest_field(run_seed, episode_index, "scenario_seed")[:8], 16) % len(TRAINING_SEEDS)]
    assert_training_scenario_seed(seed)
    return seed


def assert_training_scenario_seed(seed: object) -> None:
    """Refuse any reset seed outside the committed training split."""
    if type(seed) is not int:
        raise CurriculumError(f"scenario seed must be an integer: {seed!r}")
    if seed in VALIDATION_SCENARIO_SEEDS or seed in HOLDOUT_SCENARIO_SEEDS:
        raise CurriculumError(f"seed leakage: scenario seed {seed} belongs to validation/holdout")
    if seed not in TRAINING_SEEDS:
        raise CurriculumError(f"seed leakage: scenario seed {seed} is not a committed training seed")


def histogram(records: list[dict], field: str) -> dict:
    return dict(sorted(Counter(str(record[field]) for record in records).items()))


def exact_stage_histograms(records: list[dict]) -> dict:
    return {stage: histogram([row for row in records if row["stage"] == stage], "stage")
            for stage in "ABCD"}


def assert_realized(recipe: EpisodeRecipe, realized: dict) -> None:
    """Refuse requested/realized mismatch before the episode can be trained.

    The realized reset seed must be the recipe's scenario seed, never the PPO
    run seed. Identity fields compare exactly; placements compare within
    REALIZED_FLOAT_TOLERANCE because they round-trip through float64 state.
    """
    if not isinstance(realized, dict):
        raise CurriculumError("realized recipe must be an object")
    assert_training_scenario_seed(recipe.scenario_seed)
    realized_seed = realized.get("seed")
    if type(realized_seed) is not int or realized_seed != recipe.scenario_seed:
        raise CurriculumError(f"realized recipe mismatch: reset seed {realized_seed!r} != "
                              f"scenario seed {recipe.scenario_seed}")
    if "scenario_seed" in realized and realized["scenario_seed"] != recipe.scenario_seed:
        raise CurriculumError(f"realized recipe mismatch: scenario_seed {realized['scenario_seed']!r}")
    personality = realized.get("personality")
    if type(personality) is int and 0 <= personality < len(PERSONALITIES):
        personality = PERSONALITIES[personality]
    exact = ((recipe.family, realized.get("family"), "family"),
             (recipe.difficulty, realized.get("difficulty"), "difficulty"),
             (recipe.personality, personality, "personality"),
             (recipe.style, realized.get("style"), "style"))
    for expected, found, name in exact:
        if found != expected:
            raise CurriculumError(f"realized recipe mismatch: {name} {found!r} != {expected!r}")
    off_line = recipe.family == "off_line_recovery"
    placement_fields = ("gap_m", "station_m", "off_corridor_edge_m") if off_line else ("gap_m", "lateral_fraction", "station_m")
    expected_placement = "off_corridor_edge" if off_line else "corridor_fraction"
    if realized.get("placement", expected_placement) != expected_placement:
        raise CurriculumError(f"realized recipe mismatch: placement {realized.get('placement')!r} != {expected_placement!r}")
    for name in placement_fields:
        value = realized.get(name)
        if type(value) not in (int, float) or not math.isfinite(value) \
                or abs(float(value) - float(getattr(recipe, name))) > REALIZED_FLOAT_TOLERANCE:
            raise CurriculumError(f"realized recipe mismatch: {name} {value!r} != {getattr(recipe, name)!r}")
    if list(recipe.style_inputs) != realized.get("style_inputs") or recipe.style_inputs in ((0, 0),):
        raise CurriculumError("realized one-hot style mismatch")
