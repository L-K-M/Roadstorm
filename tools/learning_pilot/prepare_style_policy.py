#!/usr/bin/env python3
"""Generate the evaluation-only policy overlay that fixes actor style inputs.

Product code remains unchanged. The committed observation validator runs first;
only the two style feature values are then replaced immediately before inference.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ANCHOR = '\tvar features := PackedFloat64Array()\n'
INSERT = '''\tstyle_overlay_features = PackedFloat64Array()
\tif actor_path == STYLE_ACTOR_PATH:
\t\tvar style_error := _validate_style_overlay()
\t\tif not style_error.is_empty():
\t\t\tlast_error = "invalid_style_overlay: " + style_error
\t\t\treturn PackedFloat64Array()
\t\tvar styled: Dictionary = observation.duplicate(true)
\t\tstyled["style"] = STYLE_OVERLAY_EXPECTED_STYLE
\t\tvar styled_features: Array = styled["feature_vector"]
\t\tstyled_features[60] = float(_style_card["style_inputs"][0])
\t\tstyled_features[61] = float(_style_card["style_inputs"][1])
\t\tobservation = styled
\telif actor_path != BC_ACTOR_PATH or _style_actor_sha256() != BC_CONTROL_SHA256:
\t\tlast_error = "invalid_style_overlay: unexpected evaluation actor path or BC control hash"
\t\treturn PackedFloat64Array()
'''
HELPERS = '''
## Generated evaluation overlay markers. Never copy into product policy.
const STYLE_OVERLAY_GENERATED := true
const STYLE_OVERLAY_EXPECTED_STYLE := "__STYLE__"
const STYLE_ACTOR_PATH := "res://tools/learning_pilot/artifacts/ppo/actor.json"
const BC_ACTOR_PATH := "res://tools/learning_pilot/artifacts/actor.json"
const STYLE_CARD_PATH := "res://tools/learning_pilot/artifacts/ppo/model_card.json"
const PPO_CARD_SCHEMA := "roadstorm.learning_pilot.ppo_model_card.v1"
const BC_CONTROL_SHA256 := "131ecf06c37fe5d0c7707188b7b15bec250b5aeda3ec4310711d82f04b826278"
var _style_card: Variant
var style_card_path := STYLE_CARD_PATH
var style_overlay_features := PackedFloat64Array()


func _validate_style_overlay() -> String:
	if not (_style_card is Dictionary):
		var card_text := FileAccess.get_file_as_string(style_card_path)
		var parser := JSON.new()
		var parse_error := parser.parse(card_text)
		if parse_error != OK:
			return "evaluation model card is not valid JSON: %s (bytes=%d)" % [parser.get_error_message(), card_text.length()]
		var parsed: Variant = parser.data
		if not (parsed is Dictionary):
			return "evaluation model card must be an object"
		_style_card = parsed
	if str(_style_card.get("schema", "")) != PPO_CARD_SCHEMA:
		return "evaluation model card must use roadstorm.learning_pilot.ppo_model_card.v1"
	if str(_style_card.get("style", "")) != STYLE_OVERLAY_EXPECTED_STYLE:
		return "evaluation model card style does not match generated overlay"
	var values: Variant = _style_card.get("style_inputs")
	if not (values is Array) or values.size() != 2:
		return "evaluation style_inputs must contain two values"
	var expected := [1.0, 0.0] if STYLE_OVERLAY_EXPECTED_STYLE == "surge" else [0.0, 1.0]
	for index in 2:
		if not _number(values[index], expected[index]):
			return "evaluation style_inputs must be the exact finite one-hot pair for %s" % STYLE_OVERLAY_EXPECTED_STYLE
	var expected_hash := str(_style_card.get("model_sha256", ""))
	if expected_hash.length() != 64 or not _sha256_text(expected_hash):
		return "evaluation model card has no valid 64-character SHA-256"
	var actor_hash := _style_actor_sha256()
	if actor_hash != expected_hash:
		return "evaluation actor SHA-256 does not match model card"
	return ""


func _style_command(action: PackedFloat64Array) -> DriverCommand:
	if action.size() != 4:
		return _refuse("inference_refused", inference.last_error)
	var command := DriverCommand.create(
		action[0],
		(action[1] + 1.0) * 0.5,
		(action[2] + 1.0) * 0.5,
		(action[3] + 1.0) * 0.5,
		false,
		false
	)
	if command == null or not command.is_normalized():
		return _refuse("invalid_command", "actor output could not form a normalized DriverCommand")
	return command


func _style_actor_sha256() -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(FileAccess.get_file_as_bytes(actor_path))
	return context.finish().hex_encode()


func _sha256_text(value: String) -> bool:
	for character in value:
		if not (character in "0123456789abcdef"):
			return false
	return true
'''


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--style", choices=("surge", "switch"), required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    output = args.output.resolve()
    try:
        relative = output.relative_to(ROOT)
    except ValueError:
        relative = None
    if relative is not None and relative.parts and relative.parts[0] != "work":
        raise SystemExit("evaluation overlay must be generated under the ignored work/ directory")
    source = (ROOT / "src/learning/roadstormer_policy.gd").read_text()
    if source.count(ANCHOR) != 1:
        raise SystemExit("policy anchor is not unique")
    generated = source.replace(ANCHOR, INSERT + ANCHOR)
    inference_anchor = "\tvar action := inference.predict(features)\n"
    if generated.count(inference_anchor) != 1:
        raise SystemExit("policy inference anchor is not unique")
    generated = generated.replace(inference_anchor,
                                  "\tstyle_overlay_features = features\n" + inference_anchor)
    generated = generated.replace("\n\n## Loads an actor document.", HELPERS + "\n\n## Loads an actor document.")
    generated = generated.replace("__STYLE__", args.style)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(generated)
    print(json.dumps({"path": str(args.output), "style": args.style,
                      "source_sha256": hashlib.sha256(source.encode()).hexdigest(),
                      "generated_sha256": hashlib.sha256(generated.encode()).hexdigest()}, sort_keys=True))


if __name__ == "__main__":
    main()
