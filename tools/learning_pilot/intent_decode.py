#!/usr/bin/env python3
"""Reference for roadstorm.intent_action.v2 decode/safety semantics only.

This is not actor inference and not a replacement for the GDScript follower.
The GDScript planner remains authoritative for commands and runtime safety.
"""
from __future__ import annotations

import copy
import math

ACTION_REVISION = "roadstorm.intent_action.v2"
V1_REVISIONS = ("", "roadstorm.raw_controls.v1")
SPEED_INTERVALS = {"rookie": (0.70, 0.82), "racer": (0.80, 0.90), "expert": (0.88, 0.98)}


def validate_actor_document(document: dict) -> str:
    if not isinstance(document, dict):
        return "actor_document_required"
    revision_value = document.get("decode_revision", "")
    if not isinstance(revision_value, str):
        return "decode_revision_must_be_string"
    revision = revision_value
    if revision in V1_REVISIONS:
        return ""
    if revision != ACTION_REVISION:
        return "unknown_decode_revision"
    action = document.get("action")
    if not isinstance(action, dict):
        return "action_contract_required"
    if not isinstance(action.get("decode_revision"), str) or action["decode_revision"] != ACTION_REVISION:
        return "action.decode_revision_mismatch"
    if not isinstance(action.get("order"), str) or action["order"] != "lateral_target,desired_speed_fraction,commitment,drift_preference":
        return "action.order_mismatch"
    if type(action.get("count")) is not int or action["count"] != 4:
        return "action.count_must_be_4"
    return ""


def _finite(value) -> bool:
    return isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value)


def _clip(value: float) -> float:
    return max(-1.0, min(1.0, value))


def _sign(value: float) -> float:
    return (value > 0) - (value < 0)


