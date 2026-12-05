# Experimental Jolt learning transport

This private-lab entry point connects the existing local JSONL request handler
to a real eight-car Jolt training host. It is not selected by the training
client and is not a production or release backend. It does not run training.

The lab supports raw and intent requests, the three bounded curriculum
families, difficulty selection, an explicitly limited off-line placement, and
an optional `include_physics: true` query for the host's body transforms and
backend state. Default raw requests use the ordinary starting grid and racer
difficulty. With a recipe, this experiment refuses stations and gaps that
would wrap the inherited 1,000 m placement helper. The host never falls back
to kinematic simulation.

From an imported, private source copy and with the pinned Godot binary already
verified, run:

```
python3 tools/learning_jolt_transport_lab/validate_protocol.py --godot /path/to/godot
```

The bounded standard-library test checks ordered requests, refusal without
state mutation, raw/intent switches, episode identity, eight physical bodies,
physical snapshots and 12-tick decisions. It is not an end-to-end release test:
full-route placement, contact and reward parity, long episodes, throughput,
eight-car performance, and trained opponents remain separate requirements.
