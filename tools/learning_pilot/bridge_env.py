#!/usr/bin/env python3
"""Gymnasium wrapper around the committed Godot RaceTrainingBridge protocol."""
from __future__ import annotations

import fcntl
import json
import math
import os
import queue
import shutil
import subprocess
import threading
from enum import Enum
from pathlib import Path

import gymnasium as gym
import numpy as np
from gymnasium import spaces

import pilot

REWARD_REVISION = "roadstorm.reward.m4b2_spike.v1"
ROOT = Path(__file__).resolve().parents[2]
INTENT_DECODE_REVISION = "roadstorm.intent_action.v2"
INTENT_OBSERVATION_LAYOUT = "ai_shared_v2"
INTENT_NORMALIZATION_REVISION = "ai_shared_v2_norm"
INTENT_REWARD_REVISION = "roadstorm.reward.m4b3_conditioned.v1"


class ActionMode(str, Enum):
    RAW = "raw"
    INTENT = "intent"


class BridgeError(RuntimeError):
    pass


def stage_source(stage: Path) -> None:
    """Copy source without Git, import caches or work; reuse the lab's exclusion rules."""
    stage.mkdir(parents=True, exist_ok=True)
    archive = subprocess.Popen(
        ["tar", "-cf", "-", "-C", str(ROOT), "--exclude=./.git", "--exclude=./.godot",
         "--exclude=./work", "--exclude=./build", "."], stdout=subprocess.PIPE)
    extract = subprocess.run(["tar", "-xf", "-", "-C", str(stage)], stdin=archive.stdout)
    archive.stdout.close()
    if archive.wait() or extract.returncode:
        raise BridgeError("isolated source copy failed")
    shutil.copyfile(Path(__file__).with_name("bridge_transport.gd"),
                    stage / "tools/learning_pilot/bridge_transport.gd")
    for directory in stage.rglob(".godot"):
        shutil.rmtree(directory)
    for name in ("home", "tmp", "xdg-cache", "xdg-data", "xdg-config"):
        (stage / ".learning-home" / name).mkdir(parents=True, exist_ok=True)


