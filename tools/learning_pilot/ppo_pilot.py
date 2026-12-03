#!/usr/bin/env python3
"""Bounded PPO feasibility pilot through the committed headless Godot bridge.

Development-only. This is not Surge/Switch, tactical acceptance or M4B completion.

Modes:

- ``legacy``: historical fixed raw-control runs (``--style none|surge|switch``).
- ``probe``: the plan section 3.5 no-optimization 512-decision initialization probe.
- ``curriculum``: one preregistered M4B iteration 3 seed (1811 or 1812).
- ``dry-run``: no-optimization end-to-end check (real resets for both styles, a
  few real policy decisions, export parity and one real midpoint intent matrix).

Conditioned modes (probe, curriculum, dry-run) refuse a dirty or non-git source,
require the exact ``--source-commit`` and an absolute ``--deadline-unix``, and
write only below ``work/`` or outside the repository. A frozen child is bound
instead by ``--frozen-archive`` and ``--frozen-archive-sha256``: the tree it
runs from must be exactly that verified archive of the commit, and its intent
matrices run from the same archive bytes. ``iteration3.py`` is the
single launch orchestrator; see ``ITERATION3.md``.

Exit codes (``ExitCode``): 0 pass; 2 usage; 70 internal error; 71 provenance
refused (dirty/non-git source, commit mismatch, probe record or Classic
reference mismatch); 72 output collision or unsafe output path; 75 BC transfer
refused; 76 probe gate failed; 77 midpoint validation gate failed; 78 absolute
deadline reached (partial, inconclusive); 79 immediate abort (section 9.1);
80 online stop rule; 81 final validation gate failed; 82 shared evaluation
budget exhausted; 83 evaluation evidence invalid or runner failure; 84 dry-run
check failed.
"""
from __future__ import annotations

import argparse
from collections import Counter
from datetime import datetime, timezone
from enum import IntEnum, unique
import hashlib
import json
import math
import os
import shutil
import signal
import subprocess
import sys
import time
from pathlib import Path

import numpy as np
import torch
from stable_baselines3 import PPO
from stable_baselines3.common.callbacks import BaseCallback
from stable_baselines3.common.distributions import SquashedDiagGaussianDistribution
from stable_baselines3.common.policies import ActorCriticPolicy
from torch import nn

import pilot
from bridge_env import BridgeError, PreparedProject, RaceBridgeEnv
from frozen_source import ARCHIVE_KIND, bind_child
from iteration3 import SourceRefused, source_identity
from pilot import Actor
from style_env import STYLE_PATH, V2_REWARD_REVISION, CurriculumTrainingEnv, StyleTrainingEnv, training_scenarios
from curriculum import CurriculumError, TRAINING_DECISIONS, TRAINING_SEEDS
from training_callbacks import (EXPORT_PARITY_LIMIT, IMMEDIATE_ABORT_CATEGORIES, PREREGISTERED_SEEDS,
                                SEED_PASSED_STATUS, VALIDATION_MANIFEST_SHA256, ExportParityError,
                                PostUpdateCheckpoints, ValidationGateFailure, atomic_json, early_stop,
                                episode_stop, is_commit, is_sha256, late_stop, matrix_gate_failures,
                                matrix_schema_failures, recovery_stop, validation_hard_gates)

ROOT = Path(__file__).resolve().parents[2]
PPO_MODEL_SCHEMA = "roadstorm.learning_pilot.actor.ppo.v1"
PROBE_RECORD_SCHEMA = "roadstorm.learning_pilot.initialization_probe.v2"
DRY_RUN_SCHEMA = "roadstorm.m4b3.dry_run.v1"
DEFAULT_STEPS = 512
DEFAULT_WALL_CAP = 300.0
PROBE_DECISIONS = 512
ROLLOUT_DECISIONS = 128
TRANSFER_BC_ACTOR_SHA256 = "131ecf06c37fe5d0c7707188b7b15bec250b5aeda3ec4310711d82f04b826278"
VALIDATION_MANIFEST = Path(__file__).with_name("m4b_validation_v2.json")
INTENT_MATRIX_RUNNER = ROOT / "tools/learning_eval_lab/run_intent_matrix.sh"
PARITY_OBSERVATIONS = 10000
PARITY_SEED = 20261203
# A matrix call is not started with less than this much budget or deadline left.
MIN_MATRIX_SECONDS = 30.0
CONDITIONED_MODES = ("probe", "curriculum", "dry-run")


@unique
class ExitCode(IntEnum):
    OK = 0
    USAGE = 2
    INTERNAL_ERROR = 70
    PROVENANCE_REFUSED = 71
    OUTPUT_REFUSED = 72
    TRANSFER_REFUSED = 75
    PROBE_GATE_FAILED = 76
    MIDPOINT_VALIDATION_FAILED = 77
    DEADLINE_REACHED = 78
    IMMEDIATE_ABORT = 79
    ONLINE_STOP = 80
    FINAL_VALIDATION_FAILED = 81
    EVALUATION_BUDGET_EXHAUSTED = 82
    EVALUATION_ERROR = 83
    DRY_RUN_FAILED = 84


class TransferError(ValueError):
    pass


class ProvenanceError(RuntimeError):
    pass


class OutputRefused(RuntimeError):
    pass


class InitializationProbeError(RuntimeError):
    def __init__(self, result: dict) -> None:
        super().__init__("; ".join(result["failures"]))
        self.result = result


class TrainingValidationError(RuntimeError):
    """Evaluation evidence is absent, malformed or not bound to the actor."""


class EvaluationBudgetExhausted(RuntimeError):
    pass


class DeadlineReached(BaseException):
    """Absolute deadline. BaseException so broad per-episode handlers cannot absorb it."""


# Historical name kept for the legacy wall cap.
WallCapReached = DeadlineReached


def utc_now() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ")


def classify_immediate_error(error: BaseException) -> str:
    """Map a section 9.1 refusal to its category.

    Only the message head is inspected: bridge messages may embed a response
    object whose keys (for example ``observation_layout_revision``) would
    otherwise be mistaken for the cause.
    """
    message = str(error).lower().split("{", 1)[0]
    if "leak" in message:
        return "seed_leakage"
    if "reward" in message and "revision" in message:
        return "reward_revision_mismatch"
    # Before the generic component check: "nonfinite ... reward component x" is a nonfinite reward.
    if "nonfinite" in message or "invalid bridge reward" in message or "reward scalar" in message:
        return "nonfinite_observation" if "observation" in message else "nonfinite_reward"
    if "component" in message and any(word in message for word in ("unknown", "unexpected", "unweighted")):
        return "unknown_reward_component"
    if "component" in message:
        return "reward_component_contract"
    if "manifest" in message or "realized" in message:
        return "manifest_mismatch"
    if "schema" in message or "layout" in message or "normalization" in message \
            or ("mismatch" in message and ("observation" in message or "style" in message)):
        return "schema_revision_mismatch"
    return "worker_failure"


def tensor_checksum(state: dict) -> str:
    rows = [{"name": name, "shape": list(tensor.shape), "values": tensor.flatten().tolist()}
            for name, tensor in state.items()]
    return hashlib.sha256(json.dumps(rows, sort_keys=True, separators=(",", ":"),
                                     allow_nan=False).encode()).hexdigest()


def transfer_bc_actor(policy: PilotPolicy, model_path: Path, *,
                       expected_sha256: str | None = None) -> dict:
    """Shape-check and copy only actor tensors; critic and optimizer stay newly initialized."""
    source_sha256 = pilot.sha256(model_path)
    if expected_sha256 is not None and source_sha256 != expected_sha256:
        raise TransferError(f"BC actor SHA-256 mismatch: expected {expected_sha256}, got {source_sha256}")
    model = json.loads(model_path.read_text())
    if model.get("schema") != pilot.MODEL_SCHEMA:
        raise TransferError(f"BC actor schema mismatch: {model.get('schema')}")
    try:
        tensors = {item["name"]: torch.tensor(item["values"], dtype=torch.float32).reshape(item["shape"])
                   for item in model.get("tensors", [])}
    except (KeyError, RuntimeError, TypeError, ValueError) as error:
        raise TransferError(f"BC actor tensor encoding/shape mismatch: {error}") from error
    expected = policy.actor.state_dict()
    if set(tensors) != set(expected):
        raise TransferError(f"BC actor tensor names mismatch: expected {sorted(expected)}, got {sorted(tensors)}")
    for name, tensor in tensors.items():
        if tensor.shape != expected[name].shape:
            raise TransferError(f"BC actor shape mismatch at {name}: {tensor.shape} != {expected[name].shape}")
        if not torch.isfinite(tensor).all():
            raise TransferError(f"BC actor contains nonfinite values at {name}")
    canonical = json.dumps(model["tensors"], sort_keys=True, separators=(",", ":"), allow_nan=False).encode()
    if hashlib.sha256(canonical).hexdigest() != model.get("checksum"):
        raise TransferError("BC actor checksum mismatch")
    critic_before = tensor_checksum(policy.critic.state_dict())
    optimizer_before = len(policy.optimizer.state)
    if optimizer_before != 0:
        raise TransferError("optimizer is not newly initialized")
    policy.actor.load_state_dict(tensors, strict=True)
    if tensor_checksum(policy.critic.state_dict()) != critic_before or len(policy.optimizer.state) != 0:
        raise TransferError("transfer changed critic or optimizer")
    return {"source": str(model_path), "source_sha256": source_sha256,
            "expected_sha256": expected_sha256,
            "tensor_count": len(tensors), "parameter_count": sum(t.numel() for t in tensors.values()),
            "actor_checksum": tensor_checksum(policy.actor.state_dict()),
            "critic_checksum_before_after": critic_before, "optimizer_state_entries": 0,
            "strict_shape_and_name_check": True, "critic_newly_initialized": True}


class PilotPolicy(ActorCriticPolicy):
    """Exact BC actor architecture plus a separate 64-32-32-1 critic.

    A tanh-squashed diagonal Gaussian maps the actor's linear output to [-1,1].
    Only its deterministic mean is exported. Exploration log-std is not exported.
    ``forward`` returns SB3's three values: actions, values and log-probabilities.
    """

    def __init__(self, *args, **kwargs) -> None:
        super().__init__(*args, **kwargs)
        self.actor = Actor()
        self.critic = nn.Sequential(nn.Linear(64, 32), nn.Tanh(), nn.Linear(32, 32), nn.Tanh(),
                                    nn.Linear(32, 1))
        self.log_std = nn.Parameter(torch.zeros(4))
        self.action_dist = SquashedDiagGaussianDistribution(action_dim=4)
        self.optimizer = self.optimizer_class(self.parameters(), lr=args[2](1),
                                              **self.optimizer_kwargs)

    def _distribution(self, obs: torch.Tensor):
        return self.action_dist.proba_distribution(self.actor(obs), self.log_std)

    def forward(self, obs: torch.Tensor, deterministic: bool = False):
        distribution = self._distribution(obs)
        actions = distribution.get_actions(deterministic=deterministic)
        return actions, self.critic(obs), distribution.log_prob(actions)

    def evaluate_actions(self, obs: torch.Tensor, actions: torch.Tensor):
        distribution = self._distribution(obs)
        return self.critic(obs), distribution.log_prob(actions), distribution.entropy()


