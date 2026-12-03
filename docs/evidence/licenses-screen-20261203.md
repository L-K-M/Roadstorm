# Offline Licenses screen and menu entry, 2026-12-03

## Scope and result

Job `39fb95fe-34a8-4b82-93f6-7e7dcfbf545a` implemented the offline Licenses
screen, a main-menu Licenses button, and `tools/licenses_lab/**`. No Git
mutation, export packaging change, `licenses/` change, RaceWorld/replay change,
or `docs/STATUS.md` change was made by this job.

The committed index has **69 records**: 63 component notices and 6 font/mark
notices, with 23 records for each of macOS, Windows x86-64 and Linux x86-64.
There are 69 unique platform/kind/identity tuples, 10 distinct registered notice
hashes, and 321,537 total indexed notice bytes. The largest indexed notice is
13,338 bytes. The reader checks each registered record's own SHA-256; shared
content hashes do not cause records to be deduplicated or omitted.

The screen shows **74 full-text cards**: all 69 indexed records plus five
project notices: the root Unlicense, the project CC0 dedication notice, the
CC0 1.0 legal code, Godot's MIT/Expat license, and the Godot copyright/bundled
license inventory. The headless lab reported 266 checks, zero failures. Real
Compatibility renderer captures passed geometry/glyph inspection at 100%, 125%
and 150%, at both top and bottom scroll positions. A deliberate layout defect
was detected at all three scales. Profile-save and Practice regressions passed.

This is implementation and test evidence only. It is not legal sufficiency,
notice-selection approval, M9 acceptance, or release-readiness evidence.

## Implementation

- `scenes/licenses.tscn` and `src/presentation/licenses_screen.gd` provide a
  scrollable, selectable-text reader with Back to Menu, Tab focus, Up/Down,
  Page Up/Down, Home/End and Escape navigation.
- The production reader opens only `res://licenses/...` documents and the root
  `res://LICENSE`, with a separate committed-font load. It does not use
  network APIs, `user://`, external paths, export manifests, or system fonts.
- The index schema, source identity and pinned inventory SHA-256 are checked.
  Every destination must be under `licenses/notices/` without traversal, every
  registered hash must be valid hexadecimal SHA-256, and `record_count` must
  match the records array.
- Index bytes are limited to 1 MiB and each other document to 512 KiB. Reads
  are bounded. A local UTF-8 validator rejects malformed sequences before
  string conversion; NUL is rejected. Hash mismatches, missing, oversized and
  corrupt entries create visible error cards with distinct codes. Other
  notices remain visible and the summary warns that nothing was silently
  omitted. A malformed index still leaves the project notices visible.
- The committed `assets/fonts/roadstorm_ui.ttf` has system fallback disabled and
  an empty fallback list. The polygon font does not cover every legal-text
  character. Unsupported characters are displayed as readable `(U+XXXX)`
  escapes, with the original codepoints and an explicit no-system-font policy
  below the affected notice. This is a disclosed display substitution, not a
  claim of verbatim glyph coverage.
- `scenes/main_menu.tscn` adds a unique `LicensesButton`; the only script
  changes in `src/boot/main_menu.gd` are its binding and scene navigation.
  Profile save, Join, Practice, Tutorial and Quit handlers are unchanged.
  Navigation neither writes nor mutates the profile snapshot/file.

## Environment

- Host: macOS 27.0.1, arm64, Apple M4 Max.
- Engine:
  `work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot`
- Engine version: `4.7.2.stable.official.ed1daf0bf`.
- Renderer: `gl_compatibility`, logged as OpenGL API 4.1 Metal through
  Compatibility.
- Runner: isolated source copy excluding `.git`, `.godot` and `work`, private
  HOME/TMPDIR/XDG directories, 120-second per-call timeout, `lockf`
  serialization. The shared coordinator lock was busy with other jobs, so the
  commands below used this job's private `godot.lock`.

## Exact commands and results

