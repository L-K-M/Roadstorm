# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Changed

- Rebuilt the game from scratch as an early-90s style flat-shaded arcade
  racer. The previous implementation, its plan documents and its tooling
  were removed.

### Added

- Coast Run: a point-to-point drive against the clock through traffic
  across five levels of branching stages with five goals, generated in the
  background while you drive.
- Circuit races against seven AI rivals and time trials on four courses:
  Palm Bay, Red Rock, Alpine Ring and Neon City.
- Four cars with automatic or manual gearboxes, drifting, and four colour
  schemes each; sedans, vans and trucks as traffic.
- Flat-shaded procedural roads, terrain, tunnels, bridges and about 40
  kinds of scenery, a banded sky with faceted mountains, and eight looks
  that change with the time of day.
- Title screen over a live race, menus for every mode, options (volumes,
  units, fullscreen, anti-aliasing, arcade pixels), a race HUD with rev
  counter and map, pause menu and results boards.
- Engine, tyre, wind and impact sounds, music per course and a limiter on
  the master bus.
- Headless suites for compilation, handling, AI races and Coast Run, and a
  CI workflow that verifies the pinned engine before using it and builds
  the Linux and Windows packages.