def policy_action(policy: PilotPolicy, observation) -> np.ndarray:
    """Deterministic no-gradient action through the real three-value forward."""
    tensor = torch.as_tensor(np.asarray(observation, dtype=np.float32)).unsqueeze(0)
    with torch.no_grad():
        actions, _values, _log_probabilities = policy.forward(tensor, deterministic=True)
    return actions[0].cpu().numpy()


class SeamPPO(PPO):
    """PPO whose ``post_update`` hook runs immediately after each optimizer update.

    SB3 invokes step callbacks before the last transition of a rollout is
    optimized, so a step-callback checkpoint labelled n reflects n-128 optimized
    decisions. This hook instead sees the policy after ``train()`` has consumed
    all ``num_timesteps`` decisions; at the final seam nothing changes it later.
    """

    def __init__(self, *args, post_update=None, **kwargs) -> None:
        self.post_update = post_update
        self.updates_completed = 0
        self.optimized_decisions = 0
        super().__init__(*args, **kwargs)

    def train(self) -> None:
        super().train()
        self.updates_completed += 1
        self.optimized_decisions = int(self.num_timesteps)
        if self.post_update is not None:
            self.post_update(self)


def make_ppo(env, *, seed: int, learning_rate: float, model_class=PPO, **kwargs) -> PPO:
    return model_class(PilotPolicy, env, n_steps=ROLLOUT_DECISIONS, batch_size=64, n_epochs=4, gamma=0.99,
                       gae_lambda=0.95, clip_range=0.2, ent_coef=0.0, vf_coef=0.5, max_grad_norm=0.5,
                       learning_rate=learning_rate, seed=seed, device="cpu", verbose=0, **kwargs)


class CurveCallback(BaseCallback):
    """Deadline, learning-curve and section 9.1 online stop rules.

    The >10 recovery rule is applied to the active episode after every decision,
    not only to completed episodes.
    """

    def __init__(self, deadline: float, env: CurriculumTrainingEnv | None = None,
                 clock=time.monotonic) -> None:
        super().__init__()
        self.deadline = deadline
        self.clock = clock
        self.env = env
        self.wall_cap_hit = False
        self.total_reward = 0.0
        self.curve = []
        self.episodes = []
        self.optimized_decision_steps = 0
        self.online_stop_reasons: list[str] = []
        self.immediate_reasons: list[str] = []
        self._processed_completed = 0

    def _online_stop_reasons(self) -> list[str]:
        if self.env is None:
            return []
        reasons = []
        all_completed = list(getattr(self.env, "completed_episode_records", []))
        records = all_completed[self._processed_completed:]
        self._processed_completed += len(records)
        for record in records:
            reasons.extend(episode_stop(record, stage=record.get("stage"),
                                        immediate_flags=record.get("immediate_flags", {})))
            if record.get("environment_error"):
                reasons.append("environment_error")
        active = getattr(self.env, "active_episode_record", None)
        if active is not None:
            reasons.extend(recovery_stop([active]))
        early = [row for row in all_completed if row.get("stage") in ("A", "B")]
        late = [row for row in all_completed if row.get("stage") in ("C", "D")]
        reasons.extend(early_stop(early))
        reasons.extend(late_stop(late))
        reasons.extend(recovery_stop(late, late=True))
        return sorted(set(reasons))

    def _on_step(self) -> bool:
        rewards = self.locals.get("rewards") if hasattr(self, "locals") else None
        if rewards is not None:
            self.total_reward += float(rewards[0].item())
        if self.clock() >= self.deadline:
            self.wall_cap_hit = True
            raise DeadlineReached("training deadline reached")
        reasons = self._online_stop_reasons()
        self.immediate_reasons = sorted({reason for reason in reasons if reason in IMMEDIATE_ABORT_CATEGORIES})
        self.online_stop_reasons = sorted({reason for reason in reasons if reason not in IMMEDIATE_ABORT_CATEGORIES})
        if reasons:
            return False
        if self.n_calls % ROLLOUT_DECISIONS == 0:
            self.optimized_decision_steps = int(self.num_timesteps)
            episodes = list(getattr(self.model, "ep_info_buffer", []))
            prior_reward = float(sum(item["rollout_reward"] for item in self.curve))
            started = getattr(self, "training_started", self.clock())
            self.curve.append({"decision_steps": int(self.num_timesteps), "rollout_reward": self.total_reward - prior_reward,
                               "mean_episode_reward": float(np.mean([e["r"] for e in episodes])) if episodes else None,
                               "episodes_completed": len(episodes), "elapsed_seconds": self.clock() - started})
        for episode in getattr(self.model, "ep_info_buffer", []):
            item = dict(episode)
            if item not in self.episodes:
                self.episodes.append(item)
        return True


def check_deadline(deadline: float | None, label: str, clock=time.monotonic) -> None:
    if deadline is not None and clock() >= deadline:
        raise DeadlineReached(f"{label} deadline reached")


def run_initialization_probe(model: PPO, env: CurriculumTrainingEnv, *, decisions: int = 64,
                             deadline: float | None = None, clock=time.monotonic) -> dict:
    """Apply the exact section 3.5 gates to eight no-optimization episodes.

    Actions come from the real policy's deterministic three-value forward. The
    loop is timed to measure v2 decisions per second for the section 3.7
    projection. A deadline raises ``DeadlineReached`` rather than a refusal.
    """
    if decisions != 64:
        raise ValueError("initialization probe is exactly eight episodes of 64 decisions")
    optimizer_before = len(model.policy.optimizer.state)
    rows = []
    failures = []
    refusal_counts = Counter()
    one_hot_failures = 0
    clusters = Counter()
    started = clock()
    for index in range(8):
        expected_style = "surge" if index % 4 < 2 else "switch"
        expected_inputs = [1, 0] if expected_style == "surge" else [0, 1]
        recoveries = 0
        completed = 0
        terminated = False
        truncated = False
        event_rows: list[dict] = []
        refusals = 0
        info: dict = {}
        check_deadline(deadline, "probe", clock)
        try:
            observation, info = env.reset()
            if info.get("style") != expected_style or info.get("style_inputs") != expected_inputs:
                one_hot_failures += 1
            while completed < decisions:
                check_deadline(deadline, "probe", clock)
                vector = np.asarray(observation, dtype=np.float32)
                if vector.shape != (64,) or not np.isfinite(vector).all():
                    refusal_counts["nonfinite"] += 1
                    refusals += 1
                    break
                if vector[60:62].tolist() != expected_inputs:
                    one_hot_failures += 1
                array = policy_action(model.policy, vector)
                if array.shape != (4,) or not np.isfinite(array).all() or np.any(np.abs(array) > 1):
                    refusal_counts["schema"] += 1
                    refusals += 1
                    break
                observation, _, terminated, truncated, step_info = env.step(array)
                completed += 1
                if step_info.get("style") != expected_style or step_info.get("style_inputs") != expected_inputs:
                    one_hot_failures += 1
                intent = step_info.get("intent")
                if not isinstance(intent, dict) or intent.get("decode_revision") != "roadstorm.intent_action.v2":
                    refusal_counts["decode"] += 1
                    refusals += 1
                if step_info.get("refusal") or int(step_info.get("refusals", 0)) > 0:
                    refusal_counts["decode"] += 1
                    refusals += 1
                if step_info.get("environment_error"):
                    refusal_counts["schema"] += 1
                    refusals += 1
                recoveries += int(step_info.get("ego_recovery_events", 0))
                if "recovery_events" in step_info:
                    event_rows = list(step_info["recovery_events"])
                if terminated or truncated:
                    break
        except Exception as error:
            refusals += 1
            message = str(error).lower()
            category = "nonfinite" if "nonfinite" in message else ("decode" if "decode" in message or "intent" in message else "schema")
            refusal_counts[category] += 1
            info = dict(info)
            info.setdefault("error", str(error)[:2000])
        rows.append({"episode": index, "style": info.get("style"), "decisions": completed,
                     "recoveries": recoveries, "recovery_events": event_rows,
                     "refusals": refusals, "terminated": terminated, "truncated": truncated,
                     **({"error": info["error"]} if "error" in info else {})})
        if len(event_rows) != recoveries:
            failures.append(f"episode_{index}_recovery_event_count")
        for event in event_rows:
            if not isinstance(event, dict) or not {"course_revision", "difficulty", "station_m"} <= set(event):
                failures.append(f"episode_{index}_recovery_event_schema")
                continue
            station = float(event["station_m"])
            if not math.isfinite(station):
                failures.append(f"episode_{index}_recovery_event_nonfinite")
                continue
            clusters[(str(event["course_revision"]), str(event["difficulty"]), math.floor(station / 100.0))] += 1
    loop_seconds = clock() - started
    if len(model.policy.optimizer.state) != optimizer_before:
        raise RuntimeError("initialization probe changed optimizer state")
    style_counts = Counter(row["style"] for row in rows)
    mean_recoveries = float(np.mean([row["recoveries"] for row in rows]))
    max_recoveries = max(row["recoveries"] for row in rows)
    reaching = sum(row["decisions"] == 64 for row in rows)
    total_decisions = sum(row["decisions"] for row in rows)
    if sum(refusal_counts.values()):
        failures.append("probe_refusals")
    if one_hot_failures or style_counts != Counter({"surge": 4, "switch": 4}):
        failures.append("exact_one_hot_styles")
    if mean_recoveries > 2.0:
        failures.append("mean_recoveries_over_2")
    if max_recoveries > 5:
        failures.append("episode_recoveries_over_5")
    if any(count >= 3 for count in clusters.values()):
        failures.append("route_bin_cluster")
    if reaching < 6:
        failures.append("fewer_than_6_episodes_reaching_64")
    result = {"schema": "roadstorm.learning_pilot.initialization_probe.v1", "pass": not failures,
              "failures": sorted(set(failures)), "rows": rows,
              "decisions": total_decisions,
              "mean_recoveries": mean_recoveries, "max_recoveries": max_recoveries,
              "episodes_reaching_64": reaching, "style_counts": dict(style_counts),
              "one_hot_failures": one_hot_failures, "refusal_counts": dict(refusal_counts),
              "route_bin_clusters": [{"course_revision": key[0], "difficulty": key[1],
                                        "route_bin": key[2], "events": count}
                                       for key, count in sorted(clusters.items())],
              "optimizer_state_entries_before_after": optimizer_before,
              "timing": {"probe_loop_seconds": loop_seconds,
                         "decisions_per_second": total_decisions / loop_seconds if loop_seconds > 0 else None,
                         "includes": "eight bridge resets and every policy forward/bridge step_intent round trip"}}
    if failures:
        raise InitializationProbeError(result)
    return result


