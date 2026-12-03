#!/usr/bin/env python3
"""Bounded PPO feasibility pilot through the committed headless Godot bridge.

Development-only. This is not Surge/Switch, tactical acceptance or M4B completion.
"""
from __future__ import annotations

import argparse
from collections import Counter
import hashlib
import json
import math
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
from pilot import Actor
from style_env import STYLE_PATH, CurriculumTrainingEnv, StyleTrainingEnv, training_scenarios
from curriculum import CurriculumError, TRAINING_DECISIONS
from training_callbacks import (CheckpointValidationCallback, early_stop, episode_stop,
                                  late_stop, recovery_stop, validation_hard_gates)

PPO_MODEL_SCHEMA = "roadstorm.learning_pilot.actor.ppo.v1"
DEFAULT_STEPS = 512
DEFAULT_WALL_CAP = 300.0
TRANSFER_BC_ACTOR_SHA256 = "131ecf06c37fe5d0c7707188b7b15bec250b5aeda3ec4310711d82f04b826278"
VALIDATION_MANIFEST = Path(__file__).with_name("m4b_validation_v2.json")
INTENT_MATRIX_RUNNER = Path(__file__).resolve().parents[2] / "tools/learning_eval_lab/run_intent_matrix.sh"


class TransferError(ValueError):
    pass


class InitializationProbeError(RuntimeError):
    def __init__(self, result: dict) -> None:
        super().__init__("; ".join(result["failures"]))
        self.result = result


class TrainingValidationError(RuntimeError):
    pass


def classify_immediate_error(error: Exception) -> str:
    message = str(error).lower()
    if "seed" in message and "leak" in message:
        return "seed_leakage"
    if "manifest" in message or "realized" in message and "mismatch" in message:
        return "manifest_mismatch"
    if "schema" in message or "layout" in message or "normalization" in message:
        return "schema_revision_mismatch"
    if ("unknown" in message or "unweighted" in message) and "reward" in message and "component" in message:
        return "unknown_reward_component"
    if "reward" in message and "revision" in message:
        return "reward_revision_mismatch"
    if "nonfinite" in message or "invalid bridge reward" in message:
        return "nonfinite_observation" if "observation" in message else "nonfinite_reward"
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


class WallCapReached(Exception):
    pass


class CurveCallback(BaseCallback):
    def __init__(self, deadline: float, env: CurriculumTrainingEnv | None = None) -> None:
        super().__init__()
        self.deadline = deadline
        self.env = env
        self.wall_cap_hit = False
        self.total_reward = 0.0
        self.curve = []
        self.episodes = []
        self.optimized_decision_steps = 0
        self.online_stop_reasons: list[str] = []
        self._processed_completed = 0

    def _online_stop_reasons(self) -> list[str]:
        if self.env is None:
            return []
        records = list(getattr(self.env, "completed_episode_records", []))
        records = records[self._processed_completed:]
        self._processed_completed += len(records)
        if not records:
            return []
        reasons = []
        for record in records:
            reasons.extend(episode_stop(record, stage=record.get("stage"),
                                        immediate_flags=record.get("immediate_flags", {})))
            if record.get("environment_error"):
                reasons.append("environment_error")
        early = [row for row in getattr(self.env, "completed_episode_records", []) if row.get("stage") in ("A", "B")]
        late = [row for row in getattr(self.env, "completed_episode_records", []) if row.get("stage") in ("C", "D")]
        reasons.extend(early_stop(early))
        reasons.extend(late_stop(late))
        reasons.extend(recovery_stop(late, late=True))
        return sorted(set(reasons))

    def _on_step(self) -> bool:
        rewards = self.locals.get("rewards") if hasattr(self, "locals") else None
        if rewards is not None:
            self.total_reward += float(rewards[0].item())
        if time.perf_counter() >= self.deadline:
            self.wall_cap_hit = True
            raise WallCapReached
        self.online_stop_reasons = self._online_stop_reasons()
        if self.online_stop_reasons:
            return False
        if self.n_calls % 128 == 0:
            self.optimized_decision_steps = int(self.num_timesteps)
            episodes = list(getattr(self.model, "ep_info_buffer", []))
            prior_reward = float(sum(item["rollout_reward"] for item in self.curve))
            started = getattr(self, "training_started", time.perf_counter())
            self.curve.append({"decision_steps": int(self.num_timesteps), "rollout_reward": self.total_reward - prior_reward,
                               "mean_episode_reward": float(np.mean([e["r"] for e in episodes])) if episodes else None,
                               "episodes_completed": len(episodes), "elapsed_seconds": time.perf_counter() - started})
        for episode in getattr(self.model, "ep_info_buffer", []):
            item = dict(episode)
            if item not in self.episodes:
                self.episodes.append(item)
        return True