class BridgeProcess:
    """Synchronous request/response transport; no simulation advances between requests."""

    def __init__(self, project: Path, godot: str, timeout: float = 20.0) -> None:
        self.timeout = timeout
        self.next_id = 0
        self.requests = 0
        self.spool = project.parent / (project.name + "-requests.jsonl")
        self.spool.write_text("", encoding="utf-8")
        self.spool.chmod(0o600)
        self.responses: queue.Queue = queue.Queue()
        env = os.environ.copy()
        home = project / ".learning-home"
        env.update(HOME=str(home), TMPDIR=str(home / "tmp"), XDG_CACHE_HOME=str(home / "xdg-cache"),
                   XDG_DATA_HOME=str(home / "xdg-data"), XDG_CONFIG_HOME=str(home / "xdg-config"))
        self.process = subprocess.Popen(
            [godot, "--headless", "--fixed-fps", "60", "--path", str(project), "--script",
             "res://tools/learning_pilot/bridge_transport.gd", "--", str(self.spool)],
            stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
            bufsize=1, env=env)
        self.stderr_tail = ""
        threading.Thread(target=self._read_stdout, daemon=True).start()
        threading.Thread(target=self._read_stderr, daemon=True).start()
        try:
            self.hello = self.request("hello")
            if (not self.hello.get("ok") or self.hello.get("transport") != "stdin_stdout_jsonl"
                    or self.hello.get("network_listener") is not False
                    or self.hello.get("reward_revision") != REWARD_REVISION
                    or self.hello.get("decision_ticks") != 12 or self.hello.get("tick_rate_hz") != 60
                    or self.hello.get("action_modes") != ["raw", "intent"]
                    or self.hello.get("intent_decode_revision") != INTENT_DECODE_REVISION
                    or self.hello.get("intent_observation_layout") != INTENT_OBSERVATION_LAYOUT
                    or self.hello.get("intent_normalization_revision") != INTENT_NORMALIZATION_REVISION
                    or self.hello.get("intent_reward_revision") != INTENT_REWARD_REVISION):
                raise BridgeError(f"unexpected bridge hello: {self.hello}")
        except BaseException:
            self.close()
            raise

    def _read_stdout(self) -> None:
        assert self.process.stdout is not None
        for line in self.process.stdout:
            try:
                value = json.loads(line)
            except ValueError:
                continue  # Engine banner.
            if isinstance(value, dict) and "id" in value:
                self.responses.put(value)

    def _read_stderr(self) -> None:
        assert self.process.stderr is not None
        for line in self.process.stderr:
            self.stderr_tail = (self.stderr_tail + line)[-4000:]

    def request(self, kind: str, **fields: object) -> dict:
        if self.process.poll() is not None:
            raise BridgeError(f"bridge exited rc={self.process.returncode}: {self.stderr_tail}")
        self.next_id += 1
        self.requests += 1
        if self.requests > 100000:
            raise BridgeError("bounded transport request cap exceeded")
        message = json.dumps({"id": self.next_id, "type": kind, **fields},
                             separators=(",", ":"), allow_nan=False) + "\n"
        if len(message.encode()) > 1048576:
            raise BridgeError("request exceeds protocol line cap")
        with self.spool.open("a") as stream:
            stream.write(message)
            stream.flush()
            os.fsync(stream.fileno())
        try:
            response = self.responses.get(timeout=self.timeout)
        except queue.Empty as error:
            raise BridgeError(f"bridge timeout after {self.timeout}s: {self.stderr_tail}") from error
        if response.get("id") != self.next_id:
            raise BridgeError(f"out-of-order response: {response}")
        if not response.get("ok"):
            raise BridgeError(f"bridge refused {kind}: {response}")
        return response

    def close(self) -> None:
        if self.process.poll() is None:
            try:
                self.request("shutdown")
                self.process.wait(timeout=5)
            except (BridgeError, subprocess.TimeoutExpired):
                self.process.kill()
                self.process.wait(timeout=5)
        if self.process.stdout:
            self.process.stdout.close()
        if self.process.stderr:
            self.process.stderr.close()


