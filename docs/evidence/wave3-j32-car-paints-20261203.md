# Starter paints and race minimap

The live race selects four body colors per starter model, reads the human
paint index from the profile and assigns unused indices to rivals of the
same model. Glass, trim and tires retain their imported materials. The
Longshot shows its dimension graybox. The status and race controls use the
shared Roadstorm font. The minimap reads the real course and the committed
positions and ranks every four physics ticks during a race.

The pinned livery lab passed 348 checks and its six deliberate refusals.
The lowest authored paint contrast was 3.267564:1 across the 18 actual road
bindings for the six courses. The earlier candidate mistakenly included the
unused `concrete_light` base color. The check now reads the active road
bindings from each production course look.

The updated player-cadence lab passed 206 headless checks over 12
menu-to-results runs, then passed 40 checks in a windowed GL Compatibility
run on an Apple M4 Max at 1280 by 720. The windowed run captured Sparrow and
Longshot on Riviera during racing and at results. The Sparrow capture shows
its yellow body, dark windows and tires, and the minimap. Both runs used
pinned Godot `4.7.2.stable.official.ed1daf0bf`. No rendered-contrast,
four-player rendering, final reward-car art or opponent pace gate is claimed.

The two play-check logs and four PNGs are under
`work/agents/continuation-20261203/j32-car-paints/`.