def export_ppo_actor(policy: PilotPolicy, path: Path, *,
                       model_schema: str = PPO_MODEL_SCHEMA) -> dict:
    if model_schema not in (PPO_MODEL_SCHEMA, pilot.INTENT_MODEL_SCHEMA):
        raise ValueError("unsupported PPO actor schema")
    document = pilot.export_actor(policy.actor, path, model_schema=model_schema, output_activation="tanh")
    document["distribution"] = {"training": "tanh_squashed_diagonal_gaussian",
                                "inference": "deterministic_mean", "exported_log_std": False}
    pilot.write_json(path, document)
    return document


def export_parity_error(policy: PilotPolicy, document: dict, *, seed: int = PARITY_SEED,
                        count: int = PARITY_OBSERVATIONS) -> float:
    """Maximum absolute deterministic-mean error between torch and the exported JSON."""
    observations = np.random.default_rng(seed).uniform(-1, 1, (count, 64)).astype(np.float32)
    with torch.no_grad():
        reference = policy._distribution(torch.from_numpy(observations)).mode().numpy()
    numeric = pilot.numpy_inference(document, observations)
    return float(np.max(np.abs(reference - numeric)))


def validate_intent_matrix_manifest(path: Path = VALIDATION_MANIFEST, *, root: Path | None = None) -> dict:
    """Recompute the committed 27-row subset from the full 81-row validation split."""
    path = Path(path)
    root = Path(root or ROOT)
    document = json.loads(path.read_text())
    if document.get("schema") != "roadstorm.learning_validation.m4b3.v1":
        raise TrainingValidationError("validation manifest schema mismatch")
    manifest_sha256 = document.get("manifest_sha256")
    unsigned = dict(document)
    unsigned.pop("manifest_sha256", None)
    canonical = json.dumps(unsigned, sort_keys=True, separators=(",", ":"), allow_nan=False).encode()
    if hashlib.sha256(canonical).hexdigest() != manifest_sha256:
        raise TrainingValidationError("validation manifest SHA-256 mismatch")
    source = root / document["source"]["path"]
    metadata = root / document["metadata"]["path"]
    if pilot.sha256(source) != document["source"]["sha256"]:
        raise TrainingValidationError("validation source SHA-256 mismatch")
    if pilot.sha256(metadata) != document["metadata"]["sha256"]:
        raise TrainingValidationError("validation metadata SHA-256 mismatch")
    families = document["selection_rule"]["family_order"]
    difficulties = document["selection_rule"]["difficulty_order"]
    personalities = document["selection_rule"]["personality_order"]
    groups: dict[tuple[int, str, str], dict[str, dict]] = {}
    transitions = 0
    with source.open() as stream:
        for line in stream:
            if not line.strip():
                continue
            row = json.loads(line)
            transitions += 1
            key = (int(row["scenario_seed"]), str(row["scenario_family"]), str(row["difficulty"]))
            groups.setdefault(key, {})[str(row["personality"])] = row
    full_scenario_count = sum(len(personalities) for personalities in groups.values())
    if transitions != document["source_transition_count"] or full_scenario_count != document["source_scenario_count"]:
        raise TrainingValidationError("validation source count mismatch")
    full_ids = []
    midpoint_ids = []
    for family_index, family in enumerate(families):
        for difficulty_index, difficulty in enumerate(difficulties):
            seeds = sorted(seed for seed, found_family, found_difficulty in groups
                           if found_family == family and found_difficulty == difficulty)
            if len(seeds) != 3:
                raise TrainingValidationError("validation matrix requires three seeds per family/difficulty")
            for seed in seeds:
                found = groups[(seed, family, difficulty)]
                if set(found) != set(personalities):
                    raise TrainingValidationError("validation matrix requires all three personalities")
                for personality in personalities:
                    full_ids.append(f"{seed}/{family}/{difficulty}/{personality}")
                personality = personalities[(family_index + difficulty_index) % len(personalities)]
                midpoint_ids.append(f"{seed}/{family}/{difficulty}/{personality}")
    if len(full_ids) != 81 or len(midpoint_ids) != 27:
        raise TrainingValidationError("validation matrix row count mismatch")
    if document.get("expected_ids") != midpoint_ids:
        raise TrainingValidationError("validation midpoint ID selection/order mismatch")
    scenario_ids = [row.get("id") for row in document.get("scenarios", [])]
    if scenario_ids != midpoint_ids:
        raise TrainingValidationError("validation manifest scenarios do not match exact midpoint subset")
    for row in document["scenarios"]:
        expected = row["id"]
        seed, family, difficulty, personality = expected.split("/")
        if (int(row["seed"]) != int(seed) or row["family"] != family
                or row["difficulty"] != difficulty or row["personality"] != personality):
            raise TrainingValidationError("validation scenario metadata mismatch")
        if row["personality_index"] != personalities.index(personality):
            raise TrainingValidationError("validation personality rule mismatch")
    for field in ("family", "difficulty", "personality"):
        counts = Counter(str(row[field]) for row in document["scenarios"])
        if counts != Counter({name: 9 for name in (families if field == "family" else difficulties if field == "difficulty" else personalities)}):
            raise TrainingValidationError(f"validation midpoint {field} count mismatch")
    return {"manifest_sha256": manifest_sha256, "source_sha256": document["source"]["sha256"],
            "metadata_sha256": document["metadata"]["sha256"], "midpoint_ids": midpoint_ids,
            "final_ids": full_ids}


def run_bounded(command: list[str], timeout: float, *, cwd: Path | None = None) -> dict:
    """Run a command in its own process group and kill the whole group on timeout.

    ``subprocess.run(timeout=...)`` would kill only the shell, leaving its
    ``timeout``/Godot grandchildren running past the deadline.
    """
    started = time.monotonic()
    process = subprocess.Popen(command, cwd=cwd, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                               start_new_session=True)
    timed_out = False
    try:
        stdout, stderr = process.communicate(timeout=max(timeout, 0.001))
    except subprocess.TimeoutExpired:
        timed_out = True
        _kill_group(process)
        stdout, stderr = process.communicate()
    except BaseException:
        _kill_group(process)
        process.communicate()
        raise
    return {"returncode": process.returncode, "stdout": stdout, "stderr": stderr,
            "timed_out": timed_out, "wall_seconds": time.monotonic() - started}


def _kill_group(process: subprocess.Popen) -> None:
    for sig, grace in ((signal.SIGTERM, 5.0), (signal.SIGKILL, 5.0)):
        try:
            os.killpg(process.pid, sig)
        except ProcessLookupError:
            return
        try:
            process.wait(timeout=grace)
            return
        except subprocess.TimeoutExpired:
            continue


class MatrixTimeout(RuntimeError):
    def __init__(self, outer_wall_seconds: float) -> None:
        super().__init__(f"intent matrix killed at its timeout after {outer_wall_seconds:.1f}s")
        self.outer_wall_seconds = outer_wall_seconds


def frozen_matrix_arguments(binding: dict) -> dict:
    """Matrix runner arguments that bind a frozen child's matrices to its archive."""
    if binding.get("snapshot_kind") != ARCHIVE_KIND:
        return {}
    return {"frozen_archive": Path(binding["archive_path"]),
            "frozen_archive_sha256": binding["archive_sha256"]}


def run_intent_matrix(actor_path: Path, matrix: str, output_path: Path, *, project: Path,
                      godot: str, timeout: float, source_commit: str,
                      classic: dict | None = None, stage_dir: Path | None = None,
                      log_path: Path | None = None, runner: Path = INTENT_MATRIX_RUNNER,
                      require_clean_source: bool = True, frozen_archive: Path | None = None,
                      frozen_archive_sha256: str | None = None) -> dict:
    """Run one real I1 matrix and refuse any result that is not valid, bound evidence.

    ``classic`` applies only to final matrices (I2): ``{"mode": "out", "path"}``
    runs Classic once and writes its 81-row result; ``{"mode": "reference",
    "path", "sha256"}`` reuses a verified earlier result. Midpoints run no Classic.
    ``frozen_archive`` with its SHA-256 makes the runner stage exactly those
    bytes (no working-tree overlay) and refuses a result from any other archive.
    """
    if matrix not in ("midpoint", "final"):
        raise ValueError("matrix must be midpoint or final")
    if not is_commit(source_commit):
        raise ValueError("matrix runs require the exact 40-hex source commit")
    if (matrix == "final") != (classic is not None):
        raise ValueError("final matrices require exactly one Classic mode; midpoint matrices accept none")
    if (frozen_archive is None) != (frozen_archive_sha256 is None):
        raise ValueError("a frozen matrix requires --frozen-archive and its SHA-256 together")
    actor_path = Path(actor_path).resolve()
    output_path = Path(output_path).resolve()
    output_path.parent.mkdir(parents=True, exist_ok=True)
    actor_sha256 = pilot.sha256(actor_path)
    command = [str(runner), "--project", str(Path(project).resolve()), "--godot", godot,
               "--intent-actor", str(actor_path), "--matrix", matrix, "--output", str(output_path),
               "--timeout", str(max(1, int(timeout))), "--no-lock", "--source-commit", source_commit]
    if frozen_archive is not None:
        command += ["--source-archive", str(Path(frozen_archive).resolve()),
                    "--source-archive-sha256", frozen_archive_sha256]
    if stage_dir is not None:
        command += ["--stage-dir", str(Path(stage_dir).resolve())]
    if log_path is not None:
        command += ["--log", str(Path(log_path).resolve())]
    if classic is not None:
        if classic.get("mode") == "out":
            command += ["--classic-out", str(Path(classic["path"]).resolve())]
        elif classic.get("mode") == "reference" and is_sha256(classic.get("sha256")):
            reference = Path(classic["path"]).resolve()
            if pilot.sha256(reference) != classic["sha256"]:
                raise TrainingValidationError("Classic reference SHA-256 mismatch before matrix run")
            command += ["--classic-reference", str(reference), "--classic-reference-sha256", classic["sha256"]]
        else:
            raise ValueError("classic must be {'mode':'out','path'} or {'mode':'reference','path','sha256'}")
    completed = run_bounded(command, timeout)
    if completed["timed_out"]:
        raise MatrixTimeout(completed["wall_seconds"])
    tail = f"{completed['stdout'][-2000:]} {completed['stderr'][-2000:]}"
    if not output_path.is_file():
        raise TrainingValidationError(f"intent matrix runner produced no result (rc={completed['returncode']}): {tail}")
    try:
        result = json.loads(output_path.read_text())
    except (OSError, ValueError) as error:
        raise TrainingValidationError(f"intent matrix result is invalid JSON: {error}") from error
    schema = matrix_schema_failures(result, matrix, source_commit=source_commit, actor_sha256=actor_sha256,
                                    require_clean_source=require_clean_source)
    if frozen_archive_sha256 is not None and result.get("source_archive_sha256") != frozen_archive_sha256:
        schema.append("matrix_schema:source_archive_mismatch")
    if schema:
        raise TrainingValidationError(f"intent matrix evidence invalid: {schema[:20]}")
    if completed["returncode"] not in (0, 1) or ((completed["returncode"] == 0) != (result.get("pass") is True)):
        raise TrainingValidationError(f"intent matrix runner failed unexpectedly: rc={completed['returncode']}: {tail}")
    record = {"matrix": matrix, "path": str(output_path), "sha256": pilot.sha256(output_path),
              "wall_seconds": float(result["wall_seconds"]), "outer_wall_seconds": completed["wall_seconds"],
              "rows_executed": result["rows_executed"], "classic_rows_executed": result["classic_rows_executed"],
              "producer_pass": result["pass"], "runner_returncode": completed["returncode"]}
    if classic is not None:
        classic_path = Path(classic["path"]).resolve()
        if not classic_path.is_file():
            raise TrainingValidationError("final matrix did not leave its Classic result")
        record["classic"] = {"mode": classic["mode"], "path": str(classic_path), "sha256": pilot.sha256(classic_path)}
        if classic["mode"] == "out" and result["classic_rows_executed"] != 81:
            raise TrainingValidationError("classic-out final matrix did not run the 81 Classic rows")
        if classic["mode"] == "reference" and (result["classic_rows_executed"] != 0
                                               or record["classic"]["sha256"] != classic["sha256"]):
            raise TrainingValidationError("classic-reference final matrix reran Classic or changed the reference")
    result["evaluation_record"] = record
    return result