class RaceBridgeEnv(gym.Env):
    """One trainable participant, frozen opponents, 12 ticks per decision step.

    The committed bridge terminates at participant finish (or race resolution)
    and truncates only at its benchmark tick cap. An optional decision guard is
    an explicit curriculum/environment diagnostic, not a successful finish.
    Terminal and truncated observations are actual post-ending observations.
    """

    metadata = {"render_modes": []}

    def __init__(self, project: Path, godot: str, seed: int = 1729,
                 max_episode_steps: int | None = None, timeout: float = 20.0,
                 style: str = "none", style_inputs: list[float] | None = None,
                 scenario_family: str = "", scenario_difficulty: str = "",
                 action_mode: ActionMode | str = ActionMode.RAW,
                 recipe: dict | None = None, opponent_personality: str | None = None) -> None:
        super().__init__()
        self.observation_space = spaces.Box(-1.0, 1.0, shape=(64,), dtype=np.float32)
        self.action_space = spaces.Box(-1.0, 1.0, shape=(4,), dtype=np.float32)
        try:
            self.action_mode = ActionMode(action_mode)
        except ValueError as error:
            raise BridgeError(f"unknown action mode: {action_mode}") from error
        if opponent_personality not in (None, "cautious", "balanced", "assertive"):
            raise BridgeError("unknown opponent personality")
        self.opponent_personality = opponent_personality
        self.recipe = dict(recipe) if recipe is not None else None
        if self.recipe is not None and opponent_personality is None:
            raise BridgeError("recipe requires opponent personality")
        self.episode_seed = seed
        if max_episode_steps is not None and max_episode_steps < 1:
            raise BridgeError("episode guard must be positive or None for full episodes")
        if scenario_family not in ("", "slower_lead", "faster_pursuer", "off_line_recovery"):
            raise BridgeError("unknown scenario family")
        if scenario_difficulty not in ("", "rookie", "racer", "expert"):
            raise BridgeError("unknown scenario difficulty")
        self.max_episode_steps = max_episode_steps
        self.episode_count = 0
        if style not in ("none", "surge", "switch"):
            raise BridgeError(f"unknown style: {style}")
        if style == "none" and style_inputs is not None:
            raise BridgeError("none style cannot override style inputs")
        if self.action_mode is ActionMode.INTENT and style not in ("surge", "switch"):
            raise BridgeError("intent mode requires surge or switch style")
        if self.action_mode is ActionMode.INTENT and list(style_inputs or []) != ([1, 0] if style == "surge" else [0, 1]):
            raise BridgeError("intent mode requires exact one-hot style inputs")
        if style_inputs is not None and (len(style_inputs) != 2
                or not np.isfinite(np.asarray(style_inputs, dtype=float)).all()
                or any(abs(value) > 1 for value in style_inputs)):
            raise BridgeError("style inputs must be two finite values in [-1,1]")
        self.style = style
        self.style_inputs = style_inputs
        self.scenario_family = scenario_family
        self.scenario_difficulty = scenario_difficulty
        self.step_count = 0
        self.elapsed_seconds = 0.0
        self.last_observation: dict = {}
        self._episode_active = False
        self._terminal = False
        self._seen_recovery_events = 0
        self.bridge = BridgeProcess(project, godot, timeout)

    def _observation(self, response: dict) -> np.ndarray:
        obs = response.get("observation")
        try:
            pilot.validate_observation(obs, "bridge observation")
        except pilot.CorpusError as error:
            raise BridgeError(str(error)) from error
        intent = getattr(self, "action_mode", ActionMode.RAW) is ActionMode.INTENT
        expected_layout = INTENT_OBSERVATION_LAYOUT if intent else "ai_shared_v1"
        expected_normalization = INTENT_NORMALIZATION_REVISION if intent else "ai_shared_v1_norm"
        if obs["observation_layout_revision"] != expected_layout:
            raise BridgeError("unexpected bridge observation layout")
        if obs["normalization"]["coefficients_revision"] != expected_normalization:
            raise BridgeError("unexpected bridge normalization")
        if intent and obs["normalization"].get("legal_corridor_valid") is not True:
            raise BridgeError("invalid legal corridor in v2 observation")
        vector = np.asarray(obs["feature_vector"], dtype=np.float32)
        if not np.isfinite(vector).all():
            raise BridgeError("nonfinite bridge observation")
        if intent:
            expected_style = [1, 0] if self.style == "surge" else [0, 1]
            if list(self.style_inputs or []) != expected_style or obs.get("style") != self.style:
                raise BridgeError("bridge style does not match requested one-hot")
            if obs["feature_vector"][60:62] != expected_style:
                raise BridgeError("bridge observation does not contain requested one-hot")
        elif self.style_inputs is not None:
            vector[60:62] = self.style_inputs
            obs["style"] = self.style
            obs["feature_vector"][60:62] = self.style_inputs
        self.last_observation = obs
        return vector

    def reset(self, *, seed: int | None = None, options: dict | None = None):
        del options
        super().reset(seed=seed)
        self.episode_seed = self.episode_seed if seed is None else seed
        self.step_count = 0
        self.episode_count += 1
        fields = {"seed": self.episode_seed, "scenario_family": self.scenario_family,
                  "scenario_difficulty": self.scenario_difficulty,
                  "action_mode": getattr(self, "action_mode", ActionMode.RAW).value,
                  "style": self.style, "style_inputs": self.style_inputs}
        if getattr(self, "recipe", None) is not None:
            fields["recipe"] = {**self.recipe, "personality_id": ("cautious", "balanced", "assertive").index(self.opponent_personality)}
        response = self.bridge.request("reset", **fields)
        if response.get("action_mode") is not None and response.get("action_mode") != self.action_mode.value:
            raise BridgeError("reset action mode mismatch")
        if response.get("style") is not None and response.get("style") != self.style:
            raise BridgeError("reset style mode mismatch")
        mode = getattr(self, "action_mode", ActionMode.RAW)
        expected_reward = INTENT_REWARD_REVISION if mode is ActionMode.INTENT else REWARD_REVISION
        if response.get("reward_revision") is not None and response.get("reward_revision") != expected_reward:
            raise BridgeError("reset reward revision mismatch")
        if getattr(self, "recipe", None) is not None:
            from curriculum import assert_realized, EpisodeRecipe
            from dataclasses import fields
            values = {field.name: self.recipe[field.name] for field in fields(EpisodeRecipe)}
            values["style_inputs"] = tuple(self.style_inputs)
            assert_realized(EpisodeRecipe(**values), response.get("realized_recipe") or {})
        self._episode_active = True
        self._terminal = False
        self._seen_recovery_events = 0
        self._validate_recovery_events(response, expected_new=0)
        if response.get("elapsed_ticks") != 0 or response.get("terminated") or response.get("truncated"):
            raise BridgeError(f"invalid reset response: {response}")
        observation = self._observation(response)
        self._realized_recipe = response.get("realized_recipe")
        info = {"episode_seed": self.episode_seed, "realized_recipe": self._realized_recipe, "state_digest": response.get("state_digest"),
                "scenario_family": response.get("scenario_family", ""),
                "scenario_difficulty": response.get("scenario_difficulty", "")}
        self._assert_scenario(info, response)
        return observation, info

    def step(self, action):
        if self._terminal:
            raise BridgeError("terminal episode requires reset")
        if self.max_episode_steps is not None and self.step_count >= self.max_episode_steps:
            raise BridgeError("step after time limit; reset required")
        array = np.asarray(action, dtype=np.float32)
        if array.shape != (4,) or not np.isfinite(array).all() or np.any(np.abs(array) > 1):
            raise BridgeError("invalid action shape/range")
        kind = "step_intent" if getattr(self, "action_mode", ActionMode.RAW) is ActionMode.INTENT else "step"
        response = self.bridge.request(kind, action=array.tolist())
        reward = response.get("reward")
        if type(reward) not in (float, int) or not np.isfinite(reward):
            raise BridgeError(f"invalid bridge reward: {response}")
        mode = getattr(self, "action_mode", ActionMode.RAW)
        expected_reward = INTENT_REWARD_REVISION if mode is ActionMode.INTENT else REWARD_REVISION
        if response.get("reward_revision") is not None and response.get("reward_revision") != expected_reward:
            raise BridgeError("step reward revision mismatch")
        consumed = response.get("consumed_ticks")
        if type(consumed) is not int or not 1 <= consumed <= 12:
            raise BridgeError(f"invalid consumed tick budget: {response}")
        if response.get("reward_revision") != expected_reward:
            raise BridgeError("step reward revision changed")
        terminated = response.get("terminated")
        truncated = response.get("truncated")
        if type(terminated) is not bool or type(truncated) is not bool:
            raise BridgeError("invalid terminal flags")
        if kind == "step_intent":
            self._validate_intent(response)
        self.step_count += 1
        self._terminal = terminated or truncated
        self._episode_active = False
        if not terminated and not truncated and self.max_episode_steps is not None and self.step_count >= self.max_episode_steps:
            truncated = True
        details = response.get("reward_details") or {}
        recovery_component = float((details.get("components") or {}).get("recovery", 0.0))
        recovery_coefficient = 5.0 if details.get("revision") == "roadstorm.reward.m4b3_conditioned.v1" else 3.0
        recovery_events = int(round(-recovery_component / recovery_coefficient))
        if recovery_component > 0 or recovery_events < 0:
            raise BridgeError("invalid recovery reward component")
        event_rows, new_event_rows = self._validate_recovery_events(response, expected_new=recovery_events)
        info = {"episode_seed": self.episode_seed, "consumed_ticks": consumed, "ego_recovery_events": recovery_events,
                "recovery_events": event_rows, "new_recovery_events": new_event_rows,
                "elapsed_ticks": response.get("elapsed_ticks"),
                "termination_reason": response.get("termination_reason"),
                "time_limit_truncated": truncated and not response.get("truncated"),
                "reward_details": response.get("reward_details"),
                "state_digest": response.get("state_digest"),
                "participant_terminal_semantics": "participant_finish_terminates; benchmark_or_optional_guard_truncates",
                "participant_finished": response.get("participant_finished", False),
                "scenario_family": self.scenario_family, "scenario_difficulty": self.scenario_difficulty,
                "style": self.style, "style_inputs": self.style_inputs,
                "action_mode": getattr(self, "action_mode", ActionMode.RAW).value,
                "realized_recipe": getattr(self, "_realized_recipe", None)}
        if kind == "step_intent":
            info["intent"] = {"proposal": response["intent_telemetry"]["proposed"],
                               "corrected": response["intent_telemetry"]["safety_corrected"],
                               "final": response["intent_telemetry"]["final_command"],
                               "executed_command": response["executed_command"],
                               "telemetry": response["intent_telemetry"],
                               "decode_revision": response["action_decode_revision"]}
        self._assert_scenario(info, response)
        return self._observation(response), float(reward), terminated, truncated, info

    def _validate_recovery_events(self, response: dict, *, expected_new: int) -> tuple[list[dict], list[dict]]:
        """Validate the bridge-owned cumulative ledger and return it plus new rows."""
        if getattr(self, "action_mode", ActionMode.RAW) is not ActionMode.INTENT:
            return [], []
        rows = response.get("recovery_events", [])
        if not isinstance(rows, list):
            raise BridgeError("recovery_events must be an array")
        seen = int(getattr(self, "_seen_recovery_events", 0))
        if len(rows) < seen:
            raise BridgeError("recovery event ledger shrank within an episode")
        required = {"episode_id", "participant_id", "recovery_count", "tick", "lap_index",
                    "station_m", "route_bin", "course_revision", "difficulty"}
        for index, event in enumerate(rows):
            if not isinstance(event, dict) or not required <= set(event):
                raise BridgeError(f"invalid recovery event row at index {index}")
            if type(event["recovery_count"]) is not int or event["recovery_count"] != index + 1:
                raise BridgeError(f"invalid recovery event sequence at index {index}")
            for field in ("tick", "lap_index", "route_bin"):
                if type(event[field]) is not int or event[field] < 0:
                    raise BridgeError(f"invalid recovery event {field} at index {index}")
            if not isinstance(event["station_m"], (int, float)) or not np.isfinite(event["station_m"]):
                raise BridgeError(f"invalid recovery event station at index {index}")
            if event["route_bin"] != math.floor(event["station_m"] / 100.0):
                raise BridgeError(f"recovery event route bin mismatch at index {index}")
            if event["difficulty"] not in ("rookie", "racer", "expert"):
                raise BridgeError(f"invalid recovery event difficulty at index {index}")
            if not all(isinstance(event[field], str) and event[field] for field in
                       ("episode_id", "participant_id", "course_revision")):
                raise BridgeError(f"invalid recovery event identity at index {index}")
        new_rows = rows[seen:]
        if len(new_rows) != expected_new:
            raise BridgeError(f"recovery event count mismatch: expected {expected_new}, got {len(new_rows)}")
        self._seen_recovery_events = len(rows)
        return rows, new_rows

    def _validate_intent(self, response: dict) -> None:
        if response.get("action_decode_revision") != INTENT_DECODE_REVISION:
            raise BridgeError("intent decode revision mismatch")
        telemetry = response.get("intent_telemetry")
        command = response.get("executed_command")
        if not isinstance(telemetry, dict) or telemetry.get("decode_revision") != INTENT_DECODE_REVISION:
            raise BridgeError("invalid intent telemetry revision")
        for key in ("proposed", "ordinary_decode", "safety_corrected", "final_command", "executed",
                    "categories", "category", "magnitude", "material", "intervened"):
            if key not in telemetry:
                raise BridgeError(f"missing intent telemetry field: {key}")
        if not isinstance(command, dict) or set(command) != {"steer", "throttle", "brake", "handbrake"}:
            raise BridgeError("invalid executed command")
        values = list(command.values())
        if any(type(value) not in (int, float) or not np.isfinite(value) for value in values):
            raise BridgeError("nonfinite executed command")
        if not -1 <= command["steer"] <= 1 or any(not 0 <= command[key] <= 1 for key in ("throttle", "brake", "handbrake")):
            raise BridgeError("executed command out of range")
        if any(command[key] != telemetry["final_command"].get(key) for key in command) or not isinstance(telemetry["executed"], dict):
            raise BridgeError("executed command differs from decode final command")
        if not np.isfinite(telemetry["magnitude"]) or telemetry["category"] == "":
            raise BridgeError("invalid intent intervention telemetry")

    def _assert_scenario(self, info: dict, response: dict) -> None:
        if self.scenario_family and info.get("scenario_family") != self.scenario_family:
            raise BridgeError(f"realized family mismatch: requested {self.scenario_family}, got {info.get('scenario_family')}")
        if self.scenario_difficulty:
            realized = response.get("observation", {}).get("difficulty")
            if realized != self.scenario_difficulty or info.get("scenario_difficulty") != self.scenario_difficulty:
                raise BridgeError(f"realized difficulty mismatch: requested {self.scenario_difficulty}, got {realized}/{info.get('scenario_difficulty')}")

    def close(self) -> None:
        self.bridge.close()


