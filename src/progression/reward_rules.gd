class_name RewardRules
extends RefCounted
## Pure race-credit rules from docs/GAME_DESIGN.md "Career and rewards" and
## the style-credit formula in "Handling and drift".
##
## Every function is static, deterministic and side-effect free. Nothing here
## reads or writes a profile, applies a transaction or knows an event-instance
## ID: exactly-once application of a computed payout belongs to the
## progression service and save writer (docs/TECHNICAL_DESIGN.md "Save data").
## Repeated completed events pay normally, so a second call with the same
## inputs intentionally returns the same payout.
##
## The constants are design-contract values, not authored content. Changing
## one is a rules revision (bump RULES_REVISION), not a data edit.

const RULES_REVISION := "roadstorm.reward_rules.v1"

## Which game mode produced the result. Only solo Quick Race and solo Career
## pay credits; multiplayer exhibition (including humans-only), Local Cup,
## Practice, Time Attack and Arcade Rush grant none.
enum Mode {
	QUICK_RACE_SOLO,
	CAREER_SOLO,
	QUICK_RACE_MULTIPLAYER,
	LOCAL_CUP,
	PRACTICE,
	TIME_ATTACK,
	ARCADE_RUSH,
}

## How the human's attempt ended. Only FINISHED pays; DNF, abandon and
## withdrawal grant nothing.
enum Outcome { FINISHED, DNF, ABANDONED, WITHDRAWN }

const BASE_CREDITS := 800
## Bonus for places 1..4; places 5..8 earn the base only.
const PLACE_BONUS_CREDITS: Array[int] = [400, 300, 200, 100]
const STYLE_CREDIT_CAP := 100
const STYLE_POINTS_PER_CREDIT := 10
## Career races and the unscaled Quick Race reference use three laps.
const STANDARD_LAPS := 3
const QUICK_RACE_LAPS: Array[int] = [1, 3, 5]
const FIELD_SIZE := 8

const CODE_PAID := "paid"
const CODE_NON_REWARD_MODE := "non-reward-mode"
const CODE_NOT_FINISHED := "not-finished"


## Style credits earned from a race's accrued style points:
## `min(100, floor(style_points / 10))`, applied before race-length scaling.
## Returns -1 for nonfinite or negative input; race_credits() refuses those
## explicitly instead of paying a fabricated amount.
static func style_credits_for_points(style_points: float) -> int:
	if not is_finite(style_points) or style_points < 0.0:
		return -1
	# Cap before converting so a huge finite value cannot overflow the int.
	if style_points >= float(STYLE_CREDIT_CAP * STYLE_POINTS_PER_CREDIT):
		return STYLE_CREDIT_CAP
	return floori(style_points / float(STYLE_POINTS_PER_CREDIT))


static func is_reward_mode(mode: int) -> bool:
	return mode == Mode.QUICK_RACE_SOLO or mode == Mode.CAREER_SOLO


## Laps a paying mode accepts: Quick Race offers 1, 3 or 5; Career uses 3.
static func valid_laps(mode: int, laps: int) -> bool:
	if mode == Mode.CAREER_SOLO:
		return laps == STANDARD_LAPS
	if mode == Mode.QUICK_RACE_SOLO:
		return QUICK_RACE_LAPS.has(laps)
	return false


## Credits for one race result.
##
## Returns `{ok, code, error, credits, breakdown}`. A refusal has `ok == false`,
## a diagnostic `code`/`error` and `credits == 0`; callers must not treat it as
## a zero payout. A non-paying but valid result has `ok == true`, `credits == 0`
## and code `non-reward-mode` or `not-finished`.
##
## Non-reward modes short-circuit before place/laps/style are inspected: they
## have no place or lap count to validate. For paying modes the order is laps,
## outcome, place, style. The entire unscaled sum is multiplied by laps / 3 and
## rounded once to the nearest integer with halves rounded up.
static func race_credits(mode: int, outcome: int, place: int, laps: int, style_points: float) -> Dictionary:
	if not Mode.values().has(mode):
		return _fail("invalid-mode", "mode %d is not a RewardRules.Mode" % mode)
	if not Outcome.values().has(outcome):
		return _fail("invalid-outcome", "outcome %d is not a RewardRules.Outcome" % outcome)
	if not is_reward_mode(mode):
		return _result(CODE_NON_REWARD_MODE, 0, {})
	if not valid_laps(mode, laps):
		return _fail("invalid-laps", "laps %d not offered by mode %s" % [laps, Mode.keys()[mode]])
	if outcome != Outcome.FINISHED:
		return _result(CODE_NOT_FINISHED, 0, {})
	if place < 1 or place > FIELD_SIZE:
		return _fail("invalid-place", "place %d outside 1..%d" % [place, FIELD_SIZE])
	var style := style_credits_for_points(style_points)
	if style < 0:
		return _fail("invalid-style-points", "style points must be finite and non-negative")
	var place_bonus := 0
	if place <= PLACE_BONUS_CREDITS.size():
		place_bonus = PLACE_BONUS_CREDITS[place - 1]
	var unscaled := BASE_CREDITS + place_bonus + style
	var credits := round_half_up_ratio(unscaled * laps, STANDARD_LAPS)
	return _result(CODE_PAID, credits, {
		"base": BASE_CREDITS,
		"place_bonus": place_bonus,
		"style_credits": style,
		"unscaled": unscaled,
		"laps": laps,
	})


## Exact integer `round(numerator / denominator)` with halves rounded up, for
## a non-negative numerator and positive denominator. Avoids float rounding.
static func round_half_up_ratio(numerator: int, denominator: int) -> int:
	assert(numerator >= 0 and denominator > 0, "round_half_up_ratio domain")
	@warning_ignore("integer_division")
	return (2 * numerator + denominator) / (2 * denominator)


## Economy reference from docs/GAME_DESIGN.md: the mean payout over a uniform
## finish place 1..8 at a fixed style credit amount and lap count, enumerated
## through race_credits() rather than restated. Returns
## `{ok, total, finishes, mean}`; `mean` is total / finishes.
static func uniform_place_expectation(mode: int, laps: int, style_credits: int) -> Dictionary:
	if style_credits < 0 or style_credits > STYLE_CREDIT_CAP:
		return {"ok": false, "total": 0, "finishes": 0, "mean": 0.0}
	var total := 0
	for place in range(1, FIELD_SIZE + 1):
		var paid := race_credits(mode, Outcome.FINISHED, place, laps,
			float(style_credits * STYLE_POINTS_PER_CREDIT))
		if not paid["ok"]:
			return {"ok": false, "total": 0, "finishes": 0, "mean": 0.0}
		total += int(paid["credits"])
	return {"ok": true, "total": total, "finishes": FIELD_SIZE,
		"mean": float(total) / float(FIELD_SIZE)}


## Number of equal payouts needed to afford `cost` (ceiling division).
## Returns -1 for a non-positive payout or negative cost.
static func finishes_to_afford(cost: int, payout_per_finish: int) -> int:
	if payout_per_finish <= 0 or cost < 0:
		return -1
	@warning_ignore("integer_division")
	return (cost + payout_per_finish - 1) / payout_per_finish


static func _result(code: String, credits: int, breakdown: Dictionary) -> Dictionary:
	return {"ok": true, "code": code, "error": "", "credits": credits, "breakdown": breakdown}


static func _fail(code: String, error: String) -> Dictionary:
	return {"ok": false, "code": code, "error": error, "credits": 0, "breakdown": {}}