class EvaluationBudget:
    """Shared evaluation seconds (plan section 2.2) plus the absolute seed deadline.

    The charge is the I1 ``wall_seconds`` measured inside each matrix run; a
    killed run is charged its outer wall time because it left no measurement.
    """

    def __init__(self, seconds_available: float, deadline: float | None, clock=time.monotonic) -> None:
        if not math.isfinite(seconds_available) or seconds_available < 0:
            raise ValueError("evaluation budget must be finite and nonnegative")
        self.available = float(seconds_available)
        self.deadline = deadline
        self.clock = clock
        self.charged = 0.0
        self.outer_charged = 0.0
        self.records: list[dict] = []

    def remaining(self) -> float:
        return self.available - self.charged

    def timeout(self) -> tuple[float, str]:
        budget = self.remaining()
        deadline = math.inf if self.deadline is None else self.deadline - self.clock()
        return (budget, "evaluation_budget") if budget <= deadline else (deadline, "deadline")

    def charge(self, record: dict) -> None:
        self.charged += float(record["wall_seconds"])
        self.outer_charged += float(record["outer_wall_seconds"])
        self.records.append(record)

    def summary(self) -> dict:
        return {"available_seconds": self.available, "i1_wall_seconds_charged": self.charged,
                "outer_wall_seconds": self.outer_charged, "remaining_seconds": self.remaining(),
                "calls": self.records}


def bounded_matrix(budget: EvaluationBudget, actor_path: Path, matrix: str, output_path: Path, **kwargs) -> dict:
    timeout, limit = budget.timeout()
    if timeout < MIN_MATRIX_SECONDS:
        if limit == "deadline":
            raise DeadlineReached(f"no time left for the {matrix} matrix")
        raise EvaluationBudgetExhausted(f"shared evaluation budget exhausted before the {matrix} matrix")
    try:
        result = run_intent_matrix(actor_path, matrix, output_path, timeout=timeout, **kwargs)
    except MatrixTimeout as error:
        budget.charge({"matrix": matrix, "wall_seconds": error.outer_wall_seconds,
                       "outer_wall_seconds": error.outer_wall_seconds, "killed": True, "limit": limit})
        if limit == "deadline":
            raise DeadlineReached(f"{matrix} matrix killed at the seed deadline") from error
        raise EvaluationBudgetExhausted(f"{matrix} matrix killed at the evaluation budget") from error
    budget.charge(result["evaluation_record"])
    if budget.remaining() < 0:
        raise EvaluationBudgetExhausted(f"{matrix} matrix exceeded the shared evaluation budget")
    return result


def export_checkpoint_intent_actor(policy: PilotPolicy, checkpoint_path: Path, actor_path: Path) -> dict:
    checkpoint = torch.load(Path(checkpoint_path), map_location="cpu", weights_only=True)
    state = checkpoint.get("policy") if isinstance(checkpoint, dict) else None
    if not isinstance(state, dict):
        raise TrainingValidationError("checkpoint has no policy state dict")
    current = policy.state_dict()
    if set(state) != set(current) or any(not torch.equal(state[name], current[name]) for name in state):
        raise TrainingValidationError("checkpoint policy does not match callback model")
    return export_ppo_actor(policy, actor_path, model_schema=pilot.INTENT_MODEL_SCHEMA)


def make_matrix_validator(output_dir: Path, *, project: Path, godot: str, source_commit: str,
                          budget: EvaluationBudget, classic: dict, matrix_runner=bounded_matrix,
                          stage_dir: Path | None = None, frozen: dict | None = None) -> callable:
    """Matrix supplier for the post-update seam. Gates are recomputed in Python."""
    output_dir = Path(output_dir)
    frozen = dict(frozen or {})
    manifest = validate_intent_matrix_manifest(root=Path(project))

    def validate(count: int, checkpoint_path: Path, actor_path: Path) -> dict:
        if count not in (4096, TRAINING_DECISIONS):
            raise ValueError("validation is required only at midpoint and final seams")
        matrix = "midpoint" if count == 4096 else "final"
        result_path = output_dir / f"intent-matrix-{count}.json"
        result = matrix_runner(budget, actor_path, matrix, result_path, project=project, godot=godot,
                               source_commit=source_commit, classic=classic if matrix == "final" else None,
                               stage_dir=stage_dir, log_path=output_dir / f"intent-matrix-{count}.log", **frozen)
        result = json.loads(json.dumps(result, sort_keys=True, allow_nan=False))
        actor_sha256 = pilot.sha256(actor_path)
        if result.get("actor_sha256") != actor_sha256:
            raise TrainingValidationError("matrix result actor hash differs from exported checkpoint actor")
        python_failures = matrix_gate_failures(result, matrix)
        result.update({"actor_path": str(Path(actor_path).resolve()), "actor_sha256": actor_sha256,
                       "checkpoint_path": str(Path(checkpoint_path).resolve()),
                       "checkpoint_sha256": pilot.sha256(checkpoint_path),
                       "matrix_path": str(result_path.resolve()), "matrix_sha256": pilot.sha256(result_path),
                       "manifest_sha256": manifest["manifest_sha256"], "producer_pass": result.get("pass"),
                       "python_gate_failures": python_failures})
        # The seam stops on either the producer's or the recomputed verdict.
        result["pass"] = result["producer_pass"] is True and not python_failures
        if not result["pass"]:
            result["failures"] = sorted(set(list(result.get("failures") or []) + python_failures))
        return result
    return validate


def _within(path: Path, parent: Path) -> bool:
    try:
        path.resolve().relative_to(parent.resolve())
        return True
    except ValueError:
        return False


def prepare_output(output: Path, *, conditioned: bool) -> Path:
    """Conditioned modes write only into a fresh directory below work/ or outside the repo."""
    output = Path(output).resolve()
    if conditioned:
        if _within(output, ROOT) and not _within(output, ROOT / "work"):
            raise OutputRefused(f"conditioned outputs must be below {ROOT / 'work'} or outside the repository: {output}")
        if output.exists() and (not output.is_dir() or any(output.iterdir())):
            raise OutputRefused(f"output directory is not empty; refusing to overwrite another run: {output}")
    output.mkdir(parents=True, exist_ok=True)
    return output


def load_probe_record(path: Path, expected_sha256: str, source_commit: str) -> dict:
    """Training depends on a passing probe from the same frozen source (plan 3.5)."""
    if not path or not Path(path).is_file() or not is_sha256(expected_sha256):
        raise ProvenanceError("curriculum requires --probe-record and --probe-record-sha256")
    actual = pilot.sha256(Path(path))
    if actual != expected_sha256:
        raise ProvenanceError(f"probe record SHA-256 mismatch: {actual}")
    document = json.loads(Path(path).read_text())
    if document.get("schema") != PROBE_RECORD_SCHEMA or document.get("status") != "probe_passed" \
            or not isinstance(document.get("probe"), dict) or document["probe"].get("pass") is not True:
        raise ProvenanceError("probe record is not a passing v2 initialization probe")
    if document.get("source", {}).get("source_commit") != source_commit:
        raise ProvenanceError("probe record was produced from a different source commit")
    if document.get("initialization", {}).get("source_sha256") != TRANSFER_BC_ACTOR_SHA256:
        raise ProvenanceError("probe record did not use the pinned BC actor")
    return {"path": str(Path(path).resolve()), "sha256": actual, "probe": document["probe"],
            "timing": document.get("timing"), "initialization": document.get("initialization")}


def to_monotonic(deadline_unix: float) -> float:
    return time.monotonic() + (deadline_unix - time.time())


def _install_termination_handler() -> None:
    def handler(signum, frame):
        del frame
        raise DeadlineReached(f"terminated by signal {signum}")
    signal.signal(signal.SIGTERM, handler)


def source_hashes(bc_actor: Path) -> dict:
    paths = [Path(__file__), Path(__file__).with_name("bridge_env.py"), Path(__file__).with_name("style_env.py"),
             Path(__file__).with_name("curriculum.py"), Path(__file__).with_name("training_callbacks.py"),
             Path(__file__).with_name("iteration3.py"), Path(__file__).with_name("bridge_transport.gd"),
             Path(__file__).with_name("pilot.py"), VALIDATION_MANIFEST, INTENT_MATRIX_RUNNER,
             INTENT_MATRIX_RUNNER.with_name("validate_intent_matrix.gd"),
             INTENT_MATRIX_RUNNER.with_name("learning_eval_lab.gd"), STYLE_PATH,
             ROOT / "src/learning/race_training_bridge.gd", ROOT / "src/learning/roadstormer_policy.gd",
             ROOT / "src/learning/roadstormer_inference.gd", ROOT / "src/learning/roadstormer_intent.gd",
             ROOT / "src/race/race_simulation.gd", ROOT / "src/race/classic_planner.gd", bc_actor]
    return {str(path.resolve().relative_to(ROOT)) if _within(path, ROOT) else str(path): pilot.sha256(path)
            for path in paths if path.is_file()}


