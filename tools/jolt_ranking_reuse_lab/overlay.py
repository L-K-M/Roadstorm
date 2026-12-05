#!/usr/bin/env python3
"""Build isolated test-only overlays from the final production race files.

This script never writes to the production tree. It is used by
run_validation.sh to create disposable baseline/instrumented copies under the
task-private temporary directory.
"""

from __future__ import annotations

import pathlib
import sys


def replace_once(text: str, old: str, new: str, label: str) -> str:
    count = text.count(old)
    if count != 1:
        raise SystemExit(f"overlay anchor {label!r} matched {count} times")
    return text.replace(old, new, 1)


def instrumented_backend(text: str) -> str:
    text = replace_once(
        text,
        "var last_invalid_world_recoveries: Array[String] = []\n\nfunc owner_simulation():",
        "var last_invalid_world_recoveries: Array[String] = []\n\n"
        "## Test-only instrumentation. This file is an isolated overlay, never\n"
        "## the production source.\n"
        "var ranking_reuse_enabled := true\n"
        "var ranking_override: Array = []\n"
        "var ranking_reverse := false\n"
        "var ranking_trace_enabled := false\n"
        "var ranking_trace: Array = []\n\n"
        "func owner_simulation():",
        "fields",
    )
    text = replace_once(
        text,
        "\tvar ranked_ids: Array = owner_simulation().state.ranking()\n"
        "\tfor id in ranked_ids:",
        "\tvar ranked_ids: Array = owner_simulation().state.ranking()\n"
        "\tif ranking_trace_enabled:\n"
        "\t\tif not ranking_override.is_empty():\n"
        "\t\t\tranked_ids = ranking_override.duplicate()\n"
        "\t\tif ranking_reverse:\n"
        "\t\t\tranked_ids.reverse()\n"
        "\tvar tick_trace: Dictionary = {}\n"
        "\tif ranking_trace_enabled:\n"
        "\t\ttick_trace = {\n"
        "\t\t\t\"tick\": owner_simulation().state.race_ticks,\n"
        "\t\t\t\"ranking\": ranked_ids.duplicate(),\n"
        "\t\t\t\"observations\": [],\n"
        "\t\t\t\"replan\": [],\n"
        "\t\t\t\"recovered\": [],\n"
        "\t\t}\n"
        "\tvar command_by_id: Dictionary = {}\n"
        "\tfor id in ranked_ids:",
        "loop",
    )
    text = replace_once(
        text,
        "\t\t\titem.recovery_hold_ticks -= 1\n"
        "\t\t\trecovered[id] = true\n"
        "\t\t\tproposals.append(_zero_input(str(id), item, start))",
        "\t\t\titem.recovery_hold_ticks -= 1\n"
        "\t\t\trecovered[id] = true\n"
        "\t\t\tif ranking_trace_enabled:\n"
        "\t\t\t\tcommand_by_id[id] = [0.0, 0.0, 0.0, 0.0]\n"
        "\t\t\t\ttick_trace[\"recovered\"].append(str(id))\n"
        "\t\t\tproposals.append(_zero_input(str(id), item, start))",
        "recovery-hold",
    )
    text = replace_once(
        text,
        "\t\t\tlast_invalid_world_recoveries.append(id)\n"
        "\t\t\tinvalid_world_recoveries += 1\n"
        "\t\t\tstart = item.body.global_transform",
        "\t\t\tlast_invalid_world_recoveries.append(id)\n"
        "\t\t\tinvalid_world_recoveries += 1\n"
        "\t\t\tif ranking_trace_enabled:\n"
        "\t\t\t\tcommand_by_id[id] = [0.0, 0.0, 0.0, 0.0]\n"
        "\t\t\t\ttick_trace[\"recovered\"].append(str(id))\n"
        "\t\t\tstart = item.body.global_transform",
        "invalid-world",
    )
    text = replace_once(
        text,
        "\t\tvar command = runtime.command\n"
        "\t\tvar observation: ClassicPlanner.ClassicObservation = owner_simulation()._observation(\n"
        "\t\t\tparticipant, runtime, ranked_ids)\n"
        "\t\tvar accepted_grounded_follow := false\n"
        "\t\tif owner_simulation()._needs_replan(owner_simulation().state.race_ticks, runtime):\n"
        "\t\t\tvar plan = runtime.planner.plan(observation, runtime.personality)",
        "\t\tvar command = runtime.command\n"
        "\t\tvar observation_ranking: Array = ranked_ids if ranking_reuse_enabled else []\n"
        "\t\tvar observation: ClassicPlanner.ClassicObservation = owner_simulation()._observation(\n"
        "\t\t\tparticipant, runtime, observation_ranking, tick_trace)\n"
        "\t\tvar accepted_grounded_follow := false\n"
        "\t\tif owner_simulation()._needs_replan(owner_simulation().state.race_ticks, runtime):\n"
        "\t\t\tif ranking_trace_enabled:\n"
        "\t\t\t\ttick_trace[\"replan\"].append(str(id))\n"
        "\t\t\tvar plan = runtime.planner.plan(observation, runtime.personality)",
        "observation",
    )
    text = replace_once(
        text,
        "\t\truntime.command = command\n"
        "\t\truntime.executed_command = command\n"
        "\t\tvar drift: Dictionary = {}",
        "\t\truntime.command = command\n"
        "\t\truntime.executed_command = command\n"
        "\t\tif ranking_trace_enabled:\n"
        "\t\t\tcommand_by_id[id] = [command.steer, command.throttle, command.brake, command.handbrake]\n"
        "\t\tvar drift: Dictionary = {}",
        "command",
    )
    text = replace_once(
        text,
        "\t\tinput.respawn_immune = owner_simulation().rules.is_immune(str(id))\n"
        "\t\tproposals.append(input)\n"
        "\tvar probe := TrackedProbe.new()",
        "\t\tinput.respawn_immune = owner_simulation().rules.is_immune(str(id))\n"
        "\t\tproposals.append(input)\n"
        "\tif ranking_trace_enabled:\n"
        "\t\tvar proposal_order: Array = []\n"
        "\t\tfor input: MotionTick.CarInput in proposals:\n"
        "\t\t\tproposal_order.append(input.id)\n"
        "\t\ttick_trace[\"proposal_order\"] = proposal_order\n"
        "\t\ttick_trace[\"commands\"] = command_by_id.duplicate(true)\n"
        "\tvar probe := TrackedProbe.new()",
        "proposal-order",
    )
    text = replace_once(
        text,
        "\tif not last_result.ok:\n"
        "\t\treturn _refuse(\"Jolt tick refused: \" + last_result.reason)\n"
        "\tvar tick_inputs: Dictionary = {}",
        "\tif not last_result.ok:\n"
        "\t\treturn _refuse(\"Jolt tick refused: \" + last_result.reason)\n"
        "\tif ranking_trace_enabled:\n"
        "\t\tvar segment_count := 0\n"
        "\t\tfor car_result: MotionTick.CarResult in last_result.cars:\n"
        "\t\t\tsegment_count += car_result.ordered_segments.size()\n"
        "\t\ttick_trace[\"invalid_recoveries\"] = last_invalid_world_recoveries.duplicate()\n"
        "\t\ttick_trace[\"result\"] = {\n"
        "\t\t\t\"ok\": last_result.ok,\n"
        "\t\t\t\"status\": last_result.status,\n"
        "\t\t\t\"segments\": segment_count,\n"
        "\t\t\t\"walls\": last_result.wall_witnesses.size(),\n"
        "\t\t\t\"pairs\": last_result.pair_witnesses.size(),\n"
        "\t\t\t\"probe_calls\": last_result.probe_calls,\n"
        "\t\t\t\"probe_faults\": last_result.probe_faults,\n"
        "\t\t\t\"discrepancy_m\": last_result.prediction_commit_discrepancy_m,\n"
        "\t\t}\n"
        "\t\tranking_trace.append(tick_trace)\n"
        "\tvar tick_inputs: Dictionary = {}",
        "result-trace",
    )
    return text