```sh
# Cleanup verification, 2026-12-03, job 8ccc1bcd-e804-493d-a818-42bed2a73d2b
tools/licenses_lab/run_validation.sh \
  --lock work/agents/8ccc1bcd-e804-493d-a818-42bed2a73d2b/godot.lock \
  --output-dir work/agents/8ccc1bcd-e804-493d-a818-42bed2a73d2b/final-proof \
  --log work/agents/8ccc1bcd-e804-493d-a818-42bed2a73d2b/licenses-lab.log

tools/menu_save_lab/run_validation.sh \
  --lock work/agents/8ccc1bcd-e804-493d-a818-42bed2a73d2b/godot.lock \
  --log work/agents/8ccc1bcd-e804-493d-a818-42bed2a73d2b/menu-save.log

tools/practice_flow_lab/run_practice_flow_lab.sh \
  --lock work/agents/8ccc1bcd-e804-493d-a818-42bed2a73d2b/godot.lock \
  --log work/agents/8ccc1bcd-e804-493d-a818-42bed2a73d2b/practice.log
```

| Check | Observed result |
| --- | --- |
| Licenses headless | `LICENSES_HEADLESS_SUMMARY {"checks":266,"checks_failed":0,"failures":[],"indexed_records":69.0,"pass":true}` |
| Licenses renderer pass | `LICENSES_RENDER_RESULT {"captures":6,"defect_captures":0,...,"status":"pass"}` |
| Deliberate renderer failure | `{"captures":6,"defect_captures":6,"injected_defect":"heading_width",...,"status":"defect"}`, nonzero as required |
| Licenses runner | exit 0, `[licenses-lab] PASS` |
| Menu profile save | 34 checks, zero failures; deliberate failure exited 1; PASS |
| Practice flow | 47 checks, zero failures, two cycles; root-HUD mutation control failed as expected; PASS |
| Cleanup verbose log | no `ERROR:`, `leaked`, `still in use`, or `Orphan` lines; runner exit 0 |

The 266 headless checks include every indexed title, every registered hash,
and full rendered text for every record; 74-card success counts; project
hashes; missing, corrupt and oversized injections; invalid UTF-8/NUL and
exact size-boundary decoding; malformed JSON, wrong inventory hash, wrong
record count and forbidden destinations; font/fallback policy; Home/End/Page
navigation; Back/Escape; actual menu-to-Licenses-to-menu scene changes; and
unchanged profile snapshot/file. Missing, corrupt and oversized controls are
distinguished by their error codes and affected registered identity.

## Render artifacts

All paths below are under
`work/agents/39fb95fe-34a8-4b82-93f6-7e7dcfbf545a/render-proof/`.
The pass report is `proof/licenses-lab.json`; the deliberate-failure report is
`deliberate-failure/licenses-lab.json`. Each capture uses the real scene at
logical sizes 960x540, 768x432 and 640x360 under uniform 1.0, 1.25 and 1.5
transforms in a 960x540 `SubViewport`.

| Capture | SHA-256 |
| --- | --- |
| `proof/licenses-top-100.png` | `326ed9b8239c11e1541df6277ce7e5353d6b0732a16725392a2699df221bd5e4` |
| `proof/licenses-bottom-100.png` | `05829e495d3c1d9fcbe9c965ba5aa8a7fdde0e360161eae700788007ea852c19` |
| `proof/licenses-top-125.png` | `e397b4affd2530dc9743c877f712bb005fda0d1ece0f2959db99eab4e2f93851` |
| `proof/licenses-bottom-125.png` | `3ad54875171cd1702c7782490edc4a1850e95cf382cc055922c79fa37b0884e7` |
| `proof/licenses-top-150.png` | `245cb24b37f87f7390c47fc6eeabf9b80248c7a6502ae137f2f942963b359240` |
| `proof/licenses-bottom-150.png` | `dc06982ce43bc0b53e0f7dd6c72f195eb58a6f8c89e01065f3e0ee0d2b962402` |

