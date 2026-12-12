class_name KartItems
extends RefCounted
## Blue crystals draw from the common pool. Gold crystals always match
## the course, including on repeat laps and in a championship.

enum Kind {
	NONE, AFTERBURNER, STORM_CALLER, GRAVITY_FLIP, GHOST_DRIVE, MAGNETIC_DRAFT,
	FROST_TRAIL, OVERDRIVE, SHIELD, TIME_WARP, SLIPSTREAM_EXPRESS,
	RAINBOW_RUN, DUST_RUNNER, AVALANCHE, NEON_RELAY, BLOSSOM_WIND, KING_TIDE,
	SKY_LANTERNS, CANOPY_RUSH, SOLAR_FLARE, REEF_BREAK, AURORA, MOLTEN_HEART,
	MARS_THRUSTERS, CLOUD_NINE, SPORE_BLOOM, SPACE_FOLD,
}

const SPECIAL := {
	"palm_bay": Kind.RAINBOW_RUN, "red_rock": Kind.DUST_RUNNER,
	"alpine_ring": Kind.AVALANCHE, "neon_city": Kind.NEON_RELAY,
	"sakura_pass": Kind.BLOSSOM_WIND, "tidekeep": Kind.KING_TIDE,
	"lantern_vale": Kind.SKY_LANTERNS, "redwood_rush": Kind.CANOPY_RUSH,
	"solar_salt": Kind.SOLAR_FLARE, "moon_reef": Kind.REEF_BREAK,
	"frostfjord": Kind.AURORA, "cinder_gate": Kind.MOLTEN_HEART,
	"ares_port": Kind.MARS_THRUSTERS, "cirrus": Kind.CLOUD_NINE,
	"sporelight": Kind.SPORE_BLOOM, "apogee": Kind.SPACE_FOLD,
}

# Name, driving cue, colour and duration in race seconds.
const INFO := {
	Kind.AFTERBURNER: ["Afterburner", "Floor it on a straight", Color("ff993d"), 2.1],
	Kind.STORM_CALLER: ["Storm Caller", "Soak the road ahead", Color("98b8ff"), 4.5],
	Kind.GRAVITY_FLIP: ["Gravity Flip", "Glide over the pack", Color("b1ff89"), 2.4],
	Kind.GHOST_DRIVE: ["Ghost Drive", "Phase through rivals", Color("94fff8"), 5.0],
	Kind.MAGNETIC_DRAFT: ["Magnetic Draft", "Catch a distant rival", Color("ff79a4"), 4.0],
	Kind.FROST_TRAIL: ["Frost Trail", "Ice the road behind", Color("85e4ff"), 3.0],
	Kind.OVERDRIVE: ["Overdrive", "Drift exits add time", Color("ffbc38"), 5.0],
	Kind.SHIELD: ["Shield", "Block rival effects", Color("5bffba"), 6.5],
	Kind.TIME_WARP: ["Time Warp", "Slow the field", Color("d9a1ff"), 1.7],
	Kind.SLIPSTREAM_EXPRESS: ["Slipstream Express", "Follow the arrows", Color("5afcff"), 5.0],
	Kind.RAINBOW_RUN: ["Rainbow Run", "Charge through arches", Color("ff8ddd"), 5.0],
	Kind.DUST_RUNNER: ["Dust Runner", "Power over dirt", Color("ffb367"), 6.0],
	Kind.AVALANCHE: ["Avalanche", "Send snow up the road", Color("ccf7ff"), 3.0],
	Kind.NEON_RELAY: ["Neon Relay", "Ride three pulses", Color("ff66cb"), 3.6],
	Kind.BLOSSOM_WIND: ["Blossom Wind", "Turn to catch the gust", Color("ff9ec6"), 5.5],
	Kind.KING_TIDE: ["King Tide", "Wash hazards away", Color("67e2ff"), 4.5],
	Kind.SKY_LANTERNS: ["Sky Lanterns", "Turn to fill boost", Color("ffb446"), 6.0],
	Kind.CANOPY_RUSH: ["Canopy Rush", "Skim the road edge", Color("b4ff70"), 5.5],
	Kind.SOLAR_FLARE: ["Solar Flare", "Hold boost for free", Color("ffe15c"), 3.5],
	Kind.REEF_BREAK: ["Reef Break", "Surf above hazards", Color("52ffd4"), 4.4],
	Kind.AURORA: ["Aurora", "Race the lights", Color("76ffbf"), 5.0],
	Kind.MOLTEN_HEART: ["Molten Heart", "Blaze an ember trail", Color("ff854b"), 3.6],
	Kind.MARS_THRUSTERS: ["Mars Thrusters", "Climb on twin jets", Color("ffa286"), 3.0],
	Kind.CLOUD_NINE: ["Cloud Nine", "Bounce for speed", Color("b8e3ff"), 3.2],
	Kind.SPORE_BLOOM: ["Spore Bloom", "Gather luminous spores", Color("f4a3ff"), 5.0],
	Kind.SPACE_FOLD: ["Space Fold", "Skip 75 metres ahead", Color("af9fff"), 1.2],
}


static func title(kind: Kind) -> String:
	return String(INFO[kind][0]).to_upper()


static func hint(kind: Kind) -> String:
	return INFO[kind][1]


static func tint(kind: Kind) -> Color:
	return INFO[kind][2]


static func duration(kind: Kind) -> float:
	return INFO[kind][3]


static func key_hint(manual: bool) -> String:
	if Input.get_connected_joypads().is_empty():
		return "R"
	return "RS" if manual else "LB"
