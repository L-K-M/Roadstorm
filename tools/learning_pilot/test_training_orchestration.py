#!/usr/bin/env python3
"""No-optimization orchestration tests through the production code paths.

- The probe runs the real PilotPolicy with the hash-verified BC transfer; only
  the environment is a fixture (a real 512-decision probe is not run here).
- The post-update seam runs the real SB3 learn loop, the real
  CurriculumTrainingEnv/RaceBridgeEnv over the transport response shapes, the
  production exporter and parity check. ``PPO.train`` is replaced by a
  recorder that perturbs the actor, so no optimizer step is taken.
- Matrix runner flags are checked against the real run_intent_matrix.sh parser.
- iteration3 selection rebuilds the I3 receipt from on-disk evidence bytes.
"""
from __future__ import annotations

import hashlib
import io
import json
import os
from pathlib import Path
import re
import signal
import subprocess
import sys
import tempfile
import time
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import gymnasium as gym
import numpy as np
import torch
from gymnasium import spaces
from stable_baselines3 import PPO

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))
import bridge_env  # noqa: E402
import iteration3  # noqa: E402
import ppo_pilot  # noqa: E402
from curriculum import TRAINING_DECISIONS  # noqa: E402
from test_curriculum import COMPONENTS, protocol_env  # noqa: E402
from test_training_callbacks import COMMIT, matrix_document  # noqa: E402
from training_callbacks import (CHECKPOINT_BOUNDARIES, SEED_PASSED_STATUS, PostUpdateCheckpoints,  # noqa: E402
                                atomic_json, validation_hard_gates)

BC_ACTOR = HERE / "artifacts" / "actor.json"


class ProbeEnv(gym.Env):
    """Eight-episode fixture with the curriculum's style order and info keys."""

    observation_space = spaces.Box(-1, 1, shape=(64,), dtype=np.float32)
    action_space = spaces.Box(-1, 1, shape=(4,), dtype=np.float32)

    def __init__(self, *, decisions=64, recovery_schedule=None, error="", style_inputs=None, drop=()) -> None:
        self.decisions = decisions
        self.recovery_schedule = recovery_schedule or {}
        self.error = error
        self.style_inputs = style_inputs
        self.drop = drop
        self.resets = 0
        self.actions: list[np.ndarray] = []
        self.observations: list[np.ndarray] = []
        self.episode_steps = 0
        self.events: list[dict] = []

    def _style(self):
        style = "surge" if (self.resets - 1) % 4 < 2 else "switch"
        return style, (self.style_inputs if self.style_inputs is not None else ([1, 0] if style == "surge" else [0, 1]))

    def _observation(self) -> np.ndarray:
        rng = np.random.default_rng(self.resets * 1000 + self.episode_steps)
        vector = rng.uniform(-1, 1, 64).astype(np.float32)
        vector[60:62] = self._style()[1]
        self.observations.append(vector)
        return vector

    def reset(self, *, seed=None, options=None):
        self.resets += 1
        self.episode_steps = 0
        self.events = []
        style, inputs = self._style()
        return self._observation(), {"style": style, "style_inputs": inputs}

    def step(self, action):
        if self.error:
            raise bridge_env.BridgeError(self.error)
        self.actions.append(np.asarray(action))
        self.episode_steps += 1
        count = int(self.recovery_schedule.get(self.resets - 1, 0)) if self.episode_steps == 1 else 0
        for _ in range(count):
            self.events.append({"episode_id": f"probe:{self.resets}", "participant_id": "ego",
                                "recovery_count": len(self.events) + 1, "tick": 12, "lap_index": 0,
                                "station_m": 50.0, "route_bin": 0, "course_revision": "course-v2",
                                "difficulty": "racer"})
        style, inputs = self._style()
        info = {"ego_recovery_events": count, "recovery_events": list(self.events), "style": style,
                "style_inputs": inputs, "intent": {"decode_revision": "roadstorm.intent_action.v2"}}
        for key in self.drop:
            info.pop(key)
        return self._observation(), 0.0, self.episode_steps >= self.decisions, False, info


def real_model(env=None) -> PPO:
    """Real SB3 PPO over the real PilotPolicy with the pinned BC actor transferred."""
    torch.manual_seed(1811)
    model = ppo_pilot.make_ppo(env or ProbeEnv(), seed=1811, learning_rate=3e-4)
    ppo_pilot.transfer_bc_actor(model.policy, BC_ACTOR, expected_sha256=ppo_pilot.TRANSFER_BC_ACTOR_SHA256)
    return model