def instrumented_simulation(text: str) -> str:
    text = replace_once(
        text,
        "func _observation(p_participant: RaceState.RaceParticipant, p_runtime: CarRuntime,\n"
        "\t\tp_ranking: Array = []) -> ClassicPlanner.ClassicObservation:",
        "func _observation(p_participant: RaceState.RaceParticipant, p_runtime: CarRuntime,\n"
        "\t\tp_ranking: Array = [], p_trace: Dictionary = {}) -> ClassicPlanner.ClassicObservation:",
        "signature",
    )
    text = replace_once(
        text,
        "\t\tobservation.neighbors.append(neighbour)\n"
        "\treturn observation",
        "\t\tobservation.neighbors.append(neighbour)\n"
        "\tif not p_trace.is_empty():\n"
        "\t\tvar traced_neighbors: Array = []\n"
        "\t\tfor neighbour: ClassicPlanner.Neighbor in observation.neighbors:\n"
        "\t\t\ttraced_neighbors.append({\n"
        "\t\t\t\t\"participant_id\": neighbour.participant_id,\n"
        "\t\t\t\t\"route_gap_m\": neighbour.route_gap_m,\n"
        "\t\t\t\t\"lateral_gap_m\": neighbour.lateral_gap_m,\n"
        "\t\t\t\t\"rel_forward_speed_m_s\": neighbour.rel_forward_speed_m_s,\n"
        "\t\t\t\t\"rel_lateral_speed_m_s\": neighbour.rel_lateral_speed_m_s,\n"
        "\t\t\t})\n"
        "\t\tp_trace[\"observations\"].append({\n"
        "\t\t\t\"participant_id\": p_participant.participant_id,\n"
        "\t\t\t\"ranking\": ranking.duplicate(),\n"
        "\t\t\t\"neighbors\": traced_neighbors,\n"
        "\t\t})\n"
        "\treturn observation",
        "trace",
    )
    return text


