#!/usr/bin/env python3
"""Gymnasium wrapper around the committed Godot RaceTrainingBridge protocol."""
from __future__ import annotations

import fcntl
import json
import os
import queue
import shutil
import subprocess
import threading
from pathlib import Path

import gymnasium as gym
import numpy as np
from gymnasium import spaces

import pilot

REWARD_REVISION = "roadstorm.reward.m4b2_spike.v1"
ROOT = Path(__file__).resolve().parents[2]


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
                    or self.hello.get("decision_ticks") != 12 or self.hello.get("tick_rate_hz") != 60):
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
                 scenario_family: str = "", scenario_difficulty: str = "") -> None:
        super().__init__()
        self.observation_space = spaces.Box(-1.0, 1.0, shape=(64,), dtype=np.float32)
        self.action_space = spaces.Box(-1.0, 1.0, shape=(4,), dtype=np.float32)
        self.bridge = BridgeProcess(project, godot, timeout)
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
        if style_inputs is not None and (len(style_inputs) != 2
                or any(not np.isfinite(style_inputs)) or any(abs(value) > 1 for value in style_inputs)):
            raise BridgeError("style inputs must be two finite values in [-1,1]")
        self.style = style
        self.style_inputs = style_inputs
        self.scenario_family = scenario_family
        self.scenario_difficulty = scenario_difficulty
        self.step_count = 0
        self.elapsed_seconds = 0.0
        self.last_observation: dict = {}

    def _observation(self, response: dict) -> np.ndarray:
        obs = response.get("observation")
        try:
            pilot.validate_observation(obs, "bridge observation")
        except pilot.CorpusError as error:
            raise BridgeError(str(error)) from error
        if obs["normalization"]["coefficients_revision"] != "ai_shared_v1_norm":
            raise BridgeError("unexpected bridge normalization")
        vector = np.asarray(obs["feature_vector"], dtype=np.float32)
        if not np.isfinite(vector).all():
            raise BridgeError("nonfinite bridge observation")
        if self.style_inputs is not None:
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
        response = self.bridge.request("reset", seed=self.episode_seed,
                                       scenario_family=self.scenario_family,
                                       scenario_difficulty=self.scenario_difficulty)
        if response.get("elapsed_ticks") != 0 or response.get("terminated") or response.get("truncated"):
            raise BridgeError(f"invalid reset response: {response}")
        observation = self._observation(response)
        info = {"episode_seed": self.episode_seed, "state_digest": response.get("state_digest"),
                "scenario_family": response.get("scenario_family", ""),
                "scenario_difficulty": response.get("scenario_difficulty", "")}
        self._assert_scenario(info, response)
        return observation, info

    def step(self, action):
        if self.max_episode_steps is not None and self.step_count >= self.max_episode_steps:
            raise BridgeError("step after time limit; reset required")
        array = np.asarray(action, dtype=np.float32)
        if array.shape != (4,) or not np.isfinite(array).all() or np.any(np.abs(array) > 1):
            raise BridgeError("invalid action shape/range")
        response = self.bridge.request("step", action=array.tolist())
        reward = response.get("reward")
        if type(reward) not in (float, int) or not np.isfinite(reward):
            raise BridgeError(f"invalid bridge reward: {response}")
        consumed = response.get("consumed_ticks")
        if type(consumed) is not int or not 1 <= consumed <= 12:
            raise BridgeError(f"invalid consumed tick budget: {response}")
        if response.get("reward_revision") != REWARD_REVISION:
            raise BridgeError("reward revision changed")
        terminated = response.get("terminated")
        truncated = response.get("truncated")
        if type(terminated) is not bool or type(truncated) is not bool:
            raise BridgeError("invalid terminal flags")
        self.step_count += 1
        if not terminated and not truncated and self.max_episode_steps is not None and self.step_count >= self.max_episode_steps:
            truncated = True
        info = {"episode_seed": self.episode_seed, "consumed_ticks": consumed, "elapsed_ticks": response.get("elapsed_ticks"),
                "termination_reason": response.get("termination_reason"),
                "time_limit_truncated": truncated and not response.get("truncated"),
                "reward_details": response.get("reward_details"),
                "state_digest": response.get("state_digest"),
                "participant_terminal_semantics": "participant_finish_terminates; benchmark_or_optional_guard_truncates",
                "participant_finished": response.get("participant_finished", False),
                "scenario_family": self.scenario_family, "scenario_difficulty": self.scenario_difficulty,
                "style": self.style, "style_inputs": self.style_inputs}
        self._assert_scenario(info, response)
        return self._observation(response), float(reward), terminated, truncated, info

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