def run_initialization_probe(model: PPO, env: CurriculumTrainingEnv, *, decisions: int = 64) -> dict:
    """Apply the exact section 3.5 gates to eight no-optimization episodes."""
    if decisions != 64:
        raise ValueError("initialization probe is exactly eight episodes of 64 decisions")
    optimizer_before = len(model.policy.optimizer.state)
    rows = []
    failures = []
    refusal_counts = Counter()
    one_hot_failures = 0
    clusters = Counter()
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
        try:
            observation, info = env.reset()
            if info.get("style") != expected_style or info.get("style_inputs") != expected_inputs:
                one_hot_failures += 1
            while completed < decisions:
                vector = np.asarray(observation, dtype=np.float32)
                if vector.shape != (64,) or not np.isfinite(vector).all():
                    refusal_counts["nonfinite"] += 1
                    refusals += 1
                    break
                with torch.no_grad():
                    action, _ = model.policy.forward(torch.as_tensor(observation).unsqueeze(0), deterministic=True)
                array = action[0].numpy()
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
        rows.append({"episode": index, "style": info.get("style"), "decisions": completed,
                     "recoveries": recoveries, "recovery_events": event_rows,
                     "refusals": refusals, "terminated": terminated, "truncated": truncated})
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
    if len(model.policy.optimizer.state) != optimizer_before:
        raise RuntimeError("initialization probe changed optimizer state")
    style_counts = Counter(row["style"] for row in rows)
    mean_recoveries = float(np.mean([row["recoveries"] for row in rows]))
    max_recoveries = max(row["recoveries"] for row in rows)
    reaching = sum(row["decisions"] == 64 for row in rows)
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
              "decisions": sum(row["decisions"] for row in rows),
              "mean_recoveries": mean_recoveries, "max_recoveries": max_recoveries,
              "episodes_reaching_64": reaching, "style_counts": dict(style_counts),
              "one_hot_failures": one_hot_failures, "refusal_counts": dict(refusal_counts),
              "route_bin_clusters": [{"course_revision": key[0], "difficulty": key[1],
                                        "route_bin": key[2], "events": count}
                                       for key, count in sorted(clusters.items())],
              "optimizer_state_entries_before_after": optimizer_before}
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


def validate_intent_matrix_manifest(path: Path = VALIDATION_MANIFEST, *, root: Path | None = None) -> dict:
    """Recompute the committed 27-row subset from the full 81-row validation split."""
    path = Path(path)
    root = Path(root or Path(__file__).resolve().parents[2])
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


