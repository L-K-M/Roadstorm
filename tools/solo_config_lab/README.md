# Solo configuration lab

Run `python3 tools/solo_config_lab/run_validation.py` with the pinned
Godot engine. The runner copies the project into a disposable stage with
private user data and import cache.

The real menu starts Quick Race with an eight-car Stock or Garage field.
The checks verify factory tuning in Stock and exact Engine 1 and Tires 1
effects for the human and all seven Garage rivals. The menu defaults to
Stock, and Guest keeps that option.

Time Attack exercises an existing Stock key and finishes a real Garage
lap in an Engine 1 Comet. The test reloads the saved Garage best and ghost.
Changing paint retains the Garage record key. Changing equipped levels
creates a different key. The Garage lap earns no standard medal or credit.

Passing output includes `CHECKS_TOTAL=76 CHECKS_FAILED=0` and
`SOLO_CONFIG_PRIVATE_VALIDATION PASS`.
