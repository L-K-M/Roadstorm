class_name TimeAttackMedalCatalog
extends RefCounted
## Exact source/recipe binding for measured stock Comet medal references.
## Personal records and ghosts deliberately keep their existing identity rules.

const SessionCode = preload("res://src/modes/time_attack_session.gd")
const Drift = preload("res://src/race/race_drift_phase.gd")
const PATH := "res://content/progression/time_attack_medals.json"
const SCHEMA := "roadstorm.time_attack_medal_catalog.v1"
const STOCK_CONFIGURATION_HASH := "bf11299ed6cfcaffbc7c5c7bfbc2b62741a66613414d13687e2c0538fdfd8803"
const HANDLING_REVISION := "0.2.0-drift.1"
const RECIPE_SHA256 := "246e4e654dff288b1d6ffb23862c559d55262e8e8db09cb152037ce8b571c6ec"
const CATALOG_SOURCE_REVISION := "94158595081fa1d861c4242cb535c9fe4dfbf393"
## Engine identity (`Engine.get_version_info()["string"]`) the medians were
## measured on. for_identity() requires it of the racing identity and the
## catalog; EventConfig's reference event duration requires the same.
const ENGINE_REVISION := "4.7.2-stable (official)"
## Known measurement sources. An entry may name its own `source_revision`;
## otherwise it inherits the catalog's. An unknown source refuses the entry,
## so catalog data alone cannot claim new provenance. The two reshape
## overlays are uncommitted snapshots; their entries record the measured
## archive SHA-256.
const PROVENANCE_BY_SOURCE := {
	CATALOG_SOURCE_REVISION: "Exact-drift source 94158595081fa1d861c4242cb535c9fe4dfbf393; reference-lap-lab.route-local.v2; five clean deterministic stock Comet laps",
	"course-reshape-20261206": "Course reshape 0.2.0 overlay on d85e97ef2ff9e82b57e6f47b07495d89105e66be; reference-lap-lab.route-local.v2; five clean deterministic stock Comet laps",
	"metro-reshape-20261206": "Metro reshape 0.2.0 overlay on 85a65bec38703bcf29ae51218535cd1fe2b249c1; reference-lap-lab.route-local.v2; five clean deterministic stock Comet laps",
}


static func for_identity(identity: Dictionary, course_source_sha256: String, recipe_sha256: String) -> Dictionary:
	if not SessionCode._is_standard(identity) or identity.get("configuration_hash", "") != STOCK_CONFIGURATION_HASH \
			or identity.get("engine_revision", "") != ENGINE_REVISION \
			or recipe_sha256 != RECIPE_SHA256 or identity.get("handling_revision", "") != HANDLING_REVISION:
		return {}
	var catalog: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if not catalog is Dictionary or catalog.get("schema") != SCHEMA \
			or catalog.get("source_revision") != CATALOG_SOURCE_REVISION \
			or catalog.get("engine_revision") != identity.get("engine_revision", "") \
			or catalog.get("drift_phase_revision") != Drift.RULE_REVISION \
			or not catalog.get("entries") is Array:
		return {}
	for entry: Variant in catalog["entries"]:
		if not entry is Dictionary:
			continue
		if entry.get("course_id") != identity.get("course_id", "") or entry.get("course_revision") != identity.get("course_revision", "") \
				or entry.get("course_source_sha256") != course_source_sha256:
			continue
		var median: Variant = entry.get("flying_lap_median_us")
		if not (median is int or median is float) or not is_finite(float(median)) \
				or float(median) <= 0.0 or float(median) > SessionCode.MAX_DURATION_US or float(median) != floorf(float(median)):
			return {}
		var source: Variant = entry.get("source_revision", CATALOG_SOURCE_REVISION)
		if not source is String or not PROVENANCE_BY_SOURCE.has(source):
			return {}
		median = int(median)
		return {
			"schema": SessionCode.REFERENCE_SCHEMA,
			"revision": "roadstorm.ta.measured." + str(identity.get("course_id", "")) + "." + str(median),
			"provenance": PROVENANCE_BY_SOURCE[source],
			"measured": true,
			"flying_lap_median_us": median,
			"binding": identity.duplicate(true),
		}
	return {}