def run_intent_matrix(actor_path: Path, matrix: str, output_path: Path, *, project: Path,
                      godot: str, timeout: int = 1800) -> dict:
    if matrix not in ("midpoint", "final"):
        raise ValueError("matrix must be midpoint or final")
    actor_path = Path(actor_path).resolve()
    output_path = Path(output_path).resolve()
    output_path.parent.mkdir(parents=True, exist_ok=True)
    command = [str(INTENT_MATRIX_RUNNER), "--project", str(Path(project).resolve()),
               "--godot", godot, "--intent-actor", str(actor_path), "--matrix", matrix,
               "--output", str(output_path), "--timeout", str(timeout), "--no-lock"]
    completed = subprocess.run(command, text=True, capture_output=True, timeout=timeout + 60)
    if not output_path.is_file():
        raise TrainingValidationError(f"intent matrix runner produced no result: {completed.stdout[-2000:]} {completed.stderr[-2000:]}")
    try:
        result = json.loads(output_path.read_text())
    except (OSError, ValueError) as error:
        raise TrainingValidationError(f"intent matrix result is invalid JSON: {error}") from error
    expected_rows = 27 if matrix == "midpoint" else 81
    if result.get("matrix") != matrix or result.get("decision_steps") != (4096 if matrix == "midpoint" else 8192):
        raise TrainingValidationError("intent matrix result seam mismatch")
    if result.get("actor_sha256") != pilot.sha256(actor_path):
        raise TrainingValidationError("intent matrix actor SHA-256 mismatch")
    styles = result.get("styles", [])
    if sorted(row.get("style") for row in styles) != ["surge", "switch"]:
        raise TrainingValidationError("intent matrix requires exactly Surge and Switch")
    if any(len(row.get("rows", [])) != expected_rows for row in styles):
        raise TrainingValidationError(f"intent matrix requires exactly {expected_rows} rows per style")
    if completed.returncode not in (0, 1) or ((completed.returncode == 0) != (result.get("pass") is True)):
        raise TrainingValidationError(f"intent matrix runner failed unexpectedly: rc={completed.returncode}")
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


def make_checkpoint_validator(output_dir: Path, *, project: Path, godot: str, policy_getter,
                              matrix_runner=run_intent_matrix, exporter=export_checkpoint_intent_actor) -> callable:
    output_dir = Path(output_dir)
    manifest = validate_intent_matrix_manifest(root=Path(project))
    def validate(count: int, checkpoint_path: Path) -> dict:
        if count not in (4096, 8192):
            raise ValueError("validation is required only at midpoint and final seams")
        matrix = "midpoint" if count == 4096 else "final"
        actor_path = output_dir / f"intent-v2-{count}.json"
        result_path = output_dir / f"intent-matrix-{count}.json"
        # The callback binds the live policy immediately before calling this supplier.
        policy = policy_getter()
        exporter(policy, checkpoint_path, actor_path)
        result = matrix_runner(actor_path, matrix, result_path, project=project, godot=godot)
        result = json.loads(json.dumps(result, sort_keys=True, allow_nan=False))
        actor_sha256 = pilot.sha256(actor_path)
        if result.get("actor_sha256") not in (None, actor_sha256):
            raise TrainingValidationError("matrix result actor hash differs from exported checkpoint actor")
        result.update({"actor_path": str(actor_path.resolve()), "actor_sha256": actor_sha256,
                       "checkpoint_path": str(Path(checkpoint_path).resolve()),
                       "checkpoint_sha256": pilot.sha256(checkpoint_path),
                       "matrix_path": str(result_path.resolve()), "matrix_sha256": pilot.sha256(result_path),
                       "manifest_sha256": manifest["manifest_sha256"]})
        return result
    return validate


class CurriculumCheckpointCallback(CheckpointValidationCallback):
    """Export every checkpoint and stop at a failed midpoint/final matrix."""
    def __init__(self, *args, actor_exporter=export_checkpoint_intent_actor, **kwargs) -> None:
        super().__init__(*args, **kwargs)
        self.actor_exporter = actor_exporter
        self.validation_failure = ""

    def _on_step(self) -> bool:
        checkpoint_count = len(self.checkpoints)
        validation_count = len(self.validations)
        allowed = super()._on_step()
        if self.actor_exporter is not None:
            for row in self.checkpoints[checkpoint_count:]:
                count = int(row["decision_steps"])
                actor_path = self.output_dir / f"intent-v2-{count}.json"
                self.actor_exporter(self.model.policy, Path(row["path"]), actor_path)
                row["actor_path"] = str(actor_path.resolve())
                row["actor_sha256"] = pilot.sha256(actor_path)
        if len(self.validations) > validation_count:
            result = self.validations[-1]["result"]
            if result.get("pass") is not True:
                self.validation_failure = str(self.validations[-1]["decision_steps"])
                return False
        return allowed


