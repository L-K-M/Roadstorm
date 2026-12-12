class_name CircuitWeather
extends RefCounted
## Names shown on the race programme. Shader constants live in
## circuit_weather.gdshaderinc. Zero leaves Coast Run skies unchanged.
enum Effect { NONE, RAINBOW, HABOOB, HALO, LIGHTNING, PETALS, SPINDRIFT, GOLD, LEAVES,
	SALT, BUBBLES, AURORA, EMBERS, VORTEX, CLOUD, SPORES, METEORS }

const FORECAST := {
	"palm_bay": [Effect.RAINBOW, "Sunshowers"],
	"red_rock": [Effect.HABOOB, "Sand wall"],
	"alpine_ring": [Effect.HALO, "Ice halo"],
	"neon_city": [Effect.LIGHTNING, "Lightning"],
	"sakura_pass": [Effect.PETALS, "Petal gusts"],
	"tidekeep": [Effect.SPINDRIFT, "Sea spray"],
	"lantern_vale": [Effect.GOLD, "Golden thermals"],
	"redwood_rush": [Effect.LEAVES, "Leaf squalls"],
	"solar_salt": [Effect.SALT, "Salt crystals"],
	"moon_reef": [Effect.BUBBLES, "Bubble plumes"],
	"frostfjord": [Effect.AURORA, "Polar lights"],
	"cinder_gate": [Effect.EMBERS, "Ember storm"],
	"ares_port": [Effect.VORTEX, "Dust devils"],
	"cirrus": [Effect.CLOUD, "Cloudburst"],
	"sporelight": [Effect.SPORES, "Spore bloom"],
	"apogee": [Effect.METEORS, "Meteor shower"],
}

const DEPOSITS := {
	Effect.GOLD: Color("ffc479"), Effect.SALT: Color("dcfaff"), Effect.EMBERS: Color("786078"),
	Effect.VORTEX: Color("e97f47"), Effect.SPORES: Color("53e4ce"), Effect.METEORS: Color("8f94cf"),
}


static func has_gusts(effect: Effect) -> bool:
	return effect in [Effect.PETALS, Effect.LEAVES, Effect.SPINDRIFT, Effect.CLOUD, Effect.GOLD,
		Effect.SALT, Effect.EMBERS, Effect.SPORES, Effect.BUBBLES, Effect.METEORS]


## Local gusts vary along the route even when the larger front has passed.
static func density(effect: Effect, progress: float, strength: float) -> float:
	var band := sin(progress * TAU * 4.0) * 0.28 + 0.69
	match effect:
		Effect.PETALS:
			var grove := smoothstep(0.01, 0.045, progress) * (1.0 - smoothstep(0.49, 0.59, progress))
			return grove * (0.62 + 0.38 * sin(progress * TAU * 7.0))
		Effect.LEAVES, Effect.SPINDRIFT, Effect.CLOUD:
			return band * (0.3 + strength * 0.7)
		Effect.GOLD, Effect.SALT, Effect.EMBERS, Effect.SPORES, Effect.BUBBLES, Effect.METEORS:
			return 0.18 + band * (0.24 + strength * 0.58)
		_:
			return 0.0