def baseline_backend(text: str) -> str:
    text = replace_once(
        text,
        "\tvar tick_duration_s: float = 1.0 / owner_simulation().state.tick_rate_hz\n"
        "\t# One pre-advance ranking is shared by the proposal loop and every\n"
        "\t# observation in this loop. No participant status/lap/gate/progress field is\n"
        "\t# written between this read and the last `_observation` call below;\n"
        "\t# `_recover_invalid_world` only changes body/runtime/rules state. The first\n"
        "\t# `state.advance_tick` of the tick is later, so the next step recomputes it.\n"
        "\tvar ranked_ids: Array = owner_simulation().state.ranking()\n"
        "\tfor id in ranked_ids:",
        "\tvar tick_duration_s: float = 1.0 / owner_simulation().state.tick_rate_hz\n"
        "\tfor id in owner_simulation().state.ranking():",
        "loop",
    )
    text = replace_once(
        text,
        "\t\tvar command = runtime.command\n"
        "\t\tvar observation: ClassicPlanner.ClassicObservation = owner_simulation()._observation(\n"
        "\t\t\tparticipant, runtime, ranked_ids)",
        "\t\tvar command = runtime.command\n"
        "\t\tvar observation: ClassicPlanner.ClassicObservation = owner_simulation()._observation(participant, runtime)",
        "observation",
    )
    return text


def baseline_simulation(text: str) -> str:
    text = replace_once(
        text,
        "func _observation(p_participant: RaceState.RaceParticipant, p_runtime: CarRuntime,\n"
        "\t\tp_ranking: Array = []) -> ClassicPlanner.ClassicObservation:",
        "func _observation(p_participant: RaceState.RaceParticipant, p_runtime: CarRuntime) -> ClassicPlanner.ClassicObservation:",
        "signature",
    )
    text = replace_once(
        text,
        "\t# An empty ranking keeps the historical per-caller `state.ranking()` read.\n"
        "\t# A non-empty ranking is a caller-owned pre-advance snapshot.\n"
        "\tvar ranking: Array = p_ranking if not p_ranking.is_empty() else state.ranking()\n"
        "\tfor other_id in ranking:",
        "\tfor other_id in state.ranking():",
        "ranking",
    )
    return text


def main() -> None:
    if len(sys.argv) != 4:
        raise SystemExit("usage: overlay.py {instrumented|baseline} SOURCE_DIR DEST_DIR")
    mode, source_dir, dest_dir = sys.argv[1], pathlib.Path(sys.argv[2]), pathlib.Path(sys.argv[3])
    backend_path = source_dir / "src/race/race_jolt_backend.gd"
    sim_path = source_dir / "src/race/race_simulation.gd"
    backend = backend_path.read_text()
    sim = sim_path.read_text()
    if mode == "instrumented":
        backend = instrumented_backend(backend)
        sim = instrumented_simulation(sim)
    elif mode == "baseline":
        backend = baseline_backend(backend)
        sim = baseline_simulation(sim)
    else:
        raise SystemExit(f"unknown overlay mode {mode!r}")
    (dest_dir / "src/race/race_jolt_backend.gd").write_text(backend)
    (dest_dir / "src/race/race_simulation.gd").write_text(sim)


if __name__ == "__main__":
    main()