class ProbeTests(unittest.TestCase):
    def test_real_policy_three_value_forward_drives_the_probe(self) -> None:
        """R2: the cdfa93f probe unpacked two of three forward values and always refused."""
        model = real_model()
        observation = torch.zeros(1, 64)
        self.assertEqual(len(model.policy.forward(observation, deterministic=True)), 3)
        env = ProbeEnv()
        result = ppo_pilot.run_initialization_probe(model, env)
        self.assertTrue(result["pass"])
        self.assertEqual((result["decisions"], result["episodes_reaching_64"]), (512, 8))
        self.assertEqual(result["style_counts"], {"surge": 4, "switch": 4})
        self.assertEqual(result["refusal_counts"], {})
        self.assertEqual(result["optimizer_state_entries_before_after"], 0)
        self.assertEqual(len(model.policy.optimizer.state), 0)
        self.assertGreater(result["timing"]["decisions_per_second"], 0)
        # Each action is the BC actor's deterministic tanh mean for the observation it saw.
        with torch.no_grad():
            expected = torch.tanh(model.policy.actor(torch.as_tensor(np.stack(env.observations[:1])))).numpy()
        np.testing.assert_allclose(env.actions[0], expected[0], atol=1e-6)

    def test_probe_gates_refuse_with_the_real_policy(self) -> None:
        cases = [(ProbeEnv(recovery_schedule={0: 6}), "episode_recoveries_over_5"),
                 (ProbeEnv(recovery_schedule={index: 3 for index in range(8)}), "mean_recoveries_over_2"),
                 (ProbeEnv(recovery_schedule={0: 3}), "route_bin_cluster"),
                 (ProbeEnv(decisions=1), "fewer_than_6_episodes_reaching_64"),
                 (ProbeEnv(error="nonfinite observation"), "probe_refusals"),
                 (ProbeEnv(style_inputs=[0, 0]), "exact_one_hot_styles")]
        model = real_model()
        for env, expected in cases:
            with self.subTest(expected=expected), self.assertRaises(ppo_pilot.InitializationProbeError) as caught:
                ppo_pilot.run_initialization_probe(model, env)
            self.assertIn(expected, caught.exception.result["failures"])
        with self.assertRaises(ppo_pilot.InitializationProbeError) as caught:
            ppo_pilot.run_initialization_probe(model, ProbeEnv(drop=("intent",)))
        self.assertEqual(caught.exception.result["refusal_counts"], {"decode": 512})
        with self.assertRaises(ppo_pilot.InitializationProbeError) as caught:
            ppo_pilot.run_initialization_probe(model, ProbeEnv(recovery_schedule={0: 1}, drop=("recovery_events",)))
        self.assertIn("episode_0_recovery_event_count", caught.exception.result["failures"])

    def test_probe_deadline_is_not_a_refusal(self) -> None:
        ticks = iter(range(10000))
        with self.assertRaises(ppo_pilot.DeadlineReached):
            ppo_pilot.run_initialization_probe(real_model(), ProbeEnv(), deadline=100, clock=lambda: next(ticks))

    def test_wrong_bc_hash_refuses_before_any_decision(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            wrong = Path(temporary) / "actor.json"
            wrong.write_bytes(BC_ACTOR.read_bytes() + b"\n")
            with self.assertRaisesRegex(ppo_pilot.TransferError, "SHA-256 mismatch"):
                ppo_pilot.transfer_bc_actor(real_model().policy, wrong,
                                            expected_sha256=ppo_pilot.TRANSFER_BC_ACTOR_SHA256)


def record_train(events):
    """Stand-in for PPO.train: records the seam order and perturbs the actor without an optimizer."""
    def train(self):
        events.append(("train", int(self.num_timesteps)))
        with torch.no_grad():
            self.policy.actor.layers[0].bias.add_(1e-3)
    return train


def recorded_matrix_runner(events, source_commit=COMMIT):
    """Producer-shaped I1 documents bound to the exported actor; no Godot."""
    def runner(budget, actor_path, matrix, output_path, **kwargs):
        events.append(("validate", matrix, kwargs.get("classic")))
        document = matrix_document(matrix, actor=hashlib.sha256(Path(actor_path).read_bytes()).hexdigest())
        document["source_commit"] = source_commit
        Path(output_path).write_text(json.dumps(document))
        return {**document, "evaluation_record": {"matrix": matrix, "wall_seconds": 1.0, "outer_wall_seconds": 1.5}}
    return runner


class PostUpdateSeamLearnTests(unittest.TestCase):
    def run_seed(self, output: Path, *, episode_length: int):
        events: list[tuple] = []
        env = protocol_env(1811, episode_length=episode_length)
        budget = ppo_pilot.EvaluationBudget(1800.0, None)
        validator = ppo_pilot.make_matrix_validator(output, project=ROOT, godot="godot", source_commit=COMMIT,
                                                    budget=budget, classic={"mode": "out", "path": str(output / "c.json")},
                                                    matrix_runner=recorded_matrix_runner(events))

        def exporter(policy, checkpoint, actor):
            events.append(("export", int(checkpoint.stem.split("-")[-1])))
            return ppo_pilot.export_checkpoint_intent_actor(policy, checkpoint, actor)
        seam = PostUpdateCheckpoints(output, exporter=exporter, parity=ppo_pilot.export_parity_error,
                                     validate=validator)
        torch.manual_seed(1811)
        model = ppo_pilot.make_ppo(env, seed=1811, learning_rate=3e-4, model_class=ppo_pilot.SeamPPO,
                                   post_update=seam)
        ppo_pilot.transfer_bc_actor(model.policy, BC_ACTOR, expected_sha256=ppo_pilot.TRANSFER_BC_ACTOR_SHA256)
        callback = ppo_pilot.CurveCallback(time.monotonic() + 600, env=env)
        with patch.object(PPO, "train", record_train(events)):
            model.learn(total_timesteps=TRAINING_DECISIONS, callback=[callback], reset_num_timesteps=True)
        return model, seam, env, events

    def test_validated_actor_is_the_final_post_update_policy_and_exact_budget_terminal_completes(self) -> None:
        """R5: export, parity and matrix follow the 64th update; a 64-decision episode ends at 8,192."""
        with tempfile.TemporaryDirectory() as temporary:
            output = Path(temporary)
            model, seam, env, events = self.run_seed(output, episode_length=64)
            self.assertEqual((model.num_timesteps, model.optimized_decisions, model.updates_completed), (8192, 8192, 64))
            self.assertTrue(env.post_cap_placeholder)
            self.assertEqual(len(env.completed_episode_records), 128)
            self.assertEqual(events[-3:], [("train", 8192), ("export", 8192), ("validate", "final", {"mode": "out", "path": str(output / "c.json")})])
            self.assertEqual(events[events.index(("train", 4096)) + 1:events.index(("train", 4096)) + 3],
                             [("export", 4096), ("validate", "midpoint", None)])
            self.assertEqual([row["decision_steps"] for row in seam.checkpoints], list(CHECKPOINT_BOUNDARIES))
            actor = seam.validated_actor
            exported = json.loads(Path(actor["path"]).read_text())
            live = model.policy.actor.state_dict()
            self.assertEqual(exported["tensors"][1]["values"], live["layers.0.bias"].tolist())
            self.assertLessEqual(actor["parity_max_abs_error"], 1e-4)
            status, code, stop = ppo_pilot._verify_completed_seed(SimpleNamespace(), model, seam, None)
            self.assertEqual((status, code, stop), (SEED_PASSED_STATUS, ppo_pilot.ExitCode.OK, "decision_step_cap"))
            document = ppo_pilot._validation_document(SimpleNamespace(source_commit=COMMIT), seam)
            self.assertEqual(validation_hard_gates(document), [])
            self.assertEqual(document["final"]["actor_sha256"], actor["sha256"])
            self.assertEqual(document["final"]["checkpoint_sha256"], actor["checkpoint_sha256"])

    def test_live_episode_over_ten_recoveries_stops_before_completion(self) -> None:
        """R10: the stop sees the active episode, not only completed records."""
        env = protocol_env(1811, episode_length=10000, recoveries_at=lambda episode, decision: 1)
        torch.manual_seed(1811)
        model = ppo_pilot.make_ppo(env, seed=1811, learning_rate=3e-4, model_class=ppo_pilot.SeamPPO)
        callback = ppo_pilot.CurveCallback(time.monotonic() + 600, env=env)
        events: list = []
        with patch.object(PPO, "train", record_train(events)):
            model.learn(total_timesteps=TRAINING_DECISIONS, callback=[callback], reset_num_timesteps=True)
        self.assertEqual(callback.online_stop_reasons, ["episode_recoveries_over_10"])
        self.assertEqual((model.num_timesteps, model.optimized_decisions, events), (11, 0, []))
        self.assertEqual(env.completed_episode_records, [])
        self.assertEqual(env.active_episode_record["recoveries"], 11)

    def test_callback_deadline_raises_through_learn(self) -> None:
        env = protocol_env(1811)
        model = ppo_pilot.make_ppo(env, seed=1811, learning_rate=3e-4, model_class=ppo_pilot.SeamPPO)
        with patch.object(PPO, "train", record_train([])), self.assertRaises(ppo_pilot.DeadlineReached):
            model.learn(total_timesteps=TRAINING_DECISIONS,
                        callback=[ppo_pilot.CurveCallback(time.monotonic() - 1, env=env)])

    def test_bridge_refusals_are_classified_as_section_9_1_immediate_aborts(self) -> None:
        expected = {"revision": "reward_revision_mismatch", "unknown": "unknown_reward_component",
                    "missing": "reward_component_contract", "nonfinite": "nonfinite_reward",
                    "sum": "reward_component_contract"}
        for fault, category in expected.items():
            env = protocol_env(1811, fault=fault)
            env.reset()
            with self.assertRaises(bridge_env.BridgeError) as caught:
                env.step(np.zeros(4, dtype=np.float32))
            with self.subTest(fault=fault):
                self.assertEqual(ppo_pilot.classify_immediate_error(caught.exception), category)
        embedded = bridge_env.BridgeError("invalid bridge reward: {'observation_layout_revision': 'ai_shared_v2'}")
        self.assertEqual(ppo_pilot.classify_immediate_error(embedded), "nonfinite_reward")

    def test_every_real_reward_validator_refusal_maps_to_its_category(self) -> None:
        def response(**changes):
            components = {name: 0.0 for name in COMPONENTS}
            details = {"revision": bridge_env.INTENT_REWARD_REVISION, "components": components, "total": 0.0,
                       "unavailable": ["contact", "heavy_contact", "lane_reversal"], "episode_id": "e"}
            body = {"reward_revision": bridge_env.INTENT_REWARD_REVISION, "reward": 0.0, "reward_details": details}
            for key, value in changes.items():
                if key in body:
                    body[key] = value
                elif key in details:
                    details[key] = value
                else:
                    components[key] = value
            return body
        bridge_env.validate_intent_reward(response())
        cases = [(response(reward_revision="v1"), "reward_revision_mismatch"),
                 (response(revision="v1"), "reward_revision_mismatch"),
                 (response(style_bonus=0.0), "unknown_reward_component"),
                 (response(progress=float("nan")), "nonfinite_reward"),
                 (response(progress="1"), "nonfinite_reward"),
                 (response(contact=1.0), "reward_component_contract"),
                 (response(reward=float("inf")), "nonfinite_reward"),
                 (response(progress=0.5), "reward_component_contract"),
                 (response(recovery=-0.3), "reward_component_contract")]
        missing = response()
        del missing["reward_details"]["components"]["progress"]
        cases.append((missing, "reward_component_contract"))
        for body, category in cases:
            with self.subTest(category=category, body=body), self.assertRaises(bridge_env.BridgeError) as caught:
                bridge_env.validate_intent_reward(body)
            self.assertEqual(ppo_pilot.classify_immediate_error(caught.exception), category, str(caught.exception))


class MatrixRunnerTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temporary = tempfile.TemporaryDirectory()
        self.directory = Path(self.temporary.name)
        self.actor = self.directory / "actor.json"
        self.actor.write_text("{}")

    def tearDown(self) -> None:
        self.temporary.cleanup()

    def test_flags_are_accepted_by_the_real_runner_parser(self) -> None:
        """I1/I2 flags reach the real runner's Godot check, proving the parser accepted them."""
        reference = self.directory / "classic.json"
        reference.write_text("{}")
        cases = [("midpoint", None), ("final", {"mode": "out", "path": str(self.directory / "classic-out.json")}),
                 ("final", {"mode": "reference", "path": str(reference),
                            "sha256": hashlib.sha256(b"{}").hexdigest()})]
        for matrix, classic in cases:
            with self.subTest(matrix=matrix, classic=classic), \
                    self.assertRaisesRegex(ppo_pilot.TrainingValidationError, "Godot not found"):
                ppo_pilot.run_intent_matrix(self.actor, matrix, self.directory / f"{matrix}.json", project=ROOT,
                                            godot=str(self.directory / "no-godot"), timeout=60,
                                            source_commit=COMMIT, classic=classic)
        with self.assertRaisesRegex(ValueError, "exactly one Classic mode"):
            ppo_pilot.run_intent_matrix(self.actor, "final", self.directory / "f.json", project=ROOT, godot="godot",
                                        timeout=60, source_commit=COMMIT)
        with self.assertRaisesRegex(ValueError, "40-hex"):
            ppo_pilot.run_intent_matrix(self.actor, "midpoint", self.directory / "m.json", project=ROOT,
                                        godot="godot", timeout=60, source_commit="HEAD")

    def fake_runner(self, body: str) -> Path:
        runner = self.directory / "runner.sh"
        runner.write_text("#!/bin/sh\n" + body)
        runner.chmod(0o755)
        return runner

    def test_bounded_matrix_charges_i1_wall_and_refuses_invalid_or_inconsistent_results(self) -> None:
        document = matrix_document("midpoint", actor=hashlib.sha256(b"{}").hexdigest())
        source = self.directory / "document.json"
        source.write_text(json.dumps(document))
        output = self.directory / "out.json"
        runner = self.fake_runner(f'cp "{source}" "{output}"\nexit 0\n')
        budget = ppo_pilot.EvaluationBudget(300.0, None)
        result = ppo_pilot.bounded_matrix(budget, self.actor, "midpoint", output, project=ROOT, godot="godot",
                                          source_commit=COMMIT, runner=runner)
        self.assertEqual(budget.charged, 61.5)
        self.assertEqual(result["evaluation_record"]["rows_executed"], 54)
        output.unlink()
        inconsistent = self.fake_runner(f'cp "{source}" "{output}"\nexit 1\n')
        with self.assertRaisesRegex(ppo_pilot.TrainingValidationError, "unexpectedly"):
            ppo_pilot.bounded_matrix(budget, self.actor, "midpoint", output, project=ROOT, godot="godot",
                                     source_commit=COMMIT, runner=inconsistent)
        document["styles"][0]["rows"][0]["valid_finish"] = "true"
        source.write_text(json.dumps(document))
        output.unlink()
        with self.assertRaisesRegex(ppo_pilot.TrainingValidationError, "evidence invalid"):
            ppo_pilot.bounded_matrix(budget, self.actor, "midpoint", output, project=ROOT, godot="godot",
                                     source_commit=COMMIT, runner=runner)

    def test_timeouts_kill_the_process_group_and_name_the_binding_limit(self) -> None:
        marker = self.directory / "child.pid"
        runner = self.fake_runner(f'sleep 60 &\necho $! > "{marker}"\nwait\n')
        budget = ppo_pilot.EvaluationBudget(31.0, time.monotonic() + 600)
        with patch.object(ppo_pilot, "MIN_MATRIX_SECONDS", 0.5), patch.object(budget, "timeout", return_value=(1.0, "evaluation_budget")):
            started = time.monotonic()
            with self.assertRaises(ppo_pilot.EvaluationBudgetExhausted):
                ppo_pilot.bounded_matrix(budget, self.actor, "midpoint", self.directory / "o.json", project=ROOT,
                                         godot="godot", source_commit=COMMIT, runner=runner)
            self.assertLess(time.monotonic() - started, 15)
        child = int(marker.read_text())
        time.sleep(0.2)
        with self.assertRaises(ProcessLookupError):
            os.kill(child, 0)
        self.assertTrue(budget.records[-1]["killed"])
        self.assertGreater(budget.charged, 0.5)
        deadline_budget = ppo_pilot.EvaluationBudget(1800.0, time.monotonic() + 10)
        with self.assertRaises(ppo_pilot.DeadlineReached):
            ppo_pilot.bounded_matrix(deadline_budget, self.actor, "midpoint", self.directory / "d.json",
                                     project=ROOT, godot="godot", source_commit=COMMIT, runner=runner)
        exhausted = ppo_pilot.EvaluationBudget(10.0, None)
        with self.assertRaises(ppo_pilot.EvaluationBudgetExhausted):
            ppo_pilot.bounded_matrix(exhausted, self.actor, "midpoint", self.directory / "e.json", project=ROOT,
                                     godot="godot", source_commit=COMMIT, runner=runner)


class ProvenanceAndOutputTests(unittest.TestCase):
    def test_non_git_nested_and_wrong_commit_sources_are_refused(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            with self.assertRaisesRegex(iteration3.SourceRefused, "git"):
                iteration3.source_identity(Path(temporary), COMMIT)
        with self.assertRaisesRegex(iteration3.SourceRefused, "toplevel"):
            iteration3.source_identity(HERE, COMMIT)
        with self.assertRaisesRegex(iteration3.SourceRefused, "not the bound commit"):
            iteration3.source_identity(ROOT, "0" * 40)
        with self.assertRaisesRegex(iteration3.SourceRefused, "40-hex"):
            iteration3.source_identity(ROOT, "HEAD")

    def test_dirty_checkout_is_refused_unless_explicitly_check_only(self) -> None:
        head = subprocess.run(["git", "-C", str(ROOT), "rev-parse", "HEAD"], text=True, capture_output=True,
                              check=True).stdout.strip()
        status = subprocess.run(["git", "-C", str(ROOT), "status", "--porcelain", "--untracked-files=all"], text=True,
                                capture_output=True, check=True, env=dict(os.environ, GIT_OPTIONAL_LOCKS="0")).stdout
        if status.strip():
            with self.assertRaisesRegex(iteration3.SourceRefused, "uncommitted or untracked"):
                iteration3.source_identity(ROOT, head)
        identity = iteration3.source_identity(ROOT, head, allow_unfrozen=True)
        self.assertEqual(identity["frozen"], not status.strip())
        self.assertEqual(identity["source_commit"], head)

    def test_conditioned_outputs_never_overwrite_tracked_or_existing_runs(self) -> None:
        with self.assertRaisesRegex(ppo_pilot.OutputRefused, "below"):
            ppo_pilot.prepare_output(HERE / "artifacts" / "ppo", conditioned=True)
        work = ROOT / "work"
        work.mkdir(exist_ok=True)
        with tempfile.TemporaryDirectory(dir=work) as temporary:
            fresh = ppo_pilot.prepare_output(Path(temporary) / "seed-1811", conditioned=True)
            (fresh / "summary.json").write_text("{}")
            with self.assertRaisesRegex(ppo_pilot.OutputRefused, "not empty"):
                ppo_pilot.prepare_output(fresh, conditioned=True)
        with tempfile.TemporaryDirectory() as temporary:
            self.assertTrue(ppo_pilot.prepare_output(Path(temporary) / "outside", conditioned=True).is_dir())
        self.assertEqual(ppo_pilot.build_parser().parse_args([]).output, None)

    def test_cli_refusals_and_documented_distinct_exit_codes(self) -> None:
        for argv in (["--mode", "curriculum", "--seed", "1729", "--deadline-unix", "1"],
                     ["--mode", "probe", "--seed", "1811"],
                     ["--mode", "probe", "--seed", "1811", "--deadline-unix", "1", "--wall-cap-seconds", "600"],
                     ["--mode", "curriculum", "--seed", "1811", "--deadline-unix", "1", "--evaluation-budget-seconds", "10"],
                     ["--mode", "curriculum", "--seed", "1811", "--deadline-unix", "1", "--evaluation-budget-seconds",
                      "10", "--classic-out", "a", "--classic-reference", "b", "--classic-reference-sha256", "0" * 64],
                     ["--mode", "probe", "--seed", "1811", "--deadline-unix", "1", "--allow-unfrozen-source"]):
            with self.subTest(argv=argv), self.assertRaises(SystemExit) as caught, \
                    patch("sys.stderr", new=io.StringIO()):
                ppo_pilot.main(argv)
            self.assertEqual(caught.exception.code, 2)
        previous = signal.getsignal(signal.SIGTERM)
        try:
            code = ppo_pilot.main(["--mode", "dry-run", "--seed", "1811", "--deadline-unix", str(time.time() + 60),
                                   "--evaluation-budget-seconds", "10", "--source-commit", "0" * 40])
        finally:
            signal.signal(signal.SIGTERM, previous)
        self.assertEqual(code, ppo_pilot.ExitCode.PROVENANCE_REFUSED)
        for module, enum in ((ppo_pilot, ppo_pilot.ExitCode), (iteration3, iteration3.Exit)):
            values = [member.value for member in enum]
            self.assertEqual(len(values), len(set(values)))
            documented = {int(value) for value in re.findall(r"\b(\d{1,3}) ", module.__doc__)}
            self.assertTrue({value for value in values if value} <= documented, (module.__name__, values, documented))


def write_seed_outputs(run: Path, seed: int, *, passed: bool = True) -> dict:
    """On-disk seed evidence in the layout and summary shape ppo_pilot writes."""
    output = run / f"seed-{seed}"
    output.mkdir(parents=True)
    actor = output / "intent-v2-8192.json"
    actor.write_text(json.dumps({"seed": seed}))
    actor_sha = hashlib.sha256(actor.read_bytes()).hexdigest()
    documents = {}
    for count, matrix in ((4096, "midpoint"), (8192, "final")):
        checkpoint = output / f"checkpoint-{count}.pt"
        checkpoint.write_bytes(f"checkpoint {seed} {count}".encode())
        document = matrix_document(matrix, actor=actor_sha if matrix == "final" else "b" * 64,
                                   passes=(1 + (seed == 1812), 2))
        path = output / f"intent-matrix-{count}.json"
        path.write_text(json.dumps(document))
        documents[matrix] = {**document, "matrix_path": str(path), "matrix_sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
                             "checkpoint_path": str(checkpoint),
                             "checkpoint_sha256": hashlib.sha256(checkpoint.read_bytes()).hexdigest()}
    validated = {"path": str(actor), "sha256": actor_sha, "checkpoint_path": documents["final"]["checkpoint_path"],
                 "checkpoint_sha256": documents["final"]["checkpoint_sha256"],
                 "final_matrix_path": documents["final"]["matrix_path"],
                 "final_matrix_sha256": documents["final"]["matrix_sha256"]}
    summary = {"status": SEED_PASSED_STATUS if passed else "curriculum_seed_midpoint_validation_failed",
               "stop_reason": "decision_step_cap" if passed else "midpoint_validation_failure",
               "exit_code": 0 if passed else 77, "source": {"source_commit": COMMIT},
               "decision_steps_completed": 8192, "optimized_decision_steps": 8192,
               "validated_actor": validated if passed else None,
               "validation": {"passed": passed, "failures": [], "document": {
                   "manifest_sha256": documents["final"]["manifest_sha256"], "source_commit": COMMIT, **documents}}}
    digest = atomic_json(output / "summary.json", summary)
    return {"summary_path": str(output / "summary.json"), "summary_sha256": digest, "status": summary["status"],
            "stop_reason": summary["stop_reason"], "exit_code": summary["exit_code"]}


class Iteration3Tests(unittest.TestCase):
    def setUp(self) -> None:
        self.temporary = tempfile.TemporaryDirectory()
        self.run = Path(self.temporary.name)

    def tearDown(self) -> None:
        self.temporary.cleanup()

    def ledger(self, seeds: dict, decision: dict | None = None) -> iteration3.Ledger:
        experiment = iteration3.experiment_contract(ROOT)
        return iteration3.Ledger.create(self.run / "ledger.json", {
            "schema": iteration3.LEDGER_SCHEMA, "kind": "launch", "run_dir": str(self.run),
            "source": {"source_commit": COMMIT}, "experiment": experiment,
            "deadlines": {"launch_unix": time.time(), "iteration_unix": time.time() + 3600, "seeds": {}},
            "prior_consumption": {"prior_evaluation_seconds": 300.0, "check_only_decisions": 0, "prior_wall_seconds": 0},
            "consumption": iteration3.new_consumption(), "phases": [], "seeds": seeds,
            "seed_1812_decision": decision, "outcome": None})

    def test_selection_receipt_is_i3_and_rebuilt_from_evidence_bytes(self) -> None:
        seeds = {str(seed): write_seed_outputs(self.run, seed) for seed in (1811, 1812)}
        ledger = self.ledger(seeds)
        self.assertEqual(iteration3.run_selection(ledger), iteration3.Exit.OK)
        receipt_path = self.run / "selection_receipt.json"
        receipt = json.loads(receipt_path.read_text())
        self.assertEqual(set(receipt), {"schema", "selected_seed", "selected_actor_path", "selected_actor_sha256",
                                        "selected_checkpoint_sha256", "final_matrix_path", "final_matrix_sha256",
                                        "validation_manifest_sha256", "source_commit", "seeds", "created_utc"})
        self.assertEqual(receipt["schema"], "roadstorm.m4b3.selection_receipt.v1")
        self.assertEqual(receipt["selected_seed"], 1812)  # Equal recoveries; seed 1812 has the higher clean-pass rate.
        self.assertEqual(hashlib.sha256(Path(receipt["selected_actor_path"]).read_bytes()).hexdigest(),
                         receipt["selected_actor_sha256"])
        self.assertEqual(hashlib.sha256(Path(receipt["final_matrix_path"]).read_bytes()).hexdigest(),
                         receipt["final_matrix_sha256"])
        self.assertEqual(set(receipt["seeds"]), {"1811", "1812"})
        self.assertTrue(all({"status", "stop_reason"} <= set(entry) for entry in receipt["seeds"].values()))
        self.assertEqual(ledger.data["selection"]["receipt_sha256"], hashlib.sha256(receipt_path.read_bytes()).hexdigest())
        self.assertEqual(ledger.data["outcome"]["status"], "selected")
        self.assertEqual(iteration3.run_selection(ledger), iteration3.Exit.LEDGER_REFUSED)

    def test_tampered_evidence_and_unstarted_or_failed_seeds(self) -> None:
        seeds = {"1811": write_seed_outputs(self.run, 1811)}
        matrix = self.run / "seed-1811" / "intent-matrix-8192.json"
        matrix.write_text(matrix.read_text().replace('"wall_seconds": 61.5', '"wall_seconds": 61.6'))
        ledger = self.ledger(seeds, {"basis": "seed 1811 ended curriculum_seed_midpoint_validation_failed"})
        self.assertEqual(iteration3.run_selection(ledger), iteration3.Exit.LEDGER_REFUSED)
        failed_run = self.run / "failed"
        failed_run.mkdir()
        self.run = failed_run
        seeds = {"1811": write_seed_outputs(failed_run, 1811, passed=False)}
        ledger = self.ledger(seeds, {"basis": "operator decision pending"})
        self.assertEqual(iteration3.run_selection(ledger), iteration3.Exit.NO_ELIGIBLE_SEED)
        self.assertIn("status:curriculum_seed_midpoint_validation_failed", ledger.data["selection"]["error"])
        self.assertFalse((failed_run / "selection_receipt.json").exists())

    def test_seed_1812_decision_and_resume_gate(self) -> None:
        self.assertTrue(iteration3.seed_1812_decision({"status": SEED_PASSED_STATUS, "returncode": 0})["permitted"])
        for status, code in (("curriculum_seed_midpoint_validation_failed", 77), ("curriculum_seed_deadline_partial", 78),
                             ("curriculum_seed_immediate_abort", 79), (SEED_PASSED_STATUS, 1)):
            decision = iteration3.seed_1812_decision({"status": status, "returncode": code})
            self.assertFalse(decision["permitted"])
            self.assertTrue(decision["requires_operator_decision"])
        ledger = self.ledger({})
        ledger.data["phases"].append({"status": "curriculum_seed_final_validation_failed", "returncode": 81})
        with patch.object(iteration3, "run_seed", side_effect=AssertionError("1812 must not start")):
            code = iteration3._continue_after_1811(SimpleNamespace(), ledger)
        self.assertEqual(code, iteration3.Exit.SEED_1812_REQUIRES_OPERATOR_DECISION)
        self.assertEqual(ledger.data["outcome"]["status"], "awaiting_seed_1812_decision")
        with self.assertRaises(iteration3.LedgerRefused):
            iteration3.Ledger.create(self.run / "ledger.json", {})

    def test_section_3_7_projection_and_iteration_caps(self) -> None:
        caps = iteration3.experiment_contract(ROOT)["caps"]
        probe = {"timing": {"decisions_per_second": 46.5, "setup_seconds_before_probe": 20.0}}
        projection = iteration3.launch_projection(probe, prior_evaluation_seconds=0.0, consumed_decisions=512,
                                                  caps=caps, elapsed_iteration_seconds=0.0, iteration_seconds=28800)
        self.assertTrue(projection["pass"], projection)
        self.assertEqual(projection["evaluation_rows"]["total"], 108 + 324 + 81 + 162)
        self.assertAlmostEqual(projection["seconds_per_evaluation_row"], 515 / 243)
        slow = iteration3.launch_projection({"timing": {"decisions_per_second": 6.0}}, prior_evaluation_seconds=0.0,
                                            consumed_decisions=512, caps=caps, elapsed_iteration_seconds=0.0,
                                            iteration_seconds=28800)
        self.assertIn("training_projection_over_20_minutes", slow["failures"])
        self.assertIn("evaluation_projection_over_30_minutes", slow["failures"])
        tight = iteration3.launch_projection(probe, prior_evaluation_seconds=400.0, consumed_decisions=499000,
                                             caps=caps, elapsed_iteration_seconds=28000, iteration_seconds=28800)
        self.assertTrue({"evaluation_projection_over_30_minutes", "iteration_decision_projection_over_cap",
                         "iteration_wall_projection_over_cap"} <= set(tight["failures"]))
        fast = iteration3.launch_projection({"timing": {"decisions_per_second": 400.0}}, prior_evaluation_seconds=0.0,
                                            consumed_decisions=0, caps=caps, elapsed_iteration_seconds=0.0,
                                            iteration_seconds=28800)
        self.assertEqual(fast["v2_slowdown_factor"], 1.0)
        self.assertFalse(iteration3.launch_projection({"timing": {}}, prior_evaluation_seconds=0.0, consumed_decisions=0,
                                                      caps=caps, elapsed_iteration_seconds=0.0,
                                                      iteration_seconds=28800)["pass"])
        ledger = self.ledger({})
        ledger.data["consumption"]["consumed_decisions"] = 495000
        self.assertEqual(iteration3._iteration_check(ledger, 8192), "iteration_decision_cap")
        ledger.data["consumption"]["consumed_decisions"] = 0
        ledger.data["deadlines"]["iteration_unix"] = time.time() - 1
        self.assertEqual(iteration3._iteration_check(ledger, 8192), "iteration_hour_cap")
        self.assertEqual(iteration3._evaluation_remaining(ledger), 1800.0 - 300.0)

    def test_phase_runner_terminates_the_child_group_at_the_deadline(self) -> None:
        marker = self.run / "grandchild.pid"
        script = self.run / "child.sh"
        script.write_text(f'#!/bin/sh\ntrap "" TERM\nsleep 120 &\necho $! > "{marker}"\nwait\n')
        script.chmod(0o755)
        with patch.object(iteration3, "KILL_GRACE_SECONDS", 1.0):
            run = iteration3.run_phase([str(script)], cwd=self.run, deadline_unix=time.time() + 1.0,
                                       log_path=self.run / "child.log")
        self.assertEqual(run["orchestrator_signal"], "SIGKILL")
        self.assertLess(run["wall_seconds"], 10)
        time.sleep(0.2)
        with self.assertRaises(ProcessLookupError):
            os.kill(int(marker.read_text()), 0)

    def test_experiment_caps_are_read_from_the_preregistered_manifest(self) -> None:
        contract = iteration3.experiment_contract(ROOT)
        self.assertEqual(contract["caps"], {"iteration_decisions": 500000, "iteration_local_machine_hours": 8,
                                            "per_training_seed_decisions": 8192, "per_training_seed_minutes": 20,
                                            "all_evaluation_minutes": 30, "probe_minutes": 2})
        self.assertEqual(contract["classification"], "third and final pilot iteration")

    def test_shared_lock_defaults_to_the_source_checkout_and_is_exclusive(self) -> None:
        parser = iteration3.build_parser()
        default = parser.parse_args(["launch", "--source-commit", COMMIT, "--authorization", "a",
                                     "--prior-evaluation-seconds", "0", "--prior-evaluation-note", "n",
                                     "--historical-check-only-decisions", "0", "--historical-check-only-source", "s"])
        self.assertEqual(iteration3._lock_path(default), (ROOT / iteration3.SHARED_LOCK).resolve())
        lock_file = self.run / "shared.lock"
        explicit = parser.parse_args(["dry-run", "--source-commit", COMMIT, "--godot-lock", str(lock_file)])
        held = iteration3.GodotLock(iteration3._lock_path(explicit), 1.0)
        try:
            with self.assertRaises(TimeoutError):
                iteration3.GodotLock(lock_file, 1.0)
        finally:
            held.close()
        iteration3.GodotLock(lock_file, 1.0).close()


if __name__ == "__main__":
    unittest.main(verbosity=2)
