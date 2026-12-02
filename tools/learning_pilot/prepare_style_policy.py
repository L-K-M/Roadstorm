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
INSERT = '''\tvar style_card: Variant = JSON.parse_string(FileAccess.get_file_as_string(
\t\t"res://tools/learning_pilot/artifacts/ppo/model_card.json"))
\tif style_card is Dictionary and str(style_card.get("style", "none")) in ["surge", "switch"]:
\t\tvar values: Variant = style_card.get("style_inputs", [])
\t\tif not values is Array or values.size() != 2:
\t\t\treturn _refuse("invalid_observation", "evaluation style_inputs must contain two values")
\t\tvar styled: Dictionary = observation.duplicate(true)
\t\tstyled["style"] = str(style_card["style"])
\t\tvar styled_features: Array = styled["feature_vector"]
\t\tstyled_features[60] = float(values[0])
\t\tstyled_features[61] = float(values[1])
\t\tobservation = styled
'''


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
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
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(generated)
    print(json.dumps({"path": str(args.output), "source_sha256": hashlib.sha256(source.encode()).hexdigest(),
                      "generated_sha256": hashlib.sha256(generated.encode()).hexdigest()}, sort_keys=True))


if __name__ == "__main__":
    main()
