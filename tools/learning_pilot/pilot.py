#!/usr/bin/env python3
"""Bounded original-MLP behavioral cloning on the committed Classic corpus.

This is a feasibility pilot, not PPO, not tactical evaluation, and not M4B
acceptance. Training runs on CPU in float32 with deterministic algorithms.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import platform
import subprocess
import sys
import time
from collections import Counter
from pathlib import Path

import numpy as np
import torch
from torch import nn

SCHEMA = "roadstorm.demonstrations.classic.v1"
MODEL_SCHEMA = "roadstorm.learning_pilot.actor.v1"
PPO_MODEL_SCHEMA = "roadstorm.learning_pilot.actor.ppo.v1"
INTENT_MODEL_SCHEMA = "roadstorm.learning_pilot.actor.intent.v2"
DECODE_REVISION = "roadstorm.intent_action.v2"
PACE_PARAMETERIZATION = "roadstorm.classic_planner.top_speed_envelope.v1"
ACTION_NAMES_V2 = ["lateral_target", "desired_speed_fraction", "commitment", "drift_preference"]
FEATURES = 64
ACTIONS = 4
ACTION_NAMES = ["steer", "throttle", "brake", "handbrake"]
DEFAULT_EPOCHS = 300
DEFAULT_WALL_CAP = 120.0
SCENARIO_SEEDS = frozenset({1101, 2202, 3303, 4404, 5505, 6606, 1707, 1808, 1909})


class CorpusError(ValueError):
    pass


def require(condition: bool, message: str) -> None:
    if not condition:
        raise CorpusError(message)


def number(value: object, label: str, low: float | None = None, high: float | None = None) -> None:
    require(type(value) in (int, float) and math.isfinite(value), f"{label} must be a finite number")
    require(low is None or value >= low, f"{label} is below {low}")
    require(high is None or value <= high, f"{label} is above {high}")


def integer(value: object, label: str, minimum: int = 0) -> None:
    require(type(value) is int and value >= minimum, f"{label} must be an integer >= {minimum}")


def validate_observation(obs: object, label: str) -> None:
    require(type(obs) is dict, f"{label} must be an object")
    required = ("schema_version", "observation_layout_revision", "feature_count", "feature_vector",
                "sampled_tick", "difficulty", "participant_id")
    require(all(key in obs for key in required), f"{label} is missing required fields")
    require(obs["schema_version"] == "1.0.0", f"{label}.schema_version mismatch")
    layout = obs["observation_layout_revision"]
    require(layout in ("ai_shared_v1", "ai_shared_v2"), f"{label}.layout mismatch")
    normalization = obs.get("normalization")
    if layout == "ai_shared_v2":
        require(type(normalization) is dict, f"{label}.normalization must be an object for v2")
    if normalization is not None:
        require(type(normalization) is dict, f"{label}.normalization must be an object")
        expected = "ai_shared_v2_norm" if layout == "ai_shared_v2" else "ai_shared_v1_norm"
        require(normalization.get("coefficients_revision") == expected,
                f"{label}.normalization mismatch")
    require(obs["feature_count"] == FEATURES, f"{label}.feature_count mismatch")
    vector = obs["feature_vector"]
    require(type(vector) is list and len(vector) == FEATURES, f"{label}.feature_vector must have 64 values")
    for index, value in enumerate(vector):
        number(value, f"{label}.feature_vector[{index}]", -1, 1)
    if layout == "ai_shared_v2":
        require(obs.get("style") in ("surge", "switch"), f"{label}.style must be surge or switch for v2")
        expected_style = [1, 0] if obs["style"] == "surge" else [0, 1]
        require(vector[60:62] == expected_style, f"{label}.style one-hot mismatch")
        require(obs.get("action_decode_revision") == DECODE_REVISION,
                f"{label}.action_decode_revision mismatch")
        require(obs.get("style_inputs") == expected_style, f"{label}.style_inputs mismatch")
        corridor = number_or_none(normalization.get("legal_corridor_half_width_m"))
        require(corridor is not None and corridor > 0, f"{label}.legal corridor must be positive")
        require(normalization.get("legal_corridor_valid") is True, f"{label}.legal corridor is invalid")
        raw_lateral = number_or_none(obs.get("raw_inputs", {}).get("4"))
        require(raw_lateral is not None, f"{label}.raw_inputs.4 must be finite")
        lateral = max(-1.0, min(1.0, raw_lateral / corridor))
        require(abs(vector[4] - lateral) <= 1e-6, f"{label}.lateral normalization mismatch")
    integer(obs["sampled_tick"], f"{label}.sampled_tick")
    require(obs["difficulty"] in ("rookie", "racer", "expert"), f"{label}.difficulty invalid")
    require(type(obs["participant_id"]) is str, f"{label}.participant_id invalid")


def number_or_none(value: object) -> float | None:
    if type(value) not in (int, float) or not math.isfinite(value):
        return None
    return float(value)


def validate_record(row: object) -> None:
    require(type(row) is dict, "record must be an object")
    required = ("schema", "scenario_seed", "scenario_id", "scenario_family", "difficulty", "personality", "tick", "episode_step",
                "observation", "action", "reward", "reward_details", "next_observation",
                "terminated", "truncated", "termination_reason", "planner_decision",
                "planner_refusal", "teacher")
    require(all(key in row for key in required), "record is missing required fields")
    require(row["schema"] == SCHEMA, "record schema mismatch")
    integer(row["scenario_seed"], "scenario_seed")
    require(row["scenario_seed"] in SCENARIO_SEEDS, "scenario_seed invalid")
    require(type(row["scenario_id"]) is str, "scenario_id must be a string")
    require(row["scenario_family"] in ("slower_lead", "faster_pursuer", "off_line_recovery"), "scenario_family invalid")
    require(row["scenario_id"] == f"{row['scenario_seed']}/{row['scenario_family']}", "scenario identity mismatch")
    require(row["difficulty"] in ("rookie", "racer", "expert"), "difficulty invalid")
    require(row["personality"] in ("cautious", "balanced", "assertive"), "personality invalid")
    integer(row["tick"], "tick")
    integer(row["episode_step"], "episode_step")
    validate_observation(row["observation"], "observation")
    validate_observation(row["next_observation"], "next_observation")
    action = row["action"]
    require(type(action) is list and len(action) == ACTIONS, "action must have four values")
    for index, value in enumerate(action):
        number(value, f"action[{index}]", -1, 1)
    number(row["reward"], "reward")
    require(type(row["reward_details"]) is dict, "reward_details must be an object")
    require(all(key in row["reward_details"] for key in ("total", "components", "revision", "unavailable")),
            "reward_details is missing required fields")
    require(type(row["terminated"]) is bool and type(row["truncated"]) is bool, "terminal flags must be booleans")
    require(type(row["termination_reason"]) is str, "termination_reason must be a string")
    require(row["planner_decision"] in ("follow_line", "overtake_left", "overtake_right", "defend", "recover", "follow_leader"),
            "planner_decision invalid")
    require(row["planner_refusal"] == "none", "planner_refusal invalid")
    require(row["teacher"] == "classic_planner_0.1.0_m4_2_slice_over_race_training_bridge", "teacher mismatch")


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def load_corpus(path: Path) -> tuple[list[dict], dict, str]:
    digest = sha256(path)
    meta = json.loads(path.with_suffix(path.suffix + ".meta.json").read_text())
    require(meta["schema"] == SCHEMA, "corpus metadata schema mismatch")
    require(digest == meta["corpus_sha256"], "corpus SHA-256 does not match committed metadata")
    rows = []
    with path.open() as stream:
        for line_number, line in enumerate(stream, 1):
            try:
                row = json.loads(line, parse_constant=lambda value: (_ for _ in ()).throw(ValueError(value)))
            except ValueError as error:
                raise CorpusError(f"line {line_number}: invalid JSON/nonfinite value: {error}") from error
            try:
                validate_record(row)
            except CorpusError as error:
                raise CorpusError(f"line {line_number}: {error}") from error
            rows.append(row)
    require(len(rows) == meta["transitions"], "transition count does not match metadata")
    return rows, meta, digest


def deterministic_split(rows: list[dict]) -> tuple[list[int], list[int]]:
    """Assign whole seeds by stable SHA-256 rank; keep every family and episode together."""
    seeds = sorted({row["scenario_seed"] for row in rows})
    ordered = sorted(seeds, key=lambda seed: hashlib.sha256(str(seed).encode()).hexdigest())
    validation_count = max(1, round(len(ordered) * 0.2))
    validation_seeds = set(ordered[:validation_count])
    train, validation = [], []
    for index, row in enumerate(rows):
        (validation if row["scenario_seed"] in validation_seeds else train).append(index)
    require(bool(train) and bool(validation), "both splits must be nonempty")
    return train, validation


class Actor(nn.Module):
    def __init__(self) -> None:
        super().__init__()
        self.layers = nn.Sequential(nn.Linear(FEATURES, 32), nn.Tanh(),
                                    nn.Linear(32, 32), nn.Tanh(), nn.Linear(32, ACTIONS))

    def forward(self, observations: torch.Tensor) -> torch.Tensor:
        return self.layers(observations)


def actor_state(actor: Actor) -> dict:
    return {name: tensor.detach().cpu() for name, tensor in actor.state_dict().items()}


def write_json(path: Path, value: object) -> None:
    path.write_text(json.dumps(value, indent=2, sort_keys=True, allow_nan=False) + "\n")


def export_actor(actor: Actor, path: Path, *, model_schema: str = MODEL_SCHEMA,
                  output_activation: str = "clip") -> dict:
    if model_schema not in (MODEL_SCHEMA, PPO_MODEL_SCHEMA, INTENT_MODEL_SCHEMA):
        raise ValueError("unsupported actor schema")
    intent_v2 = model_schema == INTENT_MODEL_SCHEMA
    if intent_v2 and output_activation != "tanh":
        raise ValueError("intent v2 requires tanh output activation")
    if not intent_v2 and output_activation not in ("clip", "tanh"):
        raise ValueError("unsupported output activation")
    state = actor_state(actor)
    if tuple(actor.layers[0].in_features for _ in [0]) != (FEATURES,) or list(state) != [
            "layers.0.weight", "layers.0.bias", "layers.2.weight", "layers.2.bias",
            "layers.4.weight", "layers.4.bias"]:
        raise ValueError("actor tensor names/input architecture mismatch")
    for (name, tensor), shape in zip(state.items(), _export_shapes(), strict=True):
        if tensor.dtype != torch.float32 or tuple(tensor.shape) != shape or not torch.isfinite(tensor).all():
            raise ValueError(f"invalid float32 tensor {name}: expected {shape}")
    if sum(t.numel() for t in state.values()) != 3268:
        raise ValueError("actor must contain exactly 3268 parameters")
    document = {
        "schema": model_schema,
        "architecture": {"layers": [64, 32, 32, 4], "activations": ["tanh", "tanh", "linear"],
                         "parameter_count": sum(t.numel() for t in state.values()), "dtype": "float32"},
        "decode_revision": DECODE_REVISION if intent_v2 else "roadstorm.raw_controls.v1",
        "observation_layout_revision": "ai_shared_v2" if intent_v2 else "ai_shared_v1",
        "pace_parameterization": PACE_PARAMETERIZATION if intent_v2 else None,
        "normalization": {"revision": "ai_shared_v2_norm" if intent_v2 else "ai_shared_v1_norm", "clip_min": -1.0, "clip_max": 1.0,
                          "mean": [0.0] * FEATURES, "scale": [1.0] * FEATURES,
                          "formula": "clip((feature - mean) / scale, -1, 1)"},
        "action": {"count": 4, "clip_min": -1.0, "clip_max": 1.0,
                   "decode_revision": DECODE_REVISION if intent_v2 else None,
                   "postprocessing": f"{output_activation}(linear_output)",
                   "order": ACTION_NAMES_V2 if intent_v2 else ACTION_NAMES},
        "tensors": [{"name": name, "shape": list(tensor.shape), "values": tensor.flatten().tolist()}
                    for name, tensor in state.items()],
        "checksum_algorithm": "sha256(canonical_tensors_json)",
    }
    canonical = json.dumps(document["tensors"], sort_keys=True, separators=(",", ":"), allow_nan=False).encode()
    document["checksum"] = hashlib.sha256(canonical).hexdigest()
    write_json(path, document)
    return document


def _export_shapes() -> list[tuple[int, ...]]:
    return [(32, 64), (32,), (32, 32), (32,), (4, 32), (4,)]


def validate_actor_document(model: dict) -> None:
    """Validate the complete inference contract before accepting an export."""
    if not isinstance(model, dict) or model.get("schema") not in (MODEL_SCHEMA, PPO_MODEL_SCHEMA, INTENT_MODEL_SCHEMA):
        raise ValueError("actor schema/architecture mismatch")
    intent_v2 = model["schema"] == INTENT_MODEL_SCHEMA
    architecture = model.get("architecture", {})
    if (architecture.get("layers") != [64, 32, 32, 4]
            or architecture.get("activations") != ["tanh", "tanh", "linear"]
            or architecture.get("parameter_count") != 3268 or architecture.get("dtype") != "float32"):
        raise ValueError("actor architecture mismatch")
    normalization = model.get("normalization", {})
    expected_norm = "ai_shared_v2_norm" if intent_v2 else "ai_shared_v1_norm"
    if (normalization.get("revision") != expected_norm
            or normalization.get("formula") != "clip((feature - mean) / scale, -1, 1)"
            or normalization.get("clip_min") != -1.0 or normalization.get("clip_max") != 1.0):
        raise ValueError("actor normalization mismatch")
    for key in ("mean", "scale"):
        values = np.asarray(normalization.get(key), dtype=np.float32)
        if values.shape != (64,) or not np.isfinite(values).all() or (key == "scale" and np.any(values <= 0)):
            raise ValueError(f"actor normalization.{key} mismatch")
    action = model.get("action", {})
    if (action.get("count") != 4 or action.get("order") != (ACTION_NAMES_V2 if intent_v2 else ACTION_NAMES)
            or action.get("clip_min") != -1.0 or action.get("clip_max") != 1.0):
        raise ValueError("actor action contract mismatch")
    if action.get("postprocessing") not in ("clip(linear_output)", "tanh(linear_output)"):
        raise ValueError("actor action postprocessing mismatch")
    if intent_v2 and (model.get("decode_revision") != DECODE_REVISION
                      or model.get("observation_layout_revision") != "ai_shared_v2"
                      or model.get("pace_parameterization") != PACE_PARAMETERIZATION
                      or action.get("decode_revision") != DECODE_REVISION
                      or action.get("postprocessing") != "tanh(linear_output)"):
        raise ValueError("actor intent v2 revision mismatch")
    tensors = model.get("tensors")
    if not isinstance(tensors, list):
        raise ValueError("actor tensors must be an array")
    canonical = json.dumps(tensors, sort_keys=True, separators=(",", ":"), allow_nan=False).encode()
    if model.get("checksum_algorithm") != "sha256(canonical_tensors_json)" or hashlib.sha256(canonical).hexdigest() != model.get("checksum"):
        raise ValueError("actor tensor checksum mismatch")
    if [item.get("name") for item in tensors] != [
            "layers.0.weight", "layers.0.bias", "layers.2.weight", "layers.2.bias",
            "layers.4.weight", "layers.4.bias"]:
        raise ValueError("actor tensor names/order mismatch")
    for item, shape in zip(tensors, _export_shapes(), strict=True):
        values = np.asarray(item.get("values"), dtype=np.float32)
        if item.get("shape") != list(shape) or values.shape != (int(np.prod(shape)),) or not np.isfinite(values).all():
            raise ValueError(f"actor tensor shape/finite mismatch: {item.get('name')}")


def numpy_inference(model: dict, observations: np.ndarray) -> np.ndarray:
    validate_actor_document(model)
    tensors = {item["name"]: np.array(item["values"], dtype=np.float32).reshape(item["shape"])
               for item in model["tensors"]}
    x = (observations - np.array(model["normalization"]["mean"], dtype=np.float32)) / np.array(model["normalization"]["scale"], dtype=np.float32)
    x = np.clip(x, -1, 1)
    x = x @ tensors["layers.0.weight"].T + tensors["layers.0.bias"]
    x = np.tanh(x)
    x = x @ tensors["layers.2.weight"].T + tensors["layers.2.bias"]
    x = np.tanh(x)
    x = x @ tensors["layers.4.weight"].T + tensors["layers.4.bias"]
    if model["action"]["postprocessing"] == "tanh(linear_output)":
        return np.tanh(x)
    return np.clip(x, -1, 1)


def evaluate(actor: Actor, x: torch.Tensor, y: torch.Tensor) -> float:
    actor.eval()
    with torch.no_grad():
        return float(nn.functional.mse_loss(actor(x), y))


def hardware_record() -> dict:
    result = {"platform": platform.platform(), "machine": platform.machine(),
              "processor": platform.processor(), "python": sys.version}
    if platform.system() == "Darwin":
        for key, field in (("machdep.cpu.brand_string", "cpu"), ("hw.memsize", "memory_bytes")):
            probe = subprocess.run(["sysctl", "-n", key], text=True, capture_output=True)
            if probe.returncode == 0:
                result[field] = int(probe.stdout.strip()) if field == "memory_bytes" else probe.stdout.strip()
    return result


def revision(root: Path) -> str:
    result = subprocess.run(["git", "rev-parse", "HEAD"], cwd=root, text=True, capture_output=True)
    if result.returncode:
        return "unknown"
    return result.stdout.strip()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    root = Path(__file__).resolve().parents[2]
    parser.add_argument("--corpus", type=Path, default=root / "tools/demonstration_lab/classic_demonstrations.jsonl")
    parser.add_argument("--output", type=Path, default=Path(__file__).resolve().parent / "artifacts")
    parser.add_argument("--epochs", type=int, default=DEFAULT_EPOCHS)
    parser.add_argument("--wall-cap-seconds", type=float, default=DEFAULT_WALL_CAP)
    parser.add_argument("--seed", type=int, default=1729)
    parser.add_argument("--batch-size", type=int, default=64)
    parser.add_argument("--learning-rate", type=float, default=1e-3)
    parser.add_argument("--validate-only", action="store_true")
    parser.add_argument("--actor-schema", choices=("legacy", "intent-v2"), default="legacy")
    args = parser.parse_args()
    if args.epochs < 1 or args.wall_cap_seconds <= 0 or args.batch_size < 1 or args.learning_rate <= 0:
        parser.error("epochs, wall cap, batch size and learning rate must be positive")
    started = time.perf_counter()
    rows, meta, corpus_hash = load_corpus(args.corpus)
    train_indices, validation_indices = deterministic_split(rows)
    x = torch.tensor([row["observation"]["feature_vector"] for row in rows], dtype=torch.float32)
    y = torch.tensor([row["action"] for row in rows], dtype=torch.float32)
    if args.validate_only:
        print(json.dumps({"valid": True, "rows": len(rows), "sha256": corpus_hash,
                          "train": len(train_indices), "validation": len(validation_indices)}))
        return 0

    torch.manual_seed(args.seed)
    torch.use_deterministic_algorithms(True)
    torch.set_num_threads(1)
    actor = Actor()
    optimizer = torch.optim.Adam(actor.parameters(), lr=args.learning_rate)
    generator = torch.Generator().manual_seed(args.seed)
    curve = []
    epochs_completed = 0
    optimizer_steps = 0
    stop_reason = "epoch_cap"
    for epoch in range(1, args.epochs + 1):
        if time.perf_counter() - started >= args.wall_cap_seconds:
            stop_reason = "wall_cap"
            break
        actor.train()
        permutation = torch.randperm(len(train_indices), generator=generator)
        for offset in range(0, len(permutation), args.batch_size):
            batch = torch.tensor([train_indices[i] for i in permutation[offset:offset + args.batch_size].tolist()])
            optimizer.zero_grad(set_to_none=True)
            loss = nn.functional.mse_loss(actor(x[batch]), y[batch])
            loss.backward()
            optimizer.step()
            optimizer_steps += 1
        epochs_completed = epoch
        if epoch == 1 or epoch % 10 == 0 or epoch == args.epochs:
            curve.append({"epoch": epoch, "train_loss": evaluate(actor, x[train_indices], y[train_indices]),
                          "validation_loss": evaluate(actor, x[validation_indices], y[validation_indices]),
                          "elapsed_seconds": time.perf_counter() - started})
    wall_time = time.perf_counter() - started
    final_validation = evaluate(actor, x[validation_indices], y[validation_indices])
    final_train = evaluate(actor, x[train_indices], y[train_indices])
    args.output.mkdir(parents=True, exist_ok=True)
    model = export_actor(actor, args.output / "actor.json",
                         model_schema=INTENT_MODEL_SCHEMA if args.actor_schema == "intent-v2" else MODEL_SCHEMA,
                         output_activation="tanh" if args.actor_schema == "intent-v2" else "clip")
    actor.eval()
    with torch.no_grad():
        torch_outputs = actor(x[validation_indices]).clamp(-1.0, 1.0).numpy()
    export_outputs = numpy_inference(model, x[validation_indices].numpy())
    parity_error = float(np.max(np.abs(torch_outputs - export_outputs)))
    if not math.isfinite(final_validation) or parity_error > 1e-4:
        raise RuntimeError(f"invalid training result: loss={final_validation}, parity={parity_error}")
    summary = {
        "schema": "roadstorm.learning_pilot.summary.v1",
        "status": "bounded_bc_pilot_completed_not_m4b_acceptance",
        "corpus": {"path": str(args.corpus.relative_to(root)) if args.corpus.is_relative_to(root) else str(args.corpus),
                   "sha256": corpus_hash, "bytes": args.corpus.stat().st_size, "transitions": len(rows),
                   "below_20000_requirement": len(rows) < 20000,
                   "decision_counts": dict(Counter(row["planner_decision"] for row in rows))},
        "split": {"method": "whole seeds ordered by sha256(str(seed)); lowest 20% validation",
                  "train_transitions": len(train_indices), "validation_transitions": len(validation_indices),
                  "train_seeds": len({rows[i]["scenario_seed"] for i in train_indices}),
                  "validation_seeds": len({rows[i]["scenario_seed"] for i in validation_indices}),
                  "seed_overlap": 0},
        "training": {"algorithm": "original_mlp_behavioral_cloning", "seed": args.seed, "epoch_cap": args.epochs,
                     "epochs_completed": epochs_completed, "optimizer_steps": optimizer_steps,
                     "optimizer": "Adam", "batch_size": args.batch_size,
                     "learning_rate": args.learning_rate, "loss": "MSE", "dtype": "float32", "device": "cpu",
                     "threads": 1, "wall_cap_seconds": args.wall_cap_seconds, "stop_reason": stop_reason,
                     "wall_seconds": wall_time, "final_train_loss": final_train,
                     "final_validation_loss": final_validation, "learning_curve": curve},
        "export": {"model_schema": model["schema"], "parameter_count": model["architecture"]["parameter_count"],
                   "numpy_max_abs_error_validation": parity_error,
                   "scope": "Python-to-export numeric parity only; GDScript parity not performed"},
        "hardware": hardware_record(),
        "revision": revision(root),
        "limitations": ((["Corpus below 20,000 transitions"] if len(rows) < 20000 else [])
                        + ["No PPO or simulator training",
                        "No tactical, completion, contact, pace or style evaluation",
                        "Not Surge or Switch", "Not M4B acceptance"]),
    }
    model_card = {
        "schema": "roadstorm.learning_pilot.model_card.v1", "revision": summary["revision"],
        "model_sha256": sha256(args.output / "actor.json"),
        "corpus_sha256": corpus_hash, "corpus_transitions": len(rows),
        "seed": args.seed, "epochs_completed": epochs_completed, "stop_reason": stop_reason,
        "final_train_loss": final_train, "final_validation_loss": final_validation,
        "wall_seconds": wall_time, "hardware": summary["hardware"],
        "architecture": model["architecture"], "normalization": model["normalization"],
        "action": model["action"], "tensor_checksum": model["checksum"],
        "decode_revision": model["decode_revision"],
        "observation_layout_revision": model["observation_layout_revision"],
        "pace_parameterization": model["pace_parameterization"],
        "optimizer": {"name": "Adam", "learning_rate": args.learning_rate, "batch_size": args.batch_size},
        "environment": "artifacts/environment.json", "lock": "requirements.lock",
        "source_sha256": {"pilot.py": sha256(Path(__file__)),
                          "requirements.lock": sha256(Path(__file__).with_name("requirements.lock")),
                          "corpus_schema.json": sha256(root / "tools/demonstration_lab/schema.json")},
        "license": "Original project model/data artifacts CC0 to the extent the project holds rights; dependencies retain their own licenses.",
        "intended_use": "Development-only BC feasibility evidence; not approved for runtime or tactical acceptance.",
        "exclusions": summary["limitations"],
    }
    write_json(args.output / "model_card.json", model_card)
    summary["artifact_hashes"] = {name: sha256(args.output / name) for name in ("actor.json", "model_card.json")}
    write_json(args.output / "summary.json", summary)
    print(json.dumps({"status": summary["status"], "epochs": epochs_completed, "optimizer_steps": optimizer_steps,
                      "train_loss": final_train, "validation_loss": final_validation,
                      "wall_seconds": wall_time, "parity_error": parity_error}, sort_keys=True))
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (CorpusError, OSError, ValueError) as error:
        print(f"BC_CORPUS_REFUSED: {error}", file=sys.stderr)
        raise SystemExit(74)