def bridge_record(env) -> dict | None:
    if env is None:
        return None
    hello = env.unwrapped.bridge.hello
    return {"protocol": hello["protocol"], "reward_revision": hello["reward_revision"],
            "intent_reward_revision": hello.get("intent_reward_revision"),
            "observation_layout": hello["observation_layout"], "requests": env.unwrapped.bridge.requests,
            "network_listener": False, "engine": "4.7.2.stable.official.ed1daf0bf"}


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--mode", choices=("legacy", *CONDITIONED_MODES), default="legacy",
                        help="legacy preserves fixed raw style runs; probe/curriculum/dry-run use intent v2")
    parser.add_argument("--output", type=Path, default=None,
                        help="default: work/learning-pilot/<mode>-seed-<seed> (never tracked artifacts)")
    parser.add_argument("--steps", type=int, default=None)
    parser.add_argument("--wall-cap-seconds", type=float, default=None, help="legacy mode only")
    parser.add_argument("--seed", type=int, default=1729)
    parser.add_argument("--max-episode-steps", type=int, default=None,
                        help="optional legacy decision guard; default is full participant episodes")
    parser.add_argument("--learning-rate", type=float, default=3e-4)
    parser.add_argument("--godot", default="godot")
    parser.add_argument("--work", type=Path, default=None,
                        help="bridge staging directory; conditioned default is <output>/bridge-work")
    parser.add_argument("--bc-actor", type=Path, default=Path(__file__).with_name("artifacts") / "actor.json")
    parser.add_argument("--style", choices=("none", "surge", "switch"), default="none")
    parser.add_argument("--check-only", action="store_true", help="legacy: bridge reset/replay/checker without PPO")
    parser.add_argument("--validate-transfer-only", action="store_true", help="shape-check BC transfer without launching Godot")
    parser.add_argument("--actor-schema", choices=("legacy", "intent-v2"), default=None,
                        help="export schema; conditioned modes always use intent-v2")
    parser.add_argument("--source-commit", default=None, help="conditioned modes: exact HEAD commit to bind")
    parser.add_argument("--deadline-unix", type=float, default=None,
                        help="conditioned modes: absolute deadline (seconds since the epoch)")
    parser.add_argument("--evaluation-budget-seconds", type=float, default=None,
                        help="curriculum/dry-run: remaining shared evaluation seconds")
    parser.add_argument("--probe-record", type=Path, default=None, help="curriculum: passing probe record")
    parser.add_argument("--probe-record-sha256", default=None)
    parser.add_argument("--classic-out", type=Path, default=None,
                        help="curriculum: run the final Classic matrix once and write it here")
    parser.add_argument("--classic-reference", type=Path, default=None,
                        help="curriculum: reuse a verified final Classic result")
    parser.add_argument("--classic-reference-sha256", default=None)
    parser.add_argument("--stage-dir", type=Path, default=None, help="intent matrix runner stage directory")
    parser.add_argument("--dry-run-decisions", type=int, default=4,
                        help="dry-run: real policy decisions per style")
    parser.add_argument("--allow-unfrozen-source", action="store_true",
                        help="dry-run only: permit a dirty working tree at the bound commit (recorded)")
    parser.add_argument("--frozen-archive", type=Path, default=None,
                        help="conditioned modes: verified git-archive tar of --source-commit this tree must be")
    parser.add_argument("--frozen-archive-sha256", default=None, help="SHA-256 of --frozen-archive")
    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    conditioned = args.mode in CONDITIONED_MODES
    if args.learning_rate <= 0 or (args.max_episode_steps is not None and args.max_episode_steps < 1):
        parser.error("learning rate and episode cap must be positive")
    if not args.bc_actor.is_file():
        parser.error(f"BC actor is absent: {args.bc_actor}; run pilot.py first")
    if args.validate_transfer_only:
        from gymnasium import spaces
        policy = PilotPolicy(spaces.Box(-1, 1, shape=(64,), dtype=np.float32),
                             spaces.Box(-1, 1, shape=(4,), dtype=np.float32),
                             lambda _: args.learning_rate)
        transfer = transfer_bc_actor(policy, args.bc_actor,
                                     expected_sha256=TRANSFER_BC_ACTOR_SHA256 if conditioned else None)
        print(json.dumps({"pass": True, "transfer": transfer}))
        return ExitCode.OK
    if args.output is None:
        args.output = ROOT / "work" / "learning-pilot" / f"{args.mode}-seed-{args.seed}"
    if not conditioned:
        return run_legacy(args, parser)
    if args.actor_schema == "legacy":
        parser.error("conditioned modes require intent-v2 actor export")
    if args.seed not in PREREGISTERED_SEEDS:
        parser.error("probe/curriculum/dry-run require preregistered seed 1811 or 1812")
    if args.style != "none" or args.max_episode_steps is not None or args.check_only:
        parser.error("conditioned modes refuse --style, --max-episode-steps and --check-only")
    if args.wall_cap_seconds is not None:
        parser.error("conditioned modes use the absolute --deadline-unix, not --wall-cap-seconds")
    if args.deadline_unix is None or not math.isfinite(args.deadline_unix):
        parser.error("conditioned modes require --deadline-unix")
    expected_steps = {"probe": PROBE_DECISIONS, "curriculum": TRAINING_DECISIONS}.get(args.mode)
    if args.steps is None:
        args.steps = expected_steps
    if args.steps != expected_steps:
        parser.error(f"{args.mode} requires --steps {expected_steps}")
    if args.allow_unfrozen_source and args.mode != "dry-run":
        parser.error("--allow-unfrozen-source is accepted only by --mode dry-run")
    if (args.frozen_archive is None) != (args.frozen_archive_sha256 is None):
        parser.error("--frozen-archive and --frozen-archive-sha256 are required together")
    if args.frozen_archive is not None and args.allow_unfrozen_source:
        parser.error("--frozen-archive binds a frozen snapshot; it cannot combine with --allow-unfrozen-source")
    if args.mode in ("curriculum", "dry-run"):
        if args.evaluation_budget_seconds is None or not math.isfinite(args.evaluation_budget_seconds) \
                or args.evaluation_budget_seconds < 0:
            parser.error(f"{args.mode} requires a finite --evaluation-budget-seconds")
    if args.mode == "curriculum":
        if (args.classic_out is None) == (args.classic_reference is None):
            parser.error("curriculum requires exactly one of --classic-out or --classic-reference")
        if args.classic_reference is not None and not is_sha256(args.classic_reference_sha256):
            parser.error("--classic-reference requires --classic-reference-sha256")
    elif args.classic_out is not None or args.classic_reference is not None:
        parser.error("Classic flags apply only to curriculum final matrices")
    if args.mode == "dry-run" and not 1 <= args.dry_run_decisions <= 64:
        parser.error("--dry-run-decisions must be in [1,64]")
    return run_conditioned(args)


def run_conditioned(args) -> int:
    """Shared envelope: provenance, output, deadline, summary on every outcome."""
    started_unix = time.time()
    started = time.monotonic()
    deadline = to_monotonic(args.deadline_unix)
    _install_termination_handler()
    try:
        if args.frozen_archive is not None:
            binding = bind_child(ROOT, args.frozen_archive, args.frozen_archive_sha256, args.source_commit)
        else:
            binding = source_identity(ROOT, args.source_commit,
                                      allow_unfrozen=args.mode == "dry-run" and args.allow_unfrozen_source)
        probe_record = None
        classic = None
        if args.mode == "curriculum":
            probe_record = load_probe_record(args.probe_record, args.probe_record_sha256, args.source_commit)
            if args.classic_reference is not None:
                if pilot.sha256(args.classic_reference) != args.classic_reference_sha256:
                    raise ProvenanceError("Classic reference SHA-256 mismatch")
                classic = {"mode": "reference", "path": str(args.classic_reference.resolve()),
                           "sha256": args.classic_reference_sha256}
            else:
                if args.classic_out.exists():
                    raise OutputRefused(f"Classic output already exists: {args.classic_out}")
                classic = {"mode": "out", "path": str(args.classic_out.resolve())}
        args.output = prepare_output(args.output, conditioned=True)
    except (ProvenanceError, SourceRefused) as error:
        print(f"PPO_PROVENANCE_REFUSED: {error}", file=sys.stderr)
        return ExitCode.PROVENANCE_REFUSED
    except OutputRefused as error:
        print(f"PPO_OUTPUT_REFUSED: {error}", file=sys.stderr)
        return ExitCode.OUTPUT_REFUSED
    if args.work is None:
        args.work = args.output / "bridge-work"
    torch.manual_seed(args.seed)
    torch.use_deterministic_algorithms(True)
    torch.set_num_threads(1)
    context = {"args": args, "binding": binding, "started_unix": started_unix, "started": started,
               "deadline": deadline, "probe_record": probe_record, "classic": classic}
    handler = {"probe": _probe, "curriculum": _curriculum, "dry-run": _dry_run}[args.mode]
    return handler(context)


def _common_record(context: dict, *, status: str, exit_code: int, stop_reason: str) -> dict:
    args = context["args"]
    return {"mode": args.mode, "seed": args.seed, "status": status, "exit_code": int(exit_code),
            "stop_reason": stop_reason, "source": context["binding"],
            "started_utc": datetime.fromtimestamp(context["started_unix"], timezone.utc).isoformat(),
            "finished_utc": utc_now(), "deadline_unix": args.deadline_unix,
            "total_wall_seconds": time.monotonic() - context["started"],
            "hardware": pilot.hardware_record(), "lock_sha256": pilot.sha256(Path(__file__).with_name("requirements.lock")),
            "source_sha256": source_hashes(args.bc_actor),
            "m4b_acceptance_claim": False}


def _open_environment(args, seed: int):
    args.work.mkdir(parents=True, exist_ok=True)
    prepared = PreparedProject(args.work, args.godot)
    try:
        raw = RaceBridgeEnv(prepared.project, args.godot, seed=seed, action_mode="intent",
                            style="surge", style_inputs=[1, 0])
    except BaseException:
        prepared.close()
        raise
    return prepared, CurriculumTrainingEnv(raw, seed)


