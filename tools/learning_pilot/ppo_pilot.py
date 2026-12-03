#!/usr/bin/env python3
"""Bounded PPO feasibility pilot through the committed headless Godot bridge.

Development-only. This is not Surge/Switch, tactical acceptance or M4B completion.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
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
from bridge_env import PreparedProject, RaceBridgeEnv
from pilot import Actor
from style_env import STYLE_PATH, CurriculumTrainingEnv, StyleTrainingEnv, training_scenarios
from curriculum import TRAINING_DECISIONS
from training_callbacks import CheckpointValidationCallback

PPO_MODEL_SCHEMA = "roadstorm.learning_pilot.actor.ppo.v1"
DEFAULT_STEPS = 512
DEFAULT_WALL_CAP = 300.0


class TransferError(ValueError):
    pass


def tensor_checksum(state: dict) -> str:
    rows = [{"name": name, "shape": list(tensor.shape), "values": tensor.flatten().tolist()}
            for name, tensor in state.items()]
    return hashlib.sha256(json.dumps(rows, sort_keys=True, separators=(",", ":"),
                                     allow_nan=False).encode()).hexdigest()


def transfer_bc_actor(policy: PilotPolicy, model_path: Path) -> dict:
    """Shape-check and copy only actor tensors; critic and optimizer stay newly initialized."""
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
    return {"source": str(model_path), "source_sha256": pilot.sha256(model_path),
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
    def __init__(self, deadline: float) -> None:
        super().__init__()
        self.deadline = deadline
        self.wall_cap_hit = False
        self.total_reward = 0.0
        self.curve = []
        self.episodes = []

    def _on_step(self) -> bool:
        self.total_reward += float(self.locals["rewards"][0].item())
        if time.perf_counter() >= self.deadline:
            self.wall_cap_hit = True
            raise WallCapReached
        if self.n_calls % 128 == 0:
            episodes = list(self.model.ep_info_buffer)
            prior_reward = float(sum(item["rollout_reward"] for item in self.curve))
            self.curve.append({"decision_steps": int(self.num_timesteps), "rollout_reward": self.total_reward - prior_reward,
                               "mean_episode_reward": float(np.mean([e["r"] for e in episodes])) if episodes else None,
                               "episodes_completed": len(episodes), "elapsed_seconds": time.perf_counter() - self.training_started})
        for episode in self.model.ep_info_buffer:
            item = dict(episode)
            if item not in self.episodes:
                self.episodes.append(item)
        return True


def run_initialization_probe(model: PPO, env: CurriculumTrainingEnv, *, decisions: int = 64) -> dict:
    """Eight no-optimization diagnostic episodes, four one-hots of each style.

    No backward pass, optimizer step, gradient reset or PPO learn call occurs.
    """
    if decisions != 64:
        raise ValueError("initialization probe is exactly eight episodes of 64 decisions")
    optimizer_before = len(model.policy.optimizer.state)
    rows = []
    for index in range(8):
        observation, info = env.reset()
        recoveries = 0
        completed = 0
        while completed < decisions:
            with torch.no_grad():
                action, _ = model.policy.forward(torch.as_tensor(observation).unsqueeze(0), deterministic=True)
            observation, _, terminated, truncated, step_info = env.step(action[0].numpy())
            completed += 1
            recoveries += int(step_info["ego_recovery_events"])
            if terminated or truncated:
                break
        rows.append({"episode": index, "style": info["style"], "decisions": completed,
                     "recoveries": recoveries, "terminated": terminated, "truncated": truncated})
    if len(model.policy.optimizer.state) != optimizer_before:
        raise RuntimeError("initialization probe changed optimizer state")
    return {"schema": "roadstorm.learning_pilot.initialization_probe.v1", "rows": rows,
            "decisions": sum(row["decisions"] for row in rows),
            "mean_recoveries": float(np.mean([row["recoveries"] for row in rows])),
            "max_recoveries": max(row["recoveries"] for row in rows),
            "episodes_reaching_64": sum(row["decisions"] == 64 for row in rows),
            "optimizer_state_entries_before_after": optimizer_before}


def export_ppo_actor(policy: PilotPolicy, path: Path, *,
                       model_schema: str = PPO_MODEL_SCHEMA) -> dict:
    if model_schema not in (PPO_MODEL_SCHEMA, pilot.INTENT_MODEL_SCHEMA):
        raise ValueError("unsupported PPO actor schema")
    document = pilot.export_actor(policy.actor, path, model_schema=model_schema, output_activation="tanh")
    document["distribution"] = {"training": "tanh_squashed_diagonal_gaussian",
                                "inference": "deterministic_mean", "exported_log_std": False}
    pilot.write_json(path, document)
    return document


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
        transfer = transfer_bc_actor(policy, args.bc_actor)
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
            transfer = transfer_bc_actor(model.policy, args.bc_actor)
            probe = run_initialization_probe(model, env)
            args.output.mkdir(parents=True, exist_ok=True)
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
        transfer = transfer_bc_actor(model.policy, args.bc_actor)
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
        callback = CurveCallback(training_started + args.wall_cap_seconds)
        callback.training_started = training_started
        checkpoint_callback = None
        callbacks = [callback]
        if args.mode == "curriculum":
            checkpoint_callback = CheckpointValidationCallback(args.output)
            callbacks.append(checkpoint_callback)
        stop_reason = "decision_step_cap"
        try:
            model.learn(total_timesteps=args.steps, callback=callbacks, reset_num_timesteps=True)
        except WallCapReached:
            stop_reason = "wall_cap"
        training_wall = time.perf_counter() - training_started
        completed_steps = int(model.num_timesteps)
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
            raise RuntimeError(f"export parity failed: {parity_error}")
        total_wall = time.perf_counter() - started
        source_paths = [Path(__file__), Path(__file__).with_name("bridge_env.py"),
                        Path(__file__).with_name("style_env.py"), Path(__file__).with_name("curriculum.py"),
                        Path(__file__).with_name("training_callbacks.py"),
                        Path(__file__).with_name("bridge_transport.gd"), Path(__file__).with_name("pilot.py"),
                        STYLE_PATH,
                        Path(__file__).resolve().parents[2] / "src/learning/race_training_bridge.gd",
                        args.bc_actor, bc_summary_path, args.output / "actor.json"]
        source_hashes = {path.name: pilot.sha256(path) for path in source_paths}
        summary = {
            "schema": "roadstorm.learning_pilot.ppo_summary.v1",
            "status": "bounded_ppo_pilot_completed_not_m4b_acceptance",
            "algorithm": "SB3 PPO with exact BC actor architecture and separate critic",
            "seed": args.seed, "episode_seed": args.seed,
            "style": args.style, "style_inputs": style_config["styles"][args.style]["style_inputs"] if style_config else [0.0, 0.0],
            "style_definition_sha256": pilot.sha256(STYLE_PATH) if style_config else None,
            "training_scenarios": training_scenarios(Path(__file__).resolve().parents[2]) if style_config else [],
            "mode": args.mode, "realized_recipes": getattr(env, "realized_recipes", []),
            "decision_events": getattr(env, "decision_events", []),
            "checkpoints": checkpoint_callback.checkpoints if checkpoint_callback else [],
            "validation_callbacks": checkpoint_callback.validations if checkpoint_callback else [],
            "decision_step_cap": args.steps, "decision_steps_completed": completed_steps,
            "optimized_decision_steps": callback.curve[-1]["decision_steps"] if callback.curve else 0,
            "final_reward": final_reward, "stop_reason": stop_reason,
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
                         "episode_returns": callback.episodes},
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
            "stop_reason": stop_reason, "training_wall_seconds": training_wall, "total_wall_seconds": total_wall,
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
                          "final_reward": final_reward, "training_wall_seconds": training_wall,
                          "total_wall_seconds": total_wall, "stop_reason": stop_reason,
                          "parity_error": parity_error}, sort_keys=True))
        return 0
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
