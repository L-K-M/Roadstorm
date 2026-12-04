# Stock and Garage solo racing

Quick Race and Time Attack share a tuning choice in the main menu.
Stock is the default. A saved profile can choose Garage, which reads
the selected car's equipped tuning and paint. In Garage Quick Race
every rival's assigned car receives the same category levels as the
human. Guest uses Stock.

Garage Time Attack binds a record and ghost to the car, physical
upgrade levels, loadout rules revision, course and assists. Paint
changes keep the same tuning record. Standard medal sessions continue
to use the stock Comet identity and measured targets.

The pinned `solo_config_lab` passed 76 checks on the `6b81bf5` overlay.
Both Quick Race fields advanced 240 fixed ticks. The Garage field
verified exact Engine 1 and Tires 1 values on all eight entrants.
An Engine 1 Comet completed a legal Garage flying lap, persisted a
separate personal best and ghost, and received neither credits nor a
standard medal. The test also verifies that choosing tuning and
starting a race do not write the profile. Earlier stock on the
same tuning overlay passed 36 real flying-lap and ghost checks,
including the existing stock medal path. The integrated project scan
reported zero errors and warnings.