def _probe(context: dict) -> int:
    args = context["args"]
    prepared = env = None
    probe = transfer = None
    status, code, stop = "probe_internal_error", ExitCode.INTERNAL_ERROR, "internal_error"
    error_text = ""
    setup_seconds = None
    try:
        prepared, env = _open_environment(args, args.seed)
        model = make_ppo(env, seed=args.seed, learning_rate=args.learning_rate)
        transfer = transfer_bc_actor(model.policy, args.bc_actor, expected_sha256=TRANSFER_BC_ACTOR_SHA256)
        setup_seconds = time.monotonic() - context["started"]
        try:
            probe = run_initialization_probe(model, env, deadline=context["deadline"])
            status, code, stop = "probe_passed", ExitCode.OK, "probe_complete"
        except InitializationProbeError as error:
            probe = error.result
            status, code, stop = "probe_gate_failed", ExitCode.PROBE_GATE_FAILED, "probe_gate_failure"
    except DeadlineReached as error:
        status, code, stop, error_text = "probe_deadline", ExitCode.DEADLINE_REACHED, "probe_deadline", str(error)
    except TransferError as error:
        status, code, stop, error_text = "probe_transfer_refused", ExitCode.TRANSFER_REFUSED, "transfer_refused", str(error)
    except (BridgeError, CurriculumError) as error:
        status, code, stop, error_text = "probe_immediate_abort", ExitCode.IMMEDIATE_ABORT, classify_immediate_error(error), str(error)
    except Exception as error:  # Recorded, never reported as success.
        error_text = f"{type(error).__name__}: {error}"
    finally:
        record = _common_record(context, status=status, exit_code=code, stop_reason=stop)
        timing = dict((probe or {}).get("timing") or {})
        timing["setup_seconds_before_probe"] = setup_seconds
        record.update({"schema": PROBE_RECORD_SCHEMA, "probe": probe, "initialization": transfer,
                       "timing": timing, "error": error_text, "no_optimization": True,
                       "consumed_decisions": (probe or {}).get("decisions", 0), "optimized_decisions": 0,
                       "realized_recipes": getattr(env, "realized_recipes", []), "bridge": bridge_record(env)})
        _close(env, prepared)
        atomic_json(args.output / "initialization_probe.json", record)
    print(json.dumps({"status": status, "exit_code": int(code), "stop_reason": stop,
                      "decisions": record["consumed_decisions"],
                      "decisions_per_second": timing.get("decisions_per_second")}, sort_keys=True))
    return code


def _close(env, prepared) -> None:
    try:
        if env is not None:
            env.close()
    finally:
        if prepared is not None:
            prepared.close()


def _curriculum(context: dict) -> int:
    args = context["args"]
    prepared = env = model = callback = seam = budget = transfer = None
    status, code, stop = "curriculum_seed_internal_error", ExitCode.INTERNAL_ERROR, "internal_error"
    error_text = ""
    immediate: list[str] = []
    gate_failures: list[str] = []
    training_started = None
    try:
        budget = EvaluationBudget(args.evaluation_budget_seconds, context["deadline"])
        prepared, env = _open_environment(args, args.seed)
        validator = make_matrix_validator(args.output, project=ROOT, godot=args.godot,
                                          source_commit=args.source_commit, budget=budget,
                                          classic=context["classic"], stage_dir=args.stage_dir,
                                          frozen=frozen_matrix_arguments(context["binding"]))
        seam = PostUpdateCheckpoints(args.output, exporter=export_checkpoint_intent_actor,
                                     parity=export_parity_error, validate=validator,
                                     before_checkpoint=lambda count: check_deadline(context["deadline"], "seed"))
        model = make_ppo(env, seed=args.seed, learning_rate=args.learning_rate, model_class=SeamPPO,
                         post_update=seam)
        transfer = transfer_bc_actor(model.policy, args.bc_actor, expected_sha256=TRANSFER_BC_ACTOR_SHA256)
        callback = CurveCallback(context["deadline"], env=env)
        training_started = time.monotonic()
        callback.training_started = training_started
        model.learn(total_timesteps=TRAINING_DECISIONS, callback=[callback], reset_num_timesteps=True)
        if callback.immediate_reasons:
            immediate = callback.immediate_reasons
            status, code, stop = "curriculum_seed_immediate_abort", ExitCode.IMMEDIATE_ABORT, "immediate_abort"
        elif callback.online_stop_reasons:
            status, code, stop = "curriculum_seed_online_stop", ExitCode.ONLINE_STOP, "online_stop"
        else:
            status, code, stop = _verify_completed_seed(args, model, seam, budget)
    except DeadlineReached as error:
        status, code, stop, error_text = "curriculum_seed_deadline_partial", ExitCode.DEADLINE_REACHED, "seed_deadline", str(error)
    except ValidationGateFailure as error:
        gate_failures = error.failures
        if error.matrix == "midpoint":
            status, code, stop = "curriculum_seed_midpoint_validation_failed", ExitCode.MIDPOINT_VALIDATION_FAILED, "midpoint_validation_failure"
        else:
            status, code, stop = "curriculum_seed_final_validation_failed", ExitCode.FINAL_VALIDATION_FAILED, "final_validation_failure"
    except ExportParityError as error:
        immediate = ["export_parity_exceeded"]
        status, code, stop, error_text = "curriculum_seed_immediate_abort", ExitCode.IMMEDIATE_ABORT, "immediate_abort", str(error)
    except (BridgeError, CurriculumError) as error:
        immediate = [classify_immediate_error(error)]
        status, code, stop, error_text = "curriculum_seed_immediate_abort", ExitCode.IMMEDIATE_ABORT, "immediate_abort", str(error)
    except EvaluationBudgetExhausted as error:
        status, code, stop, error_text = "curriculum_seed_evaluation_budget_exhausted", ExitCode.EVALUATION_BUDGET_EXHAUSTED, "evaluation_budget", str(error)
    except TrainingValidationError as error:
        status, code, stop, error_text = "curriculum_seed_evaluation_error", ExitCode.EVALUATION_ERROR, "evaluation_error", str(error)
    except TransferError as error:
        status, code, stop, error_text = "curriculum_seed_transfer_refused", ExitCode.TRANSFER_REFUSED, "transfer_refused", str(error)
    except Exception as error:  # Recorded with a summary, never reported as success.
        error_text = f"{type(error).__name__}: {error}"
    finally:
        record = _curriculum_record(context, status=status, code=code, stop=stop, error_text=error_text,
                                    immediate=immediate, gate_failures=gate_failures, env=env, model=model,
                                    callback=callback, seam=seam, budget=budget, transfer=transfer,
                                    training_started=training_started)
        _close(env, prepared)
        _write_seed_outputs(args, record)
    print(json.dumps({"status": record["status"], "exit_code": record["exit_code"], "stop_reason": record["stop_reason"],
                      "decision_steps_completed": record["decision_steps_completed"],
                      "optimized_decision_steps": record["optimized_decision_steps"],
                      "validated_actor_sha256": (record["validated_actor"] or {}).get("sha256"),
                      "evaluation_seconds": record["evaluation"]["i1_wall_seconds_charged"] if record["evaluation"] else None},
                     sort_keys=True))
    return record["exit_code"]


def _verify_completed_seed(args, model: SeamPPO, seam: PostUpdateCheckpoints, budget: EvaluationBudget):
    """A seed passes only with 8,192 optimized decisions and one validated actor."""
    if int(model.num_timesteps) != TRAINING_DECISIONS or model.optimized_decisions != TRAINING_DECISIONS:
        raise RuntimeError(f"learn ended at {model.num_timesteps}/{model.optimized_decisions} without a stop reason")
    actor = seam.validated_actor
    if actor is None or [row["decision_steps"] for row in seam.validations] != [4096, TRAINING_DECISIONS]:
        raise RuntimeError("final seam completed without a validated actor")
    checkpoint = torch.load(actor["checkpoint_path"], map_location="cpu", weights_only=True)["policy"]
    current = model.policy.state_dict()
    if set(checkpoint) != set(current) or any(not torch.equal(checkpoint[name], current[name]) for name in current):
        raise RuntimeError("policy changed after the validated final seam")
    for key, path in (("sha256", actor["path"]), ("checkpoint_sha256", actor["checkpoint_path"]),
                      ("final_matrix_sha256", actor["final_matrix_path"])):
        if pilot.sha256(Path(path)) != actor[key]:
            raise RuntimeError(f"validated artifact changed on disk: {path}")
    return SEED_PASSED_STATUS, ExitCode.OK, "decision_step_cap"


def _validation_document(args, seam: PostUpdateCheckpoints | None) -> dict | None:
    if seam is None:
        return None
    by_count = {row["decision_steps"]: row["result"] for row in seam.validations}
    if set(by_count) != {4096, TRAINING_DECISIONS}:
        return None
    return {"manifest_sha256": VALIDATION_MANIFEST_SHA256, "source_commit": args.source_commit,
            "midpoint": by_count[4096], "final": by_count[TRAINING_DECISIONS]}


def _curriculum_record(context, *, status, code, stop, error_text, immediate, gate_failures, env, model,
                       callback, seam, budget, transfer, training_started) -> dict:
    args = context["args"]
    validation_document = _validation_document(args, seam)
    validation_failures = []
    if validation_document is not None:
        try:
            validation_failures = validation_hard_gates(validation_document)
        except (KeyError, TypeError, ValueError) as error:
            validation_failures = [f"validation_schema:{error}"]
    if status == SEED_PASSED_STATUS and (validation_document is None or validation_failures):
        status, code, stop = "curriculum_seed_evaluation_error", ExitCode.EVALUATION_ERROR, "python_hard_gates"
        error_text = f"recomputed hard gates refused the validated seed: {validation_failures[:20]}"
    validated_actor = seam.validated_actor if seam is not None and status == SEED_PASSED_STATUS else None
    completed = int(model.num_timesteps) if model is not None else 0
    optimized = int(model.optimized_decisions) if isinstance(model, SeamPPO) else 0
    record = _common_record(context, status=status, exit_code=code, stop_reason=stop)
    record.update({
        "schema": "roadstorm.learning_pilot.ppo_summary.v2",
        "algorithm": "SB3 PPO with exact BC actor architecture and separate critic; post-update checkpoint seam",
        "error": error_text, "immediate_abort_reasons": immediate,
        "online_stop_reasons": callback.online_stop_reasons if callback else [],
        "validation_gate_failures": gate_failures,
        "decision_step_cap": TRAINING_DECISIONS, "decision_steps_completed": completed,
        "consumed_decisions": completed, "optimized_decision_steps": optimized,
        "unoptimized_decisions": completed - optimized,
        "updates_completed": int(getattr(model, "updates_completed", 0)) if model is not None else 0,
        "optimization_status": "completed" if completed == optimized == TRAINING_DECISIONS else "partial_unoptimized",
        "training_wall_seconds": time.monotonic() - training_started if training_started else None,
        "validated_actor": validated_actor,
        "checkpoints": seam.checkpoints if seam else [],
        "validation_callbacks": seam.validations if seam else [],
        "validation": {"complete": validation_document is not None,
                       "passed": status == SEED_PASSED_STATUS, "failures": sorted(set(validation_failures + gate_failures)),
                       "document": validation_document,
                       "sha256": hashlib.sha256(json.dumps(validation_document, sort_keys=True, separators=(",", ":"),
                                                           allow_nan=False).encode()).hexdigest()
                       if validation_document is not None else None},
        "evaluation": budget.summary() if budget else None,
        "classic": context["classic"], "probe_record": context["probe_record"],
        "initialization": transfer,
        "realized_recipes": getattr(env, "realized_recipes", []),
        "decision_events": getattr(env, "decision_events", []),
        "training": {"optimizer": "Adam", "learning_rate": args.learning_rate, "batch_size": 64, "n_epochs": 4,
                     "gamma": 0.99, "gae_lambda": 0.95, "clip_range": 0.2, "ent_coef": 0.0, "vf_coef": 0.5,
                     "max_grad_norm": 0.5, "rollout_decisions": ROLLOUT_DECISIONS, "dtype": "float32",
                     "device": "cpu", "threads": 1, "critic_architecture": [64, 32, 32, 1],
                     "distribution": "tanh_squashed_diagonal_gaussian",
                     "learning_curve": callback.curve if callback else [],
                     "episode_returns": callback.episodes if callback else [],
                     "completed_episode_records": getattr(env, "completed_episode_records", []),
                     "active_episode_record": getattr(env, "active_episode_record", None)},
        "termination_semantics": "participant finish terminates; benchmark tick cap truncates; actual terminal observation preserved; an episode ending exactly at 8,192 decisions does not open another",
        "bridge": bridge_record(env),
        "limitations": ["Bounded M4B iteration 3 pilot seed; tactical quality and M4B acceptance are not established",
                        "BC tensor transfer is an experimental v1 warm start, not v2 behavioral cloning",
                        "No Jolt collision fidelity; contact, heavy contact and lane reversal are unavailable",
                        "Single environment, one trainable slot; stock/loadout randomization deferred"],
    })
    return record


