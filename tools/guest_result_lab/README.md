# Guest result probes

These headless probes cover the menu's explicit Guest binding and result
classification. Run them from an imported, private source snapshot with an
isolated Godot application name and user data. They create and inspect profile
state and must not be run against a player's data directory.

- `guest_binding_precedence_probe.gd` checks that a saved profile binding is
  preserved despite a stale Guest menu selection and that a Guest binding
  cannot replace it or be installed after initialization.
- `guest_result_probe.gd` selects Guest in the real menu, supplies synthetic
  ordered checkpoint crossings, submits the result, and starts a rematch. It
  checks reward eligibility, presentation, and selected profile and ghost
  files. It does not drive an entire physical race or inventory every possible
  user-data file.

Both print a JSON result with `pass` and exit nonzero on failure. Engine script
errors must also be treated as failures. These probes do not establish
rendering, physical input, Jolt behavior, or release readiness.