All six pass captures reported 74 notices, zero entry errors, zero header
clipping, zero sibling overlaps, zero undersized labels, zero card-width errors
and zero missing glyphs in the displayed text. Measured content heights were
188,252 logical px at 100%, 199,368 at 125% and 220,352 at 150%; all exceeded the
visible scroll area. The 150% top and bottom PNGs were inspected as images and
show the header, controls, long notices, fallback policy and scrollbar within
the frame.

The deliberate control widens Back to Menu to 1000 logical px. All six captures
reported a defect, including header clipping and sibling overlap, and the runner
required nonzero exit plus `heading_width` evidence. Those PNGs are negative
controls, not layout evidence for the repaired screen.

## Shutdown-leak cleanup

The initial headless run reproduced two leaked CanvasItem RIDs, six leaked
ObjectDB instances and one resource still in use. Running the same headless
check with `--verbose` identified two unattached `Control` instances with empty
node paths and a retained `res://src/presentation/licenses_screen.gd`
GDScript resource. Both controls were test-created `LicensesScreen` instances:
the explicit oversized-decoder probe, and an extra instance allocated by the
corrupt-hash injection solely to call the static SHA-256 helper. Neither was in
the scene tree, so scene teardown could not release them.

The lab now calls the static decoder helper directly in the corrupt injection,
and frees the oversized-decoder probe followed by a deferred frame. The runner
always executes the headless case with `--verbose` and checks the complete log
against its engine-error pattern. The previous filter for resource, ObjectDB and
CanvasItem RID shutdown diagnostics has been removed; any such diagnostic now
fails the runner. Production screen and scene-change ownership did not require
a change: normal scene changes already released their nodes.

The final verbose headless log contains 266 passing checks and no ObjectDB,
CanvasItem RID, resource or orphan diagnostics. Render pass (six captures) and
deliberate render failure (six defect captures, nonzero) still pass their
contracts. Menu-save and Practice regressions were rerun successfully. The six
final PNG hashes are identical to those recorded above. Temporary diagnostic
scratch directories were removed.

## Source SHA-256

```text
870d3e273cff9f24121b05a8bec245d549cae9d1fc8be3fb477ecf699ceaa1b5  scenes/licenses.tscn
6faea8488199a1dbe9d90eda57f08e0b67a42419a48ae95a8521036c7e4dc09b  src/presentation/licenses_screen.gd
3e495978814af024d77a8d7ef44b3e38f8ecda204a8ea1d2896aad6659a24f34  scenes/main_menu.tscn
bb10858a30c3292803f2613951234d58e1892924c428ee012a9c442aa1211fb5  src/boot/main_menu.gd
57bbb7323ce7e50670cf482b55b9875e1a17831770df353d516acf0541bae819  tools/licenses_lab/licenses_checks.gd
344be332305ebaef90e99132a5e105d4e2d45fce9323a09d1166aef374898946  tools/licenses_lab/licenses_render.gd
09599cb8f2374861417766d47c02af1d4cb8ada1dc8d2ea4e0b6db1bf5c18039  tools/licenses_lab/run_validation.sh
c0efa2a293c3d3d36e615d089984c800aac9f0bc5d2e48c6b3d334604ac7a8d0  tools/licenses_lab/README.md
d64f653b9375f89c668179878fb18efa26fac6a5c306f7ee649ad9d513634e28  licenses/notices/index.json
cb1980c88089573bcacd7221d777c689bb8bbd778799f24c27fca0fe5f774d6d  licenses/GODOT-COPYRIGHT-INVENTORY.txt
```

## Limitations

- The 74 cards intentionally include all registered platform copies, not a
  legal determination of which notices a particular export must ship. Export
  packaging and exact package selection were not changed or verified.
- Captures are isolated `SubViewport` output, not a launched exported package,
  physical 125%/150% display, OS scaling test, or full keyboard-device test.
  Navigation is exercised by direct input events and focus/scroll assertions.
- Contrast, target size, screen-reader order, localization, controller
  navigation and every possible viewport size were not evaluated.
- Unsupported glyphs use explicit codepoint escapes; that policy makes text
  readable but is not verbatim glyph rendering or a legal sufficiency claim.
- Full CI and export smoke were not run by this worker.