def _write_seed_outputs(args, record: dict) -> None:
    """Model card and summary always; actor.json only as a byte copy of the validated actor."""
    actor = record["validated_actor"]
    artifact_hashes = {}
    if actor is not None:
        destination = args.output / "actor.json"
        shutil.copyfile(actor["path"], destination)
        if pilot.sha256(destination) != actor["sha256"]:
            raise RuntimeError("actor.json copy differs from the validated actor")
        artifact_hashes["actor.json"] = actor["sha256"]
    probe = record.get("probe_record") or {}
    card = {"schema": "roadstorm.learning_pilot.ppo_model_card.v2", "status": record["status"],
            "seed": record["seed"], "stop_reason": record["stop_reason"], "exit_code": record["exit_code"],
            "validated_actor": actor, "model_sha256": actor["sha256"] if actor else None,
            "source": record["source"], "initialization": record["initialization"],
            "probe": {"record_sha256": probe.get("sha256"), "record_path": probe.get("path"),
                      "metrics": {key: (probe.get("probe") or {}).get(key) for key in
                                  ("decisions", "mean_recoveries", "max_recoveries", "episodes_reaching_64",
                                   "style_counts", "refusal_counts", "route_bin_clusters")},
                      "timing": probe.get("timing")} if probe else None,
            "decision_steps_completed": record["decision_steps_completed"],
            "optimized_decision_steps": record["optimized_decision_steps"],
            "validation": {key: record["validation"][key] for key in ("complete", "passed", "failures", "sha256")},
            "evaluation_seconds": (record["evaluation"] or {}).get("i1_wall_seconds_charged"),
            "architecture": {"layers": [64, 32, 32, 4], "parameter_count": 3268, "dtype": "float32"},
            "decode_revision": pilot.DECODE_REVISION, "observation_layout_revision": "ai_shared_v2",
            "normalization_revision": "ai_shared_v2_norm", "reward_revision": V2_REWARD_REVISION,
            "pace_parameterization": pilot.PACE_PARAMETERIZATION, "optimizer": record["training"],
            "bridge": record["bridge"], "hardware": record["hardware"], "source_sha256": record["source_sha256"],
            "limitations": record["limitations"], "m4b_acceptance_claim": False,
            "license": "Original project model/data artifacts CC0 to the extent the project holds rights; dependencies retain their own licenses."}
    artifact_hashes["model_card.json"] = atomic_json(args.output / "model_card.json", card)
    record["artifact_hashes"] = artifact_hashes
    atomic_json(args.output / "summary.json", record)


def _dry_run(context: dict) -> int:
    """Real no-optimization end-to-end check; every decision is recorded as consumption."""
    args = context["args"]
    prepared = env = transfer = None
    checks: dict[str, object] = {}
    failures: list[str] = []
    episodes: list[dict] = []
    matrix_record = None
    budget = EvaluationBudget(args.evaluation_budget_seconds, context["deadline"])
    status, code, stop, error_text = "dry_run_failed", ExitCode.DRY_RUN_FAILED, "dry_run_failure", ""
    decisions = 0
    loop_seconds = 0.0
    try:
        prepared, env = _open_environment(args, args.seed)
        model = make_ppo(env, seed=args.seed, learning_rate=args.learning_rate)
        transfer = transfer_bc_actor(model.policy, args.bc_actor, expected_sha256=TRANSFER_BC_ACTOR_SHA256)
        loop_started = time.monotonic()
        per_style = Counter()
        while min(per_style["surge"], per_style["switch"]) < args.dry_run_decisions:
            check_deadline(context["deadline"], "dry-run")
            if len(episodes) >= 8:
                failures.append("both_styles_not_reached_in_8_resets")
                break
            observation, info = env.reset()
            recipe = info.get("curriculum") or {}
            style = info.get("style")
            expected = [1, 0] if style == "surge" else [0, 1]
            episode = {"episode_index": recipe.get("episode_index"), "style": style,
                       "scenario_seed": recipe.get("scenario_seed"), "run_seed": recipe.get("seed"),
                       "family": recipe.get("family"), "difficulty": recipe.get("difficulty"),
                       "realized_recipe": info.get("realized_recipe"), "decisions": 0, "steps": []}
            episodes.append(episode)
            if style not in ("surge", "switch") or info.get("style_inputs") != expected \
                    or np.asarray(observation)[60:62].tolist() != expected:
                failures.append(f"reset_one_hot:{len(episodes) - 1}")
            if recipe.get("scenario_seed") not in TRAINING_SEEDS or recipe.get("scenario_seed") == recipe.get("seed"):
                failures.append(f"scenario_seed:{len(episodes) - 1}")
            if per_style[style] >= args.dry_run_decisions:
                continue
            while per_style[style] < args.dry_run_decisions:
                check_deadline(context["deadline"], "dry-run")
                action = policy_action(model.policy, observation)
                observation, reward, terminated, truncated, step_info = env.step(action)
                decisions += 1
                per_style[style] += 1
                episode["decisions"] += 1
                details = step_info.get("reward_details") or {}
                episode["steps"].append({"reward": reward, "reward_revision": details.get("revision"),
                                         "components": sorted((details.get("components") or {}).keys()),
                                         "decode_revision": (step_info.get("intent") or {}).get("decode_revision"),
                                         "style_inputs": step_info.get("style_inputs"),
                                         "terminated": terminated, "truncated": truncated})
                if details.get("revision") != V2_REWARD_REVISION:
                    failures.append("reward_revision")
                if (step_info.get("intent") or {}).get("decode_revision") != pilot.DECODE_REVISION:
                    failures.append("decode_revision")
                if np.asarray(observation)[60:62].tolist() != expected:
                    failures.append("step_one_hot")
                if terminated or truncated:
                    break
        loop_seconds = time.monotonic() - loop_started
        checks["styles_reached"] = dict(per_style)
        checks["optimizer_state_entries"] = len(model.policy.optimizer.state)
        if checks["optimizer_state_entries"]:
            failures.append("optimizer_state_changed")
        actor_path = args.output / "dry-run-intent-v2.json"
        document = export_ppo_actor(model.policy, actor_path, model_schema=pilot.INTENT_MODEL_SCHEMA)
        checks["export_parity_max_abs_error"] = export_parity_error(model.policy, document)
        if not checks["export_parity_max_abs_error"] <= EXPORT_PARITY_LIMIT:
            failures.append("export_parity")
        result = bounded_matrix(budget, actor_path, "midpoint", args.output / "dry-run-intent-matrix-midpoint.json",
                                project=ROOT, godot=args.godot, source_commit=args.source_commit,
                                stage_dir=args.stage_dir, log_path=args.output / "dry-run-intent-matrix-midpoint.log",
                                require_clean_source=context["binding"]["frozen"],
                                **frozen_matrix_arguments(context["binding"]))
        # Gate outcomes of the untrained actor are recorded, not required to pass.
        matrix_record = {**result["evaluation_record"],
                         "gate_failures": matrix_gate_failures(result, "midpoint"),
                         "personality_valid_rows": sum(row["personality_valid"] for style in result["styles"]
                                                       for row in style["rows"])}
        if matrix_record["personality_valid_rows"] != 54:
            failures.append("matrix_personality_validation")
        if not failures:
            status, code, stop = "dry_run_passed", ExitCode.OK, "dry_run_complete"
    except DeadlineReached as error:
        status, code, stop, error_text = "dry_run_deadline", ExitCode.DEADLINE_REACHED, "dry_run_deadline", str(error)
    except (BridgeError, CurriculumError) as error:
        failures.append(f"immediate:{classify_immediate_error(error)}")
        error_text = str(error)
    except (TrainingValidationError, EvaluationBudgetExhausted, TransferError) as error:
        failures.append(type(error).__name__)
        error_text = str(error)
    except Exception as error:
        status, code, stop = "dry_run_internal_error", ExitCode.INTERNAL_ERROR, "internal_error"
        error_text = f"{type(error).__name__}: {error}"
    finally:
        record = _common_record(context, status=status, exit_code=code, stop_reason=stop)
        record.update({"schema": DRY_RUN_SCHEMA, "check_only": True, "no_optimization": True,
                       "pass": code == ExitCode.OK, "failures": sorted(set(failures)), "error": error_text,
                       "consumed_decisions": decisions, "optimized_decisions": 0,
                       "decision_loop_seconds": loop_seconds,
                       "decisions_per_second": decisions / loop_seconds if loop_seconds > 0 else None,
                       "episodes": episodes, "checks": checks, "initialization": transfer,
                       "matrix": matrix_record, "evaluation": budget.summary(),
                       "realized_recipes": getattr(env, "realized_recipes", []), "bridge": bridge_record(env)})
        _close(env, prepared)
        atomic_json(args.output / "dry_run.json", record)
    print(json.dumps({"status": status, "exit_code": int(code), "failures": record["failures"],
                      "consumed_decisions": decisions, "evaluation_seconds": budget.charged}, sort_keys=True))
    return code


