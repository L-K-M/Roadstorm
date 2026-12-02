#!/usr/bin/env python3
"""Fixed-style observation and explicit reward weighting around the committed bridge."""
from __future__ import annotations

import json
from pathlib import Path

import gymnasium as gym
import numpy as np

from bridge_env import BridgeError, RaceBridgeEnv

STYLE_PATH = Path(__file__).with_name("styles.json")


class StyleTrainingEnv(gym.Wrapper):
    """Rotate only training-split scenarios and reweight committed reward components.

    The environment always requests the same style inputs. No new physics,
    contact signal, pass event or tactical reward is synthesized.
    """

    def __init__(self, env: RaceBridgeEnv, style: str, training_scenarios: list[tuple[int, str]],
                 config: dict, max_episode_steps: int) -> None:
        super().__init__(env)
        if style not in config["styles"]:
            raise BridgeError(f"unknown style: {style}")
        if not training_scenarios or any(seed < 0 or family not in ("slower_lead", "faster_pursuer", "off_line_recovery")
                                        for seed, family in training_scenarios):
            raise BridgeError("training scenarios require seeds and families")
        self.style = style
        self.training_scenarios = list(training_scenarios)
        self.weights = config["styles"][style]["reward_weights"]
        self.max_episode_steps = max_episode_steps
        self.reset_count = 0
        self.unwrapped.style = style
        self.unwrapped.style_inputs = config["styles"][style]["style_inputs"]
        self.unwrapped.scenario_families = dict(self.training_scenarios)

    def reset(self, *, seed=None, options=None):
        del seed
        scenario_seed, family = self.training_scenarios[self.reset_count % len(self.training_scenarios)]
        self.reset_count += 1
        observation, info = self.env.reset(seed=scenario_seed, options=options)
        info.update(style=self.style, style_inputs=self.unwrapped.style_inputs,
                    scenario_seed=scenario_seed,
                                   scenario_family=family)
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
        return observation, float(weighted), terminated, truncated, info


def training_scenarios(root: Path) -> list[tuple[int, str]]:
    metadata = json.loads((root / "tools/demonstration_lab/classic_demonstrations.jsonl.meta.json").read_text())
    scenarios = []
    for key, group in metadata["manifest"]["groups"].items():
        if group["split"] == "train":
            scenarios.append((int(group["scenario_seed"]), group["scenario_family"]))
    return sorted(scenarios)
