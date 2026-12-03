#!/usr/bin/env python3
"""Deterministic M4B v2 curriculum. Decision thresholds never truncate episodes."""
from __future__ import annotations

from collections import Counter
from dataclasses import dataclass
import hashlib

TRAINING_SEEDS = (1101, 1707, 5505)
STAGE_SEEDS = (1811, 1812)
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

    def as_dict(self) -> dict:
        return {**self.__dict__, "style_inputs": list(self.style_inputs),
                "digest_prefix": "m4b-curriculum-v1", "full_episode": True,
                "decision_diagnostic_threshold": 300}

    def scenario_key(self) -> tuple:
        return (self.seed, self.family, self.difficulty, self.personality,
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
        style = "surge" if index % 4 < 2 else "switch"
        return EpisodeRecipe(self.seed, index, stage, self._stage_episode_index,
                             self.cumulative_decisions, family,
                             difficulty, PERSONALITIES[personality_index], style,
                             (1, 0) if style == "surge" else (0, 1), gap, lateral,
                             station, personality_index)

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


def histogram(records: list[dict], field: str) -> dict:
    return dict(sorted(Counter(str(record[field]) for record in records).items()))


def exact_stage_histograms(records: list[dict]) -> dict:
    return {stage: histogram([row for row in records if row["stage"] == stage], "stage")
            for stage in "ABCD"}


def assert_realized(recipe: EpisodeRecipe, realized: dict) -> None:
    """Refuse requested/realized mismatch before the episode can be trained."""
    expected = recipe.scenario_key()
    found = tuple(realized.get(name) for name in ("seed", "family", "difficulty", "personality",
                                                  "style", "gap_m", "lateral_fraction", "station_m"))
    if isinstance(found[3], int) and 0 <= found[3] < len(PERSONALITIES):
        found = found[:3] + (PERSONALITIES[found[3]],) + found[4:]
    if found != expected:
        raise CurriculumError(f"realized recipe mismatch: {expected} != {found}")
    if list(recipe.style_inputs) != realized.get("style_inputs") or recipe.style_inputs in ((0, 0),):
        raise CurriculumError("realized one-hot style mismatch")
