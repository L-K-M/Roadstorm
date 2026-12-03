#!/usr/bin/env python3
"""Fixed-style observation and explicit reward weighting around the committed bridge."""
from __future__ import annotations

import json
from pathlib import Path

import gymnasium as gym
import numpy as np

from bridge_env import ActionMode, BridgeError, RaceBridgeEnv
from curriculum import (Curriculum, CurriculumError, TRAINING_DECISIONS, assert_realized,
                        exact_stage_histograms, histogram)

STYLE_PATH = Path(__file__).with_name("styles.json")


def validate_scenario_manifest(training_scenarios: list[tuple[int, str, str]]) -> None:
    if not training_scenarios or any(not isinstance(record, tuple) or len(record) != 3 or record[0] < 0
            or record[1] not in ("slower_lead", "faster_pursuer", "off_line_recovery")
            or record[2] not in ("rookie", "racer", "expert")
            for record in training_scenarios):
        raise BridgeError("training scenarios require ordered (seed, family, difficulty) records")
    if len(set(training_scenarios)) != len(training_scenarios):
        raise BridgeError("duplicate scenario records")


class StyleTrainingEnv(gym.Wrapper):
    """Rotate only training-split scenarios and reweight committed reward components.

    The environment always requests the same style inputs. No new physics,
    contact signal, pass event or tactical reward is synthesized.
    """

    def __init__(self, env: RaceBridgeEnv, style: str, training_scenarios: list[tuple[int, str, str]],
                 config: dict, max_episode_steps: int | None = None) -> None:
        super().__init__(env)
        if style not in config["styles"]:
            raise BridgeError(f"unknown style: {style}")
        validate_scenario_manifest(training_scenarios)
        self.style = style
        self.training_scenarios = list(training_scenarios)
        self.realized_scenarios = []
        self.weights = config["styles"][style]["reward_weights"]
        self.max_episode_steps = max_episode_steps
        self.reset_count = 0
        self.unwrapped.style = style
        self.unwrapped.style_inputs = config["styles"][style]["style_inputs"]
        self.unwrapped.max_episode_steps = max_episode_steps

    def reset(self, *, seed=None, options=None):
        super().reset(seed=seed)
        scenario_seed, family, difficulty = self.training_scenarios[self.reset_count % len(self.training_scenarios)]
        self.reset_count += 1
        self.unwrapped.scenario_family = family
        self.unwrapped.scenario_difficulty = difficulty
        observation, info = self.env.reset(seed=scenario_seed, options=options)
        info.update(style=self.style, style_inputs=self.unwrapped.style_inputs,
                    scenario_seed=scenario_seed, scenario_family=family, scenario_difficulty=difficulty)
        realized = (info.get("scenario_seed"), info.get("scenario_family"), info.get("scenario_difficulty"))
        if realized != (scenario_seed, family, difficulty):
            raise BridgeError(f"scenario manifest reset mismatch: {(scenario_seed, family, difficulty)} != {realized}")
        self.realized_scenarios.append(realized)
        return observation, info

    def step(self, action):
        observation, reward, terminated, truncated, info = self.env.step(action)
        details = info.get("reward_details") or {}
        components = details.get("components", {})
        unknown = set(components) - set(self.weights)
        if unknown:
            raise BridgeError(f"unweighted reward components: {sorted(unknown)}")
        weighted = sum(float(components.get(name, 0.0)) * weight
                       for name, weight in self.weights.items())
        if not np.isfinite(weighted):
            raise BridgeError("nonfinite weighted reward")
        info = dict(info)
        info["style_reward"] = {
            "bridge_reward": reward, "weighted_reward": weighted,
            "weights": self.weights, "components": components,
        }
        realized = (info.get("episode_seed"), info.get("scenario_family"), info.get("scenario_difficulty"))
        expected = self.training_scenarios[(self.reset_count - 1) % len(self.training_scenarios)]
        if realized != expected:
            raise BridgeError(f"scenario manifest step mismatch: {expected} != {realized}")
        return observation, float(weighted), terminated, truncated, info