def decode_intent(observation: dict, action: list[float], context: dict,
                  state: dict | None = None) -> dict:
    """Return explicit refusal or proposed/ordinary/corrected intent stages.

    State keys match ClassicPlanner.PlannerState. It is mutated only after all
    refusal checks. The caller owns state per participant.
    """
    state = state if state is not None else {"reset_generation": 0, "history_valid": True,
        "post_reset_defaults_applied": False, "executed_drift_preference": "grip",
        "executed_label": "wait", "commit_started_tick": -1}
    def refused(code: str, detail: str) -> dict:
        return {"ok": False, "error": f"{code}: {detail}"}
    if not isinstance(observation, dict) or observation.get("schema_version") != "1.0.0":
        return refused("invalid_observation", "schema_version must be 1.0.0")
    if observation.get("difficulty") not in SPEED_INTERVALS:
        return refused("invalid_observation", "difficulty must be rookie, racer or expert")
    features = observation.get("feature_vector")
    if not isinstance(features, list) or len(features) != 64 or not all(_finite(v) and -1 <= v <= 1 for v in features):
        return refused("invalid_observation", "feature_vector must contain 64 finite unit values")
    if observation.get("fallback", {}).get("active"):
        return refused("invalid_observation", "observation fallback is active")
    if observation.get("style") not in ("surge", "switch") or features[60] + features[61] != 1:
        return refused("invalid_style", "exactly one style one-hot is required")
    if (observation["style"] == "surge" and features[60] != 1) or (observation["style"] == "switch" and features[61] != 1):
        return refused("invalid_style", "style metadata does not match one-hot")
    if not isinstance(action, list) or len(action) != 4 or not all(_finite(v) and -1 <= v <= 1 for v in action):
        return refused("invalid_action", "four finite actions in [-1,1] required")
    if not isinstance(context, dict):
        return refused("invalid_context", "context must be an object")
    for key in ("road_width_m", "car_width_m", "top_speed_m_s"):
        if not _finite(context.get(key)) or context[key] <= 0:
            return refused("invalid_context", f"{key} must be finite and positive")
    corridor = (context["road_width_m"] - context["car_width_m"]) / 2 - 0.5
    if corridor <= 0:
        return refused("invalid_observation", "zero or negative legal corridor")
    reset_generation = int(observation.get("reset", {}).get("reset_generation", 0))
    if reset_generation > state["reset_generation"]:
        state.update(reset_generation=reset_generation,
                     executed_drift_preference="grip" if observation.get("masks", {}).get("history_valid", 1) else "none",
                     executed_label="wait", commit_started_tick=-1)
    state["history_valid"] = bool(observation.get("masks", {}).get("history_valid", 1))
    state["post_reset_defaults_applied"] = bool(observation.get("reset", {}).get("post_reset_defaults_applied", False))
    tick = int(observation["sampled_tick"])
    lateral = action[0]
    pace = (action[1] + 1) / 2
    low, high = SPEED_INTERVALS[observation["difficulty"]]
    speed = context["top_speed_m_s"] * (low + pace * (high - low))
    commit = "follow" if action[2] < -1 / 3 else "commit_pass" if action[2] > 1 / 3 else "wait"
    drift = "drift" if action[3] > 0.25 else "grip" if action[3] < -0.25 else "retain"
    executed = commit
    started = None
    if state["executed_label"] == "commit_pass" and state["commit_started_tick"] >= 0:
        if tick - state["commit_started_tick"] < 24:
            executed, started = "commit_pass", state["commit_started_tick"]
        elif commit == "commit_pass":
            started = tick
    elif commit == "commit_pass":
        started = tick
    drift_executed = drift if drift in ("drift", "grip") else (
        "none" if not state["history_valid"] or state["post_reset_defaults_applied"] else state["executed_drift_preference"])
    proposed = {"lateral_target_norm": lateral, "decoded_offset_m": lateral * corridor,
                "pace_norm": pace, "target_speed_m_s": speed, "commitment_raw": action[2],
                "commitment_label": commit, "drift_raw": action[3], "drift_label": drift}
    corrected = copy.deepcopy(proposed)
    corrections = []
    emergency = ""
    if features[11] <= 0.5:
        emergency = "invalid_progress_direction"
    elif features[6] <= 0.5:
        emergency = "airborne_state_not_supported"
    if not emergency:
        applied = corrected["decoded_offset_m"]
        contact_category = "road"
        safe_speed = math.inf
        for slot in range(4):
            if features[32 + slot * 6] <= 0.5:
                continue
            base = 27 + slot * 6
            gap = features[base] * 70
            other_lateral = features[base + 1] * 10
            relative = features[base + 2] * 40
            width = features[base + 4] * 3
            required = (context["car_width_m"] + width) / 2 + 0.3
            if 0 < gap < 4 and relative < -2 and abs(applied - other_lateral) < required * 0.75:
                emergency = "contact_rule_intent_unsafe"
                break
            if not abs(applied - other_lateral) >= required and 0 < gap <= 40 and relative < -0.5:
                leader_speed = features[0] * context["top_speed_m_s"] + relative
                safe_speed = min(safe_speed, max(leader_speed + max(0, (gap - 4) / 3), leader_speed + relative * 0.5))
            if abs(gap) > 12 or abs(applied - other_lateral) >= required:
                continue
            away = _sign(other_lateral - applied)
            if away == 0:
                away = -_sign(applied) if abs(applied) > 1e-6 else 1
            candidate = max(-corridor, min(corridor, other_lateral + away * required))
            if abs(candidate - other_lateral) < required * 0.9:
                candidate = max(-corridor, min(corridor, -applied))
            if abs(candidate - other_lateral) < required * 0.9:
                if 0 < gap < 4 and relative < -2:
                    emergency = "contact_rule_intent_unsafe"
                candidate = 0.0
            applied = candidate
        if not emergency:
            if abs(applied - proposed["decoded_offset_m"]) > 1e-9:
                contact_category = "contact_rule" if applied != max(-corridor, min(corridor, proposed["decoded_offset_m"])) else "road"
                corrections.append({"field": "lateral.decoded_offset_m", "category": contact_category,
                                    "proposed": proposed["decoded_offset_m"], "applied": applied})
                corrected["decoded_offset_m"] = applied
            applied_speed = min(max(0, min(speed, context["top_speed_m_s"])), safe_speed)
            if abs(applied_speed - speed) > 1e-9:
                corrections.append({"field": "pace.target_speed_m_s",
                                    "category": "contact_rule" if safe_speed < math.inf else "physical_capability",
                                    "proposed": speed, "applied": applied_speed})
                corrected["target_speed_m_s"] = applied_speed
    if emergency:
        executed, started, drift_executed = "wait", None, drift_executed
        corrections = []
    state.update(executed_label=executed, commit_started_tick=started if executed == "commit_pass" else -1,
                 executed_drift_preference=drift_executed)
    corrected.update(executed_label=executed, commit_started_tick=started,
                     drift_preference=drift_executed, interrupted=bool(emergency),
                     interruption_reason=emergency or None, emergency=emergency or None)
    return {"ok": True, "proposed": proposed, "ordinary": copy.deepcopy(proposed),
            "corrected": corrected, "corrections": corrections, "emergency": emergency or None,
            "intervened": bool(corrections or emergency), "state": copy.deepcopy(state)}
