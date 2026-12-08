# Roadstorm Main Menu Candidate Review

## Review Metadata

- **Model Route**: Mistral Medium 3.5 via Vibe
- **Base Commit**: 5f921493fef96f6af8b61e6df88852ae824245e2
- **Candidate Patch SHA256**: 622fa2124112e8c8124878610ccd43e689657cf6312295ac93b031a15e16c2a5
- **Patch Status**: Already applied to frozen checkout
- **Review Date**: 2026-12-08

## Inspected Evidence

1. **Candidate Diff** (`review-inputs/candidate.diff`):
   - Adds responsive layout system to `src/boot/main_menu.gd`
   - Constants: `MENU_BODY_SCREEN_PX=12.0`, `MENU_BUTTON_SCREEN_PX=21.0`, `MENU_ACTION_SCREEN_PX=18.0`
   - New functions: `_prepare_responsive_layout()`, `_update_menu_layout()`
   - Captures original font sizes and button minima, connects to `size_changed` with `CONNECT_DEFERRED`

2. **Window Measurements** (`review-inputs/window-measurements.json`):
   - Base and single (candidate) measurements across 3 window sizes × 3 states (ordinary/pending/armed)
   - 9 resolutions captured: 960×540, 1280×800, 1920×928

3. **Test Results**:
   - `review-inputs/final-direct-results.txt`: 7 focused pinned engine checks all passed
   - `review-inputs/controls-small.log`: 124 controller checks passed with synthetic 960×540

4. **Screenshots**:
   - `base-ordinary-960x540.png`
   - `single-ordinary-960x540.png`
   - `single-pending-1280x800.png`
   - `single-armed-960x540.png`

## Findings

### Ranked Findings

#### 1. Body Text Scaling Achieves Target Legibility [PASS]

The candidate scales body text from the base 8px rendered (960×540) and 10.67px rendered (1280×800) up to exactly 12px rendered at both target resolutions, hitting the upper bound of the acceptable range (8–12px and 10.67–12px respectively).

- **960×540**: Base = 16 × 0.5 = 8px, Candidate = 24 × 0.5 = 12px ✓
- **1280×800**: Base = 16 × 0.666667 = 10.67px, Candidate = 18 × 0.666667 = 12px ✓
- **1920×928**: Both = 16 × 0.859445 ≈ 13.75px (unchanged, compact=false) ✓

#### 2. Large Screen Regression Check [PASS]

At 1920×928 (Mac constrained desktop), all panel rectangles match exactly between base and candidate:
- Panel position and size: `(640.0, 251.0)` / `(640.0, 577.0)` for ordinary state
- Body font: 16 (both)
- Normal-range ordinary image: exact match

The compact mode check `16.0 * scale_factor < MENU_BODY_SCREEN_PX` evaluates false at this size (16.0 × 0.859445 = 13.751 > 12.0), so the desktop layout is preserved.

#### 3. Resize/Deferred-Scene Lifetime [PASS]

- `size_changed` signal connected with `CONNECT_DEFERRED`
- Initial layout update via `_update_menu_layout.call_deferred()`
- Function checks `is_inside_tree()` before applying changes
- No crashes or misbehavior expected during resize events

#### 4. Pending Results State Machine [PASS]

All pending result logic preserved:
- `_pending_discard_armed`, `_quit_armed_digest` state tracking
- Armed discard flow (first press arms, second confirms)
- Pending banner visibility and text updates
- Dynamic controls built before `_prepare_responsive_layout()` so captured in dictionaries

#### 5. Keyboard/Controller Focus [PASS]

- Original `_profile_slot.grab_focus()` in `_ready()` preserved
- `_input()` handler for joypad A button on Controls button preserved
- Controls panel focus management intact
- 124 controller checks passed with synthetic 960×540

#### 6. Node Paths and Persisted Data [PASS]

- No changes to menu node paths (Center/Panel hierarchy intact)
- No modifications to Controls panel implementation
- Profile persistence logic untouched
- Gameplay and other views (Licenses, Garage, Career) unaffected

#### 7. All Ordinary/Pending/Armed States Visible [PASS]

Window measurements confirm all three states render correctly across all tested resolutions with candidate applied.

### Minor Observations (Non-Blocking)

1. **OptionButton/LineEdit Not Explicitly Sized**: The responsive code only captures `BaseButton` instances. `OptionButton` (ProfileSlot, Course, Car, QuickRaceLaps, QuickRaceDifficulty) and `LineEdit` (DisplayName) are not BaseButton subclasses, so their custom_minimum_size is not adjusted. However, these controls inherit the panel's `theme.default_font_size`, so their text scales correctly. Dropdown/popup sizing for OptionButtons relies on the theme scaling and may appear small at 960×540, but text remains legible.

2. **Dictionary Memory Management**: `_menu_font_sizes` and `_menu_button_minima` dictionaries are populated in `_prepare_responsive_layout()` but never cleared in `_exit_tree()`. This could cause orphaned references if the menu is freed and recreated. Impact: minor memory leak in edge cases.

3. **Theme Duplication**: `panel.theme = theme.duplicate() as Theme` creates a new Theme object. This is appropriate but uses additional memory.

## Test Limits

- **Visual Evidence**: Cannot directly inspect screenshot content; relying on numerical measurements and test logs
- **OptionButton Dropdowns**: Cannot verify dropdown popup sizing at small windows (no measurements captured)
- **Focus Verification**: Cannot test actual keyboard/controller focus behavior; relying on code inspection and controller check logs
- **Edge Cases**: Cannot test unusual aspect ratios or extreme window sizes beyond captured measurements
- **No Execution**: No builds, tests, or runtime verification performed per review constraints

## Verdict

**PASS**

The candidate successfully implements responsive layout scaling that makes the main menu legible at 960×540 and 1280×800 (Steam Deck-like) window sizes without introducing regressions on large screens. All primary requirements are met:

- ✅ Body text scaled to target 12px rendered at both small resolutions
- ✅ Large screen (1920×928) layout unchanged from base
- ✅ All panel rectangles match at large size
- ✅ Seven focused pinned engine checks passed
- ✅ 124 controller checks passed
- ✅ Resize handling via deferred connections
- ✅ Pending results, armed discard, keyboard/controller focus preserved
- ✅ No changes to node paths, Controls panel, or persisted data

Minor observations (OptionButton sizing, dictionary cleanup) are non-blocking and do not affect the core legibility goal or introduce functional regressions.