def seed_output_record(seed: int, actor_path: Path, checkpoint_callback: CheckpointValidationCallback | None) -> dict:
    checkpoints = {str(row["decision_steps"]): row["sha256"] for row in checkpoint_callback.checkpoints} \
        if checkpoint_callback else {}
    checkpoint_actors = {str(row["decision_steps"]): row.get("actor_sha256") for row in checkpoint_callback.checkpoints} \
        if checkpoint_callback else {}
    return {"seed": seed, "actor_sha256": pilot.sha256(actor_path),
            "checkpoint_sha256": checkpoints, "checkpoint_actor_sha256": checkpoint_actors,
            "validation_sha256": {str(row["decision_steps"]): row.get("validation_sha256")
                                  for row in checkpoint_callback.validations} if checkpoint_callback else {}}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=Path(__file__).with_name("artifacts") / "ppo")
    parser.add_argument("--steps", type=int, default=DEFAULT_STEPS)
    parser.add_argument("--wall-cap-seconds", type=float, default=DEFAULT_WALL_CAP)
    parser.add_argument("--seed", type=int, default=1729)
    parser.add_argument("--max-episode-steps", type=int, default=None,
                        help="optional decision guard; default is full participant episodes")
    parser.add_argument("--learning-rate", type=float, default=3e-4)
    parser.add_argument("--godot", default="godot")
    parser.add_argument("--work", type=Path, default=pilot_root_work())
    parser.add_argument("--bc-actor", type=Path, default=Path(__file__).with_name("artifacts") / "actor.json")
    parser.add_argument("--style", choices=("none", "surge", "switch"), default="none")
    parser.add_argument("--check-only", action="store_true", help="run bridge reset/replay/checker without PPO")
    parser.add_argument("--validate-transfer-only", action="store_true", help="shape-check BC transfer without launching Godot")
    parser.add_argument("--actor-schema", choices=("legacy", "intent-v2"), default=None,
                        help="export schema; conditioned modes default to intent-v2")
    parser.add_argument("--mode", choices=("legacy", "curriculum", "probe"), default="legacy",
                        help="legacy preserves fixed raw style runs; curriculum/probe use intent v2")
    args = parser.parse_args()
    if args.steps < 128 or args.steps % 128:
        parser.error("--steps must be a positive multiple of 128")
    if (args.wall_cap_seconds <= 0 or args.learning_rate <= 0
            or (args.max_episode_steps is not None and args.max_episode_steps < 1)):
        parser.error("wall cap, learning rate and episode cap must be positive")
    if not args.bc_actor.is_file():
        parser.error(f"BC actor is absent: {args.bc_actor}; run pilot.py first")

    if args.actor_schema == "legacy" and args.mode != "legacy":
        parser.error("conditioned modes require intent-v2 actor export")
    if args.mode != "legacy":
        if args.seed not in (1811, 1812):
            parser.error("curriculum/probe requires preregistered seed 1811 or 1812")
        if args.style != "none":
            parser.error("conditioned modes refuse fixed --style; episodes select their own one-hot")
        if args.max_episode_steps is not None:
            parser.error("conditioned modes require full episodes")
    if args.validate_transfer_only:
        from gymnasium import spaces
        policy = PilotPolicy(spaces.Box(-1, 1, shape=(64,), dtype=np.float32),
                             spaces.Box(-1, 1, shape=(4,), dtype=np.float32),
                             lambda _: args.learning_rate)
        transfer = transfer_bc_actor(policy, args.bc_actor,
                                     expected_sha256=TRANSFER_BC_ACTOR_SHA256 if args.mode != "legacy" else None)
        print(json.dumps({"pass": True, "transfer": transfer}))
        return 0

    torch.manual_seed(args.seed)
    torch.use_deterministic_algorithms(True)
    torch.set_num_threads(1)
    started = time.perf_counter()
    args.work.mkdir(parents=True, exist_ok=True)
    prepared = PreparedProject(args.work, args.godot)
    env = None
    try:
        env = RaceBridgeEnv(prepared.project, args.godot, seed=args.seed,
                            max_episode_steps=args.max_episode_steps,
                            action_mode="intent" if args.mode != "legacy" else "raw",
                            style="surge" if args.mode != "legacy" else "none",
                            style_inputs=[1, 0] if args.mode != "legacy" else None)
        style_config = None
        if args.style != "none":
            style_config = json.loads(STYLE_PATH.read_text())
            env = StyleTrainingEnv(env.unwrapped, args.style,
                                   training_scenarios(Path(__file__).resolve().parents[2]),
                                   style_config, args.max_episode_steps)
        if args.mode != "legacy":
            env = CurriculumTrainingEnv(env.unwrapped, args.seed, args.max_episode_steps)
        if args.mode == "probe":
            if args.steps != 512 or args.wall_cap_seconds != 600:
                parser.error("probe requires --steps 512 --wall-cap-seconds 600")
            model = PPO(PilotPolicy, env, n_steps=128, batch_size=64, n_epochs=4, gamma=0.99,
                        gae_lambda=0.95, clip_range=0.2, ent_coef=0.0, vf_coef=0.5, max_grad_norm=0.5,
                        learning_rate=args.learning_rate, seed=args.seed, device="cpu", verbose=0)
            transfer = transfer_bc_actor(model.policy, args.bc_actor,
                                         expected_sha256=TRANSFER_BC_ACTOR_SHA256)
            args.output.mkdir(parents=True, exist_ok=True)
            try:
                probe = run_initialization_probe(model, env)
            except InitializationProbeError as error:
                pilot.write_json(args.output / "initialization_probe.json",
                                 {"probe": error.result, "initialization": transfer,
                                  "realized_recipes": env.realized_recipes, "no_optimization": True})
                print(json.dumps({"pass": False, "mode": "probe", **error.result}, sort_keys=True))
                return 76
            pilot.write_json(args.output / "initialization_probe.json", {"probe": probe, "initialization": transfer,
                             "realized_recipes": env.realized_recipes, "no_optimization": True})
            print(json.dumps({"pass": True, "mode": "probe", **probe}, sort_keys=True))
            return 0
        if args.mode == "curriculum" and (args.steps != TRAINING_DECISIONS or args.wall_cap_seconds != 1200):
            parser.error("curriculum requires --steps 8192 --wall-cap-seconds 1200")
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
            return 0

        model = PPO(PilotPolicy, env, n_steps=128, batch_size=64, n_epochs=4, gamma=0.99,
                    gae_lambda=0.95, clip_range=0.2, ent_coef=0.0, vf_coef=0.5, max_grad_norm=0.5,
                    learning_rate=args.learning_rate, seed=args.seed, device="cpu", verbose=0)
        transfer = transfer_bc_actor(model.policy, args.bc_actor,
                                     expected_sha256=TRANSFER_BC_ACTOR_SHA256 if args.mode != "legacy" else None)
        bc_summary_path = args.bc_actor.with_name("summary.json")
        if not bc_summary_path.is_file():
            raise RuntimeError(f"BC summary is absent: {bc_summary_path}")
        bc_summary = json.loads(bc_summary_path.read_text())
        bc_corpus = bc_summary["corpus"]
        transfer["bc_artifact"] = {
            "path": str(bc_summary_path.resolve().relative_to(Path(__file__).resolve().parents[2])),
            "sha256": pilot.sha256(bc_summary_path), "revision": bc_summary["revision"],
            "corpus_sha256": bc_corpus["sha256"], "corpus_transitions": bc_corpus["transitions"],
            "decision_counts": bc_corpus["decision_counts"],
        }
        training_started = time.perf_counter()
        callback = CurveCallback(training_started + args.wall_cap_seconds,
                                 env=env if args.mode == "curriculum" else None)
        callback.training_started = training_started
        checkpoint_callback = None
        callbacks = [callback]
        if args.mode == "curriculum":
            validator = make_checkpoint_validator(
                args.output, project=Path(__file__).resolve().parents[2], godot=args.godot,
                policy_getter=lambda: checkpoint_callback.model.policy)
            checkpoint_callback = CurriculumCheckpointCallback(args.output, validate=validator,
                                                                  actor_exporter=export_checkpoint_intent_actor)
            callbacks.append(checkpoint_callback)
        stop_reason = "decision_step_cap"
        immediate_error = ""
        immediate_abort_reasons: list[str] = []
        try:
            model.learn(total_timesteps=args.steps, callback=callbacks, reset_num_timesteps=True)
        except WallCapReached:
            stop_reason = "wall_cap"
        except (BridgeError, CurriculumError) as error:
            stop_reason = "immediate_abort"
            immediate_error = str(error)
            immediate_abort_reasons = [classify_immediate_error(error)]
        except TrainingValidationError as error:
            stop_reason = "validation_error"
            immediate_error = str(error)
        if checkpoint_callback is not None and checkpoint_callback.validation_failure:
            stop_reason = "validation_failure"
        training_wall = time.perf_counter() - training_started
        completed_steps = int(model.num_timesteps)
        optimized_steps = callback.optimized_decision_steps
        if stop_reason != "decision_step_cap" and optimized_steps == completed_steps and optimized_steps > 0:
            optimized_steps -= 128
        # A wall cap shorter than the first rollout records zero trained steps,
        # not a fabricated learning sample. The transferred actor is still exportable.
        final_reward = callback.total_reward
        args.output.mkdir(parents=True, exist_ok=True)
        model_path = args.output / "actor.json"
        exported = export_ppo_actor(model.policy, model_path,
                                   model_schema=pilot.INTENT_MODEL_SCHEMA if args.mode != "legacy" else PPO_MODEL_SCHEMA)
        rng = np.random.default_rng(args.seed)
        observations = rng.uniform(-1, 1, (10000, 64)).astype(np.float32)
        with torch.no_grad():
            reference = model.policy._distribution(torch.from_numpy(observations)).mode().numpy()
        numeric = pilot.numpy_inference(exported, observations)
        parity_error = float(np.max(np.abs(reference - numeric)))
        if not math.isfinite(parity_error) or parity_error > 1e-4:
            if args.mode != "curriculum":
                raise RuntimeError(f"export parity failed: {parity_error}")
            stop_reason = "immediate_abort"
            immediate_error = f"export parity failed: {parity_error}"
            immediate_abort_reasons = ["export_parity_exceeded"]
        total_wall = time.perf_counter() - started
        source_paths = [Path(__file__), Path(__file__).with_name("bridge_env.py"),
                        Path(__file__).with_name("style_env.py"), Path(__file__).with_name("curriculum.py"),
                        Path(__file__).with_name("training_callbacks.py"),
                        Path(__file__).with_name("bridge_transport.gd"), Path(__file__).with_name("pilot.py"),
                        VALIDATION_MANIFEST, INTENT_MATRIX_RUNNER,
                        INTENT_MATRIX_RUNNER.with_name("validate_intent_matrix.gd"), STYLE_PATH,
                        Path(__file__).resolve().parents[2] / "src/learning/race_training_bridge.gd",
                        args.bc_actor, bc_summary_path, args.output / "actor.json"]
        source_hashes = {path.name: pilot.sha256(path) for path in source_paths}
        validation_document = None
        validation_failures: list[str] = []
        validation_complete = False
        if checkpoint_callback is not None:
            by_count = {row["decision_steps"]: row["result"] for row in checkpoint_callback.validations}
            validation_complete = set(by_count) == {4096, 8192}
            if validation_complete:
                manifest_hashes = {str(by_count[count].get("manifest_sha256", "")) for count in (4096, 8192)}
                validation_document = {"manifest_sha256": manifest_hashes.pop() if len(manifest_hashes) == 1 else "",
                                       "midpoint": by_count[4096], "final": by_count[8192]}
                try:
                    validation_failures.extend(validation_hard_gates(validation_document))
                except (KeyError, TypeError, ValueError) as error:
                    validation_failures.append(f"validation_schema:{error}")
            for count, result in by_count.items():
                if result.get("pass") is not True:
                    validation_failures.append(f"matrix_pass_false:{count}")
            if not validation_complete:
                validation_failures.append("validation_absent")
        validation_passed = checkpoint_callback is not None and validation_complete and not validation_failures
        validation_sha256 = hashlib.sha256(json.dumps(validation_document, sort_keys=True, separators=(",", ":"),
                                                       allow_nan=False).encode()).hexdigest() \
            if validation_document is not None else None
        partial_run = args.mode == "curriculum" and (completed_steps != args.steps
                                                      or optimized_steps != args.steps)
        immediate_failure = bool(immediate_abort_reasons) or stop_reason == "validation_error"
        run_refused = args.mode == "curriculum" and (partial_run or not validation_passed or immediate_failure)
        if run_refused:
            if partial_run:
                status = "curriculum_refused_partial_unoptimized"
            elif immediate_abort_reasons:
                status = "curriculum_immediate_abort"
            else:
                status = "curriculum_validation_refused"
        else:
            status = "bounded_ppo_pilot_completed_not_m4b_acceptance"
        exit_code = (78 if partial_run else 79 if immediate_abort_reasons else 77) if run_refused else 0
        per_seed_output = seed_output_record(args.seed, model_path, checkpoint_callback)
        summary = {
            "schema": "roadstorm.learning_pilot.ppo_summary.v1",
            "status": status,
            "algorithm": "SB3 PPO with exact BC actor architecture and separate critic",
            "seed": args.seed, "episode_seed": args.seed,
            "style": args.style, "style_inputs": style_config["styles"][args.style]["style_inputs"] if style_config else [0.0, 0.0],
            "style_definition_sha256": pilot.sha256(STYLE_PATH) if style_config else None,
            "training_scenarios": training_scenarios(Path(__file__).resolve().parents[2]) if style_config else [],
            "mode": args.mode, "realized_recipes": getattr(env, "realized_recipes", []),
            "decision_events": getattr(env, "decision_events", []),
            "checkpoints": checkpoint_callback.checkpoints if checkpoint_callback else [],
            "validation_callbacks": checkpoint_callback.validations if checkpoint_callback else [],
            "validation": {"complete": validation_complete, "passed": validation_passed,
                           "failures": sorted(set(validation_failures)), "document": validation_document,
                           "sha256": validation_sha256},
            "decision_step_cap": args.steps, "decision_steps_completed": completed_steps,
            "optimized_decision_steps": optimized_steps,
            "optimization_status": "partial_unoptimized" if partial_run else "completed",
            "final_reward": final_reward, "stop_reason": stop_reason,
            "online_stop_reasons": callback.online_stop_reasons, "immediate_error": immediate_error,
            "immediate_abort_reasons": immediate_abort_reasons,
            "per_seed_output": per_seed_output, "actor_sha256": per_seed_output["actor_sha256"],
            "checkpoint_sha256": per_seed_output["checkpoint_sha256"],
            "wall_cap_seconds": args.wall_cap_seconds, "training_wall_seconds": training_wall,
            "total_wall_seconds": total_wall,
            "decision_steps_per_training_wall_second": completed_steps / training_wall,
            "rollout_decision_steps": 128, "episode_step_cap": args.max_episode_steps,
            "termination_semantics": "participant finish terminates; benchmark tick cap or explicit optional decision guard truncates; actual terminal observation preserved",
            "realized_scenarios": getattr(env, "realized_scenarios", []),
            "transport": "regular-file stdin spool with synchronous stdout JSONL responses; no network listener; frozen while optimizing",
            "bridge": {"protocol": env.unwrapped.bridge.hello["protocol"],
                       "reward_revision": env.unwrapped.bridge.hello["reward_revision"],
                       "observation_layout": env.unwrapped.bridge.hello["observation_layout"],
                       "requests": env.unwrapped.bridge.requests, "network_listener": False,
                       "engine": "4.7.2.stable.official.ed1daf0bf"},
            "training": {"optimizer": "Adam", "learning_rate": args.learning_rate, "batch_size": 64,
                         "n_epochs": 4, "gamma": 0.99, "gae_lambda": 0.95, "clip_range": 0.2,
                         "ent_coef": 0.0, "vf_coef": 0.5, "max_grad_norm": 0.5,
                         "dtype": "float32", "device": "cpu", "threads": 1,
                         "critic_architecture": [64, 32, 32, 1],
                         "distribution": "tanh_squashed_diagonal_gaussian", "learning_curve": callback.curve,
                         "episode_returns": callback.episodes,
                         "completed_episode_records": getattr(env, "completed_episode_records", [])},
            "initialization": transfer,
            "export": {"model_schema": exported["schema"], "model_sha256": pilot.sha256(model_path),
                       "decode_revision": exported["decode_revision"],
                       "observation_layout_revision": exported["observation_layout_revision"],
                       "pace_parameterization": exported["pace_parameterization"],
                       "parameter_count": exported["architecture"]["parameter_count"],
                       "tensor_checksum": exported["checksum"],
                       "numpy_max_abs_error_10000_observations": parity_error,
                       "normalization": exported["normalization"], "action": exported["action"]},
            "hardware": pilot.hardware_record(), "revision": pilot.revision(Path(__file__).resolve().parents[2]),
            "reward_weighting": style_config["styles"][args.style] if style_config else None,
            "environment_record": "tools/learning_pilot/artifacts/environment.json",
            "lock_sha256": pilot.sha256(Path(__file__).with_name("requirements.lock")),
            "source_sha256": source_hashes,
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
            "stop_reason": stop_reason, "online_stop_reasons": callback.online_stop_reasons,
            "immediate_abort_reasons": immediate_abort_reasons,
            "optimized_decision_steps": optimized_steps, "optimization_status": summary["optimization_status"],
            "validation": summary["validation"], "per_seed_output": per_seed_output,
            "checkpoint_sha256": per_seed_output["checkpoint_sha256"],
            "training_wall_seconds": training_wall, "total_wall_seconds": total_wall,
            "hardware": summary["hardware"], "revision": summary["revision"],
            "architecture": exported["architecture"], "normalization": exported["normalization"],
            "action": exported["action"], "distribution": exported["distribution"],
            "decode_revision": exported["decode_revision"],
            "observation_layout_revision": exported["observation_layout_revision"],
            "pace_parameterization": exported["pace_parameterization"],
            "optimizer": summary["training"], "bridge": summary["bridge"],
            "source_sha256": source_hashes, "limitations": summary["limitations"],
            "license": "Original project model/data artifacts CC0 to the extent the project holds rights; dependencies retain their own licenses.",
        }
        pilot.write_json(args.output / "model_card.json", card)
        summary["artifact_hashes"] = {name: pilot.sha256(args.output / name) for name in ("actor.json", "model_card.json")}
        pilot.write_json(args.output / "summary.json", summary)
        print(json.dumps({"status": summary["status"], "decision_steps": completed_steps,
                          "optimized_decision_steps": optimized_steps,
                          "final_reward": final_reward, "training_wall_seconds": training_wall,
                          "total_wall_seconds": total_wall, "stop_reason": stop_reason,
                          "online_stop_reasons": callback.online_stop_reasons,
                          "immediate_abort_reasons": immediate_abort_reasons,
                          "validation_passed": validation_passed, "actor_sha256": per_seed_output["actor_sha256"],
                          "checkpoint_sha256": per_seed_output["checkpoint_sha256"],
                          "parity_error": parity_error}, sort_keys=True))
        return exit_code
    finally:
        if env is not None:
            env.close()
        prepared.close()


def pilot_root_work() -> Path:
    return Path(__file__).resolve().parents[2] / "work"


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except TransferError as error:
        print(f"PPO_TRANSFER_REFUSED: {error}", file=sys.stderr)
        raise SystemExit(75)
