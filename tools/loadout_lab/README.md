# Garage loadout rules lab

Run the pinned-engine procedural checks in an isolated stage.

```sh
python3 tools/loadout_lab/run_validation.py --godot godot
```

The lab covers purchases, free equip and unequip, paint selection, stock
exhibition and solo ownership, source integrity and migration, and the
stock-relative engine, tire and chassis effects. It requires a deliberate
failing assertion and detects five mutations. The rules use the same two
levels and price table as UpgradeDefinition and ProfileSchemaV2.
