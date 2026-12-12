# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Changed

- Car bodies, wheels and lamps are built from rings and detail parts
  instead of hand-written geometry, and the wheels sit in dark arches.
- Rebuilt the game from scratch as an early-90s style flat-shaded arcade
  racer. The previous implementation, its plan documents and its tooling
  were removed.

### Added

- Drivers: every car is painted in the colours of the driver you pick, and
  there are as many liveries as there are drivers. The car page has a
  driver card, and a driver page with a portrait, race number and helmet
  for each driver. Each helmet shows its driver's livery in miniature, in
  the menus and in the open cars, and the seven rivals are the other
  drivers. See docs/drivers.md.
- Coast Run: a point-to-point drive against the clock through traffic
  across five levels of branching stages with five goals, generated in the
  background while you drive.
- Four cups of four circuits with cumulative scoring, single races against
  seven AI rivals and time trials. Each circuit has its own landmarks,
  weather and three different lap encounters.
- Twenty-five cars with automatic or manual gearboxes, drifting, and four
  colour schemes each: the four original cars and twenty-one new ones,
  from wedge supercars and rally hatchbacks to roadsters and muscle
  cars. Sedans, vans and trucks serve as traffic.
- A roster strip on the car page that shows a window of seventeen cars,
  pages through the rest and jumps to the one clicked; rivals drive seven
  different cars, paced to the player's.
- Twenty-five more cars: American muscle and pony cars, Japanese sports
  cars, more rally and Group B machines, and more grand tourers and
  sporting saloons.
- Twenty-five older cars from the 1950s and 1960s: sports and racing
  cars, roadsters, people's cars and saloons, and American cruisers.
  Wheel skirts hide the top of the rear wheels on the streamlined ones.
- Eighteen more cars: classic single-seat racing cars and sports
  prototypes of the 1950s to the 1980s, and five oddities (a bug with its
  engine on show, a bubble car, a three-wheeler, an amphibious car and a
  city car with a V8). Open-wheel cars get suspension arms and a
  single-seat cockpit.
- A contact sheet tool for the cars (`--cars`), and `docs/car-models.md`
  on how a car is defined in code.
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
