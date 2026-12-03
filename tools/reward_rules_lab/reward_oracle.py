"""Independent Python statement of the race-credit rules (docs/GAME_DESIGN.md).

This is a second implementation used as a test oracle for
src/progression/reward_rules.gd. It deliberately uses Fraction arithmetic and
an explicit half-up rule instead of mirroring the GDScript integer formula.
Mode and outcome numbers mirror the GDScript enum declaration order.
"""
from fractions import Fraction
import math

QUICK_RACE_SOLO, CAREER_SOLO, QUICK_RACE_MULTIPLAYER, LOCAL_CUP, PRACTICE, TIME_ATTACK, ARCADE_RUSH = range(7)
MODES = list(range(7))
FINISHED, DNF, ABANDONED, WITHDRAWN = range(4)
OUTCOMES = list(range(4))
PAYING_MODES = {QUICK_RACE_SOLO, CAREER_SOLO}
LAPS_BY_MODE = {QUICK_RACE_SOLO: {1, 3, 5}, CAREER_SOLO: {3}}
PLACE_BONUS = {1: 400, 2: 300, 3: 200, 4: 100}


def style_credits(points):
    if not math.isfinite(points) or points < 0:
        return -1
    return min(100, math.floor(Fraction(points) / 10))


def half_up(value):
    """Nearest integer to a non-negative Fraction, halves rounded up."""
    whole = math.floor(value)
    return whole + 1 if value - whole >= Fraction(1, 2) else whole


def race_credits(mode, outcome, place, laps, style_points):
    """Return (ok, code, credits) with the GDScript refusal codes."""
    if mode not in MODES:
        return False, "invalid-mode", 0
    if outcome not in OUTCOMES:
        return False, "invalid-outcome", 0
    if mode not in PAYING_MODES:
        return True, "non-reward-mode", 0
    if laps not in LAPS_BY_MODE[mode]:
        return False, "invalid-laps", 0
    if outcome != FINISHED:
        return True, "not-finished", 0
    if not 1 <= place <= 8:
        return False, "invalid-place", 0
    style = style_credits(style_points)
    if style < 0:
        return False, "invalid-style-points", 0
    unscaled = 800 + PLACE_BONUS.get(place, 0) + style
    return True, "paid", half_up(Fraction(unscaled) * laps / 3)


STYLE_POINT_SAMPLES = [0.0, 9.5, 10.0, 333.3, 499.99, 500.0, 999.9, 1000.0, 5000.0,
                       -0.5, float("nan"), float("inf")]


def enumerate_cases():
    """Full grid over valid and invalid modes/outcomes/places/laps/style."""
    cases = []
    for mode in [-1] + MODES + [7]:
        for outcome in [-1] + OUTCOMES + [4]:
            for place in range(0, 10):
                for laps in range(0, 7):
                    for points in STYLE_POINT_SAMPLES:
                        ok, code, credits = race_credits(mode, outcome, place, laps, points)
                        cases.append({"mode": mode, "outcome": outcome, "place": place,
                                      "laps": laps, "style_points": points, "ok": ok,
                                      "code": code, "credits": credits})
    return cases


def self_check():
    """The oracle must reproduce the worked design examples before use."""
    worked = [
        ((QUICK_RACE_SOLO, FINISHED, 8, 3, 500.0), 850),
        ((QUICK_RACE_SOLO, FINISHED, 8, 1, 500.0), 283),
        ((QUICK_RACE_SOLO, FINISHED, 8, 5, 500.0), 1417),
        ((CAREER_SOLO, FINISHED, 1, 3, 1000.0), 1300),
    ]
    for args, expected in worked:
        ok, _, credits = race_credits(*args)
        assert ok and credits == expected, (args, credits, expected)
    mean = Fraction(sum(race_credits(CAREER_SOLO, FINISHED, p, 3, 500.0)[2] for p in range(1, 9)), 8)
    assert mean == 975, mean
    assert race_credits(CAREER_SOLO, DNF, 1, 3, 1000.0) == (True, "not-finished", 0)
    for mode in (QUICK_RACE_MULTIPLAYER, LOCAL_CUP, PRACTICE, TIME_ATTACK, ARCADE_RUSH):
        assert race_credits(mode, FINISHED, 1, 3, 1000.0) == (True, "non-reward-mode", 0)
