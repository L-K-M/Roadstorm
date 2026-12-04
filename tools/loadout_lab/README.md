# Garage loadout rules lab

Run the pinned-engine procedural checks in an isolated stage.

```sh
python3 tools/loadout_lab/run_validation.py --godot godot
```

The lab covers purchases, free equip and unequip, paint selection, stock
exhibition and solo ownership, source integrity and migration, and the
stock-relative engine, tire and chassis effect summaries. Chassis purchases
and non-stock equips are refused until both physics effects are represented.
The real-flow check uses a named temporary profile under the runner's private
HOME, exercises the ordinary Main Menu Garage controls and stale-writer
refusal, then enters an actual Career race and verifies the human's Engine
tuning. It requires the deliberate failing assertion and detects five
mutations. The rules use the same two levels and price table as
UpgradeDefinition and ProfileSchemaV2.
