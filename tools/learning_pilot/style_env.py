#!/usr/bin/env python3
"""Fixed-style observation and explicit reward weighting around the committed bridge."""
from __future__ import annotations

import json
from pathlib import Path

import gymnasium as gym
import numpy as np

from bridge_env import BridgeError, RaceBridgeEnv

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