class PreparedProject:
    """Own an isolated import-cache checkout and serialize use of the coordinator engine."""

    def __init__(self, work: Path, godot: str) -> None:
        self.project = (work / "ppo-bridge-project").resolve()
        self.godot = godot
        self.lock_path = ROOT / "work/agents/coordinator/godot-test.lock"
        self.lock_path.parent.mkdir(parents=True, exist_ok=True)
        self.lock = self.lock_path.open("a")
        fcntl.flock(self.lock, fcntl.LOCK_EX)
        try:
            version = subprocess.run([godot, "--version"], text=True, capture_output=True, check=True).stdout.strip()
            if version != "4.7.2.stable.official.ed1daf0bf":
                raise BridgeError(f"engine is not pinned: {version}")
            if self.project.exists():
                shutil.rmtree(self.project)
            stage_source(self.project)
            home = self.project / ".learning-home"
            env = os.environ.copy()
            env.update(HOME=str(home), TMPDIR=str(home / "tmp"), XDG_CACHE_HOME=str(home / "xdg-cache"),
                       XDG_DATA_HOME=str(home / "xdg-data"), XDG_CONFIG_HOME=str(home / "xdg-config"))
            result = subprocess.run([godot, "--headless", "--path", str(self.project), "--import"],
                                    text=True, capture_output=True, env=env, timeout=180)
            if result.returncode:
                raise BridgeError(f"isolated import failed: {result.stdout[-2000:]} {result.stderr[-2000:]}")
        except BaseException:
            self.close()
            raise

    def close(self) -> None:
        fcntl.flock(self.lock, fcntl.LOCK_UN)
        self.lock.close()