def run_legacy(args, parser) -> int:
    """Historical fixed raw-control path; unchanged semantics apart from the work/ default output."""
    if args.steps is None:
        args.steps = DEFAULT_STEPS
    if args.wall_cap_seconds is None:
        args.wall_cap_seconds = DEFAULT_WALL_CAP
    if args.steps < 128 or args.steps % 128:
        parser.error("--steps must be a positive multiple of 128")
    if args.wall_cap_seconds <= 0:
        parser.error("wall cap must be positive")
    if args.actor_schema == "intent-v2":
        parser.error("legacy mode exports the legacy PPO schema")
    if args.work is None:
        args.work = ROOT / "work"
    torch.manual_seed(args.seed)
    torch.use_deterministic_algorithms(True)
    torch.set_num_threads(1)
    started = time.perf_counter()
    args.work.mkdir(parents=True, exist_ok=True)
    prepared = PreparedProject(args.work, args.godot)
    env = None
    try:
        env = RaceBridgeEnv(prepared.project, args.godot, seed=args.seed,
                            max_episode_steps=args.max_episode_steps, action_mode="raw", style="none")
        style_config = None
        if args.style != "none":
            style_config = json.loads(STYLE_PATH.read_text())
            env = StyleTrainingEnv(env.unwrapped, args.style, training_scenarios(ROOT),
                                   style_config, args.max_episode_steps)
        if args.check_only:
            from gymnasium.utils.env_checker import check_env
            # Manifest resets intentionally ignore caller seeds; the generic
            # Gymnasium seed checker is therefore valid only on the raw bridge.
            check_env(env.unwrapped if isinstance(env, StyleTrainingEnv) else env, skip_render_check=True)
            observation, info = env.reset(seed=args.seed)
            result = env.step([0, 1, -1, -1])
            digest = result[4]["state_digest"]
            replay_digest = digest
            if not isinstance(env, StyleTrainingEnv):
                env.reset(seed=args.seed)
                replay = env.step([0, 1, -1, -1])
                if replay[4]["state_digest"] != digest or replay[0].tolist() != result[0].tolist():
                    raise RuntimeError("bridge deterministic replay failed")
                replay_digest = replay[4]["state_digest"]
            print(json.dumps({"pass": True, "checker": "gymnasium_0.29.1", "replay_digest": replay_digest,
                              "steps": 1, "reward": result[1],
                              "manifest_reset": isinstance(env, StyleTrainingEnv),
                              "wall_seconds": time.perf_counter() - started}))
            return ExitCode.OK
        model = make_ppo(env, seed=args.seed, learning_rate=args.learning_rate)
        transfer = transfer_bc_actor(model.policy, args.bc_actor)
        bc_summary_path = args.bc_actor.with_name("summary.json")
        if not bc_summary_path.is_file():
            raise RuntimeError(f"BC summary is absent: {bc_summary_path}")
        bc_summary = json.loads(bc_summary_path.read_text())
        bc_corpus = bc_summary["corpus"]
        transfer["bc_artifact"] = {
            "path": str(bc_summary_path.resolve().relative_to(ROOT)),
            "sha256": pilot.sha256(bc_summary_path), "revision": bc_summary["revision"],
            "corpus_sha256": bc_corpus["sha256"], "corpus_transitions": bc_corpus["transitions"],
            "decision_counts": bc_corpus["decision_counts"],
        }
        training_started = time.monotonic()
        callback = CurveCallback(training_started + args.wall_cap_seconds)
        callback.training_started = training_started
        stop_reason = "decision_step_cap"
        try:
            model.learn(total_timesteps=args.steps, callback=[callback], reset_num_timesteps=True)
        except WallCapReached:
            stop_reason = "wall_cap"
        training_wall = time.monotonic() - training_started
        completed_steps = int(model.num_timesteps)
        optimized_steps = callback.optimized_decision_steps
        if stop_reason != "decision_step_cap" and optimized_steps == completed_steps and optimized_steps > 0:
            optimized_steps -= 128
        # A wall cap shorter than the first rollout records zero trained steps,
        # not a fabricated learning sample. The transferred actor is still exportable.
        final_reward = callback.total_reward
        output = prepare_output(args.output, conditioned=False)
        model_path = output / "actor.json"
        exported = export_ppo_actor(model.policy, model_path, model_schema=PPO_MODEL_SCHEMA)
        rng = np.random.default_rng(args.seed)
        observations = rng.uniform(-1, 1, (10000, 64)).astype(np.float32)
        with torch.no_grad():
            reference = model.policy._distribution(torch.from_numpy(observations)).mode().numpy()
        numeric = pilot.numpy_inference(exported, observations)
        parity_error = float(np.max(np.abs(reference - numeric)))
        if not math.isfinite(parity_error) or parity_error > 1e-4:
            raise RuntimeError(f"export parity failed: {parity_error}")
        total_wall = time.perf_counter() - started
        source_paths = [Path(__file__), Path(__file__).with_name("bridge_env.py"),
                        Path(__file__).with_name("style_env.py"), Path(__file__).with_name("bridge_transport.gd"),
                        Path(__file__).with_name("pilot.py"), STYLE_PATH,
                        ROOT / "src/learning/race_training_bridge.gd", args.bc_actor, bc_summary_path, model_path]
        summary = {
            "schema": "roadstorm.learning_pilot.ppo_summary.v1",
            "status": "bounded_ppo_pilot_completed_not_m4b_acceptance",
            "algorithm": "SB3 PPO with exact BC actor architecture and separate critic",
            "seed": args.seed, "episode_seed": args.seed,
            "style": args.style, "style_inputs": style_config["styles"][args.style]["style_inputs"] if style_config else [0.0, 0.0],
            "style_definition_sha256": pilot.sha256(STYLE_PATH) if style_config else None,
            "training_scenarios": training_scenarios(ROOT) if style_config else [],
            "mode": args.mode, "decision_step_cap": args.steps, "decision_steps_completed": completed_steps,
            "optimized_decision_steps": optimized_steps,
            "final_reward": final_reward, "stop_reason": stop_reason,
            "wall_cap_seconds": args.wall_cap_seconds, "training_wall_seconds": training_wall,
            "total_wall_seconds": total_wall,
            "decision_steps_per_training_wall_second": completed_steps / training_wall,
            "rollout_decision_steps": 128, "episode_step_cap": args.max_episode_steps,
            "termination_semantics": "participant finish terminates; benchmark tick cap or explicit optional decision guard truncates; actual terminal observation preserved",
            "realized_scenarios": getattr(env, "realized_scenarios", []),
            "transport": "regular-file stdin spool with synchronous stdout JSONL responses; no network listener; frozen while optimizing",
            "bridge": bridge_record(env),
            "training": {"optimizer": "Adam", "learning_rate": args.learning_rate, "batch_size": 64,
                         "n_epochs": 4, "gamma": 0.99, "gae_lambda": 0.95, "clip_range": 0.2,
                         "ent_coef": 0.0, "vf_coef": 0.5, "max_grad_norm": 0.5,
                         "dtype": "float32", "device": "cpu", "threads": 1,
                         "critic_architecture": [64, 32, 32, 1],
                         "distribution": "tanh_squashed_diagonal_gaussian", "learning_curve": callback.curve,
                         "episode_returns": callback.episodes},
            "initialization": transfer,
            "export": {"model_schema": exported["schema"], "model_sha256": pilot.sha256(model_path),
                       "decode_revision": exported["decode_revision"],
                       "observation_layout_revision": exported["observation_layout_revision"],
                       "parameter_count": exported["architecture"]["parameter_count"],
                       "tensor_checksum": exported["checksum"],
                       "numpy_max_abs_error_10000_observations": parity_error,
                       "normalization": exported["normalization"], "action": exported["action"]},
            "hardware": pilot.hardware_record(), "revision": pilot.revision(ROOT),
            "reward_weighting": style_config["styles"][args.style] if style_config else None,
            "environment_record": "tools/learning_pilot/artifacts/environment.json",
            "lock_sha256": pilot.sha256(Path(__file__).with_name("requirements.lock")),
            "source_sha256": {path.name: pilot.sha256(path) for path in source_paths},
            "limitations": [f"BC initialization used {bc_corpus['transitions']} transitions with narrow decision coverage: "
                            + ", ".join(f"{name}={count}" for name, count in sorted(bc_corpus["decision_counts"].items())),
                            "Benchmark safety-cap truncation is not a participant finish",
                            "Observation semantics changed under ai_shared_v1; old actor parity/results are historical and require rerun",
                            "No Jolt collision fidelity; contact, heavy contact and several reward components unavailable",
                            "No grade/bank/yaw-rate/long lane-target history; several observation features are zeros",
                            "Single environment, one trainable slot, no curriculum randomization or opponent-mix rotation",
                            "No held-out tactical evaluation, style evaluation, completion or pace acceptance",
                            ("Bounded style-conditioned pilot; tactical quality and M4B acceptance are not established"
                             if style_config else "Not Surge or Switch; M4B acceptance is not met")],
        }
        card = {
            "schema": "roadstorm.learning_pilot.ppo_model_card.v1", "status": summary["status"],
            "style": summary["style"], "style_inputs": summary["style_inputs"],
            "style_definition_sha256": summary["style_definition_sha256"],
            "reward_weighting": summary["reward_weighting"],
            "training_scenarios": summary["training_scenarios"],
            "model_sha256": summary["export"]["model_sha256"], "initialization": transfer,
            "seed": args.seed, "decision_steps_completed": completed_steps, "final_reward": final_reward,
            "stop_reason": stop_reason, "optimized_decision_steps": optimized_steps,
            "training_wall_seconds": training_wall, "total_wall_seconds": total_wall,
            "hardware": summary["hardware"], "revision": summary["revision"],
            "architecture": exported["architecture"], "normalization": exported["normalization"],
            "action": exported["action"], "distribution": exported["distribution"],
            "decode_revision": exported["decode_revision"],
            "observation_layout_revision": exported["observation_layout_revision"],
            "optimizer": summary["training"], "bridge": summary["bridge"],
            "source_sha256": summary["source_sha256"], "limitations": summary["limitations"],
            "license": "Original project model/data artifacts CC0 to the extent the project holds rights; dependencies retain their own licenses.",
        }
        pilot.write_json(output / "model_card.json", card)
        summary["artifact_hashes"] = {name: pilot.sha256(output / name) for name in ("actor.json", "model_card.json")}
        pilot.write_json(output / "summary.json", summary)
        print(json.dumps({"status": summary["status"], "decision_steps": completed_steps,
                          "optimized_decision_steps": optimized_steps,
                          "final_reward": final_reward, "training_wall_seconds": training_wall,
                          "total_wall_seconds": total_wall, "stop_reason": stop_reason,
                          "actor_sha256": summary["export"]["model_sha256"],
                          "parity_error": parity_error}, sort_keys=True))
        return ExitCode.OK
    finally:
        if env is not None:
            env.close()
        prepared.close()


def pilot_root_work() -> Path:
    return ROOT / "work"


if __name__ == "__main__":
    try:
        raise SystemExit(int(main()))
    except TransferError as error:
        print(f"PPO_TRANSFER_REFUSED: {error}", file=sys.stderr)
        raise SystemExit(ExitCode.TRANSFER_REFUSED)
