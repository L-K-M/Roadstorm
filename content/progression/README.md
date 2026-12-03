# Progression content

`cups.json` (`roadstorm.cup_catalog.v1`) is the cup catalog read by
`src/progression/cup_catalog.gd`. It is provisional content transcribed from
the cup table in `docs/GAME_DESIGN.md` ("Career and rewards") and the Career
AI upgrade presets listed there.

## Shape

The schema is closed: an unknown key, a missing key or a wrong type refuses
the whole document. Nothing is repaired or given a default value.

| Field | Rule |
| --- | --- |
| `schema` | exactly `roadstorm.cup_catalog.v1` |
| `revision` | `MAJOR.MINOR.PATCH` with no leading zeros |
| `status` | `provisional` or `release_ready` |
| `starter_car_ids` | nonempty, unique IDs from `CarCatalog.CURRENT_IDS` |
| `cups` | nonempty array of cup records, in Career order |

Each cup record has exactly these fields:

| Field | Rule |
| --- | --- |
| `cup_id` | `cup.<slug>`, with `[a-z0-9_]` in the slug; unique |
| `display_name` | nonempty trimmed string |
| `course_ids` | nonempty schedule of `CourseCatalog.CURRENT_IDS`, with no repeats |
| `laps` | integer `3`, the Career and Local Cup race length |
| `career_requires` | unique IDs of **earlier** cups that solo Career must complete first |
| `awards` | `completion` (required), plus optional `podium` and `victory` car IDs |
| `career_ai_upgrades` | exactly `engine`, `tires` and `chassis`, each an integer 0..2 |

Prerequisites may only name earlier cups. That keeps the unlock graph
acyclic and guarantees the first cup is open. A car may be awarded only once
and never as a starter. The starters and awards together must cover all
twelve car IDs. Local Cup ignores `career_requires` and the Career AI preset.

The catalog has no price, entry fee or purchase field. Cars are unlocked only
by cup results, never by credits.

Rule constants are not content. They live in the scripts as versioned design
contracts:

- `RewardRules` holds credits and style.
- `CupStandings` holds points, tie-breaks and the DNF sentinel.
- `CupCatalog` holds the podium and victory thresholds and the roster family
  counts.

Labs:
[`tools/cup_rules_lab/`](../../tools/cup_rules_lab/README.md) and
[`tools/reward_rules_lab/`](../../tools/reward_rules_lab/README.md).

Whether this JSON file is included in an exported `.pck` has not been
checked. No runtime scene reads it yet. See the J21 evidence note.