class CurriculumTrainingEnv(gym.Wrapper):
    """Full-episode v2 intent training with exact per-reset recipe verification."""

    def __init__(self, env: RaceBridgeEnv, seed: int, max_episode_steps: int | None = None) -> None:
        super().__init__(env)
        if env.action_mode is not ActionMode.INTENT:
            raise BridgeError("curriculum requires explicit intent action mode")
        if max_episode_steps is not None:
            raise BridgeError("curriculum requires full episodes; 300 decisions is diagnostic only")
        if env.max_episode_steps is not None:
            raise BridgeError("curriculum cannot retain a decision truncation guard")
        self.curriculum = Curriculum(seed)
        self.current_recipe = None
        self.episode_decisions = 0
        self.episode_records: list[dict] = []
        self.decision_events: list[dict] = []

    @property
    def realized_recipes(self) -> list[dict]:
        return self.curriculum.realized

    def reset(self, *, seed=None, options=None):
        if self.curriculum.cumulative_decisions >= TRAINING_DECISIONS:
            raise CurriculumError("training decision cap reached; no further reset")
        recipe = self.curriculum.reset()
        realized_count = len(self.curriculum.realized)
        data = recipe.as_dict()
        self.unwrapped.episode_seed = recipe.seed
        self.unwrapped.style = recipe.style
        self.unwrapped.style_inputs = list(recipe.style_inputs)
        self.unwrapped.scenario_family = recipe.family
        self.unwrapped.scenario_difficulty = recipe.difficulty
        self.unwrapped.recipe = data
        self.unwrapped.opponent_personality = recipe.personality
        try:
            observation, info = self.env.reset(seed=recipe.seed, options=options)
            realized = info.get("realized_recipe") or {}
            assert_realized(recipe, realized)
        except Exception:
            del self.curriculum.realized[realized_count - 1:]
            self.curriculum.episode_index -= 1
            raise
        self.current_recipe = recipe
        self.episode_decisions = 0
        info.update(realized_recipe=realized, curriculum=data,
                    cumulative_decisions=self.curriculum.cumulative_decisions)
        self.episode_records.append({"recipe": data, "realized": realized, "decisions": 0})
        self._publish_histograms(info)
        return observation, info

    def step(self, action):
        if self.current_recipe is None:
            raise BridgeError("reset required before step")
        observation, reward, terminated, truncated, info = self.env.step(action)
        details = info.get("reward_details") or {}
        if details.get("revision") not in (None, "roadstorm.reward.m4b2_spike.v1", "roadstorm.reward.m4b3_conditioned.v1"):
            raise BridgeError("unexpected reward revision")
        self.episode_decisions += 1
        self.curriculum.advance_decisions()
        event = {"episode_index": self.current_recipe.episode_index, "decision": self.episode_decisions,
                 "cumulative_decisions": self.curriculum.cumulative_decisions,
                 "terminated": terminated, "truncated": truncated}
        self.decision_events.append(event)
        self.episode_records[-1]["decisions"] = self.episode_decisions
        info.update(realized_recipe=info.get("realized_recipe"), curriculum=self.current_recipe.as_dict(),
                    episode_decisions=self.episode_decisions,
                    cumulative_decisions=self.curriculum.cumulative_decisions,
                    decision_diagnostic_threshold=300)
        self._publish_histograms(info)
        if terminated or truncated:
            self.current_recipe = None
        return observation, reward, terminated, truncated, info

    def _publish_histograms(self, info: dict) -> None:
        rows = self.curriculum.realized
        info["realized_histograms"] = {field: histogram(rows, field) for field in
                                      ("stage", "family", "difficulty", "personality", "style", "station_m")}
        info["stage_reset_counts"] = exact_stage_histograms(rows)


def training_scenarios(root: Path) -> list[tuple[int, str, str]]:
    metadata = json.loads((root / "tools/demonstration_lab/classic_demonstrations.jsonl.meta.json").read_text())
    scenarios = []
    # The corpus carries all realized difficulties per seed/family; group
    # metadata alone omits them. Preserve every (seed, family, difficulty) group.
    difficulties = {}
    with (root / "tools/demonstration_lab/classic_demonstrations.jsonl").open() as handle:
        for line in handle:
            record = json.loads(line)
            key = str(record["scenario_id"])
            difficulties.setdefault(key, set()).add(record["difficulty"])
    for key, group in metadata["manifest"]["groups"].items():
        if group["split"] == "train":
            found = difficulties.get(key, set())
            if not found or not found <= {"rookie", "racer", "expert"}:
                raise BridgeError(f"missing or invalid train difficulty for {key}")
            for difficulty in ("rookie", "racer", "expert"):
                if difficulty in found:
                    scenarios.append((int(group["scenario_seed"]), group["scenario_family"], difficulty))
    return scenarios
