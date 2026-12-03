# Emerald/Metro course-pair content evidence (2026-12-03)

## Result and scope

PASS. The unchanged Python source gate, private pinned-Godot import, two independent validator processes per course, all four Emerald negative controls, and repeated-process derived-hash comparisons passed. This is source-content evidence only, not M7, handling, visual or release acceptance.

Final run directory: `/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/work/course_pair_content_lab/run-75nelxsg`. Full machine-readable commands, logs, hashes and summaries: `/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/work/course_pair_content_lab/run-75nelxsg/summary.json`. No Git command was run by the lab. No art, central manifest, RaceWorld, project scene or release package was changed.

The coordinator independently reproduced the complete runner in
`work/course_pair_content_lab/run-chumzise`, with summary
`work/agents/course-pair-coordinator-final-summary.json`. Source summaries, all four
Godot summaries, negative-control detection, determinism records and engine-pin
records were exactly equal to the worker run. Both runs passed 8,016 Godot
checks in total.

## Concrete validator failure and required source correction

The initial full run (`work/course_pair_content_lab/run-kpax_33q`) failed Metro scene baking with `strip_refused` / `flipped_triangle` at segment 1872 (`left`, `up_alignment=112.894187927246`). The coarse Python layout gate had passed the original recipe. Diagnosis traced this to Metro knot 18: its generic incoming handle pointed forward along the closing chord, opposite the arrival tangent, creating a cusp at the tight finish return. A 2 m sample missed the exact cusp while the committed strip baker correctly refused the folded triangle.

Emerald was not changed. `content/courses/metro_sunset.json` was corrected only for this concrete failure, and `generate_sources.py` was updated to reproduce it. Knot 18 `handle_in` changed from `[0.0, 13.546606148, 65.023709508]` to `[0.0, 13.51241199, 93.686056461]`; the slight Y/Z rescale follows the generator target-length normalization. The corrected handle stays behind the knot along the outgoing chord. The final recipe has 19 knots, 19 sections, width 11–20 m and the same surfaces/features.

Metro file SHA-256 changed from `d852d1e5d725627d92f10fe55242ec369c252f190cd0b4e27cbfeb06d335124a` to `ccf66ee3286da9f63791bda3380646dfccfe42fa77ed3e398bd87ae1c52d705f`. Emerald remains `ac6c6087bc12fe5bd292659b043a3397925594d0b015c066a016f2f56af18cdc`. `courses.json` and `validate_source.py` were not rewritten.

## Reproduction commands

From the repository root:

```sh
python3 tools/course_pair_content_lab/generate_sources.py
python3 tools/course_pair_content_lab/validate_source.py
python3 tools/course_pair_content_lab/run_validation.py --timeout 120
```

The generator command was run once to apply the required Metro fix. It rewrote both owned recipes deterministically; Emerald remained byte-identical. The final evidence run did not invoke the generator.

## Exact final runner commands

All commands used cwd `/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm`. `ROOT` below is that path, `RUN` is the final run directory above, and `GODOT` is the default pinned binary. The runner inherited `HOME` unchanged and set private `TMPDIR`, `XDG_CACHE_HOME`, `XDG_CONFIG_HOME` and `XDG_DATA_HOME` beneath `RUN`.

```sh
/opt/homebrew/opt/python@3.15/bin/python3.15 /Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/tools/course_pair_content_lab/validate_source.py
/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot --version
/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot --headless --path /Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/work/course_pair_content_lab/run-75nelxsg/source --import
/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot --headless --fixed-fps 60 --path /Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/work/course_pair_content_lab/run-75nelxsg/source --script res://tools/course_pair_content_lab/validate_course_pair_content_lab.gd -- --course=emerald_rally
/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot --headless --fixed-fps 60 --path /Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/work/course_pair_content_lab/run-75nelxsg/source --script res://tools/course_pair_content_lab/validate_course_pair_content_lab.gd -- --course=metro_sunset
/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot --headless --fixed-fps 60 --path /Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/work/course_pair_content_lab/run-75nelxsg/source --script res://tools/course_pair_content_lab/validate_course_pair_content_lab.gd -- --course=emerald_rally
/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot --headless --fixed-fps 60 --path /Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/work/course_pair_content_lab/run-75nelxsg/source --script res://tools/course_pair_content_lab/validate_course_pair_content_lab.gd -- --course=metro_sunset
```

Engine pin: `tools/toolchain/pin/engine.txt`, SHA-256 `09aaadb504eae910cf35219df9d43200b316fb3b3a0ca9d27d9baa6f0ec272d1`; observed `4.7.2.stable.official.ed1daf0bf`. Private import returned 0. Each validator had a 120-second bound; Python and engine-version commands had 30-second bounds.

## Python source/layout measurements

| Course | Length m | Knots | Max grade | Min dense radius m | Nonlocal separation m | Width m | Surfaces |
| --- | ---: | ---: | ---: | ---: | ---: | --- | --- |
| emerald_rally | 3499.998317694347861 | 15 | 0.04247112621437708 | 33.45369181387577129 | 37.54132638524244214 | 11–16 | asphalt, gravel |
| metro_sunset | 3799.997606125259608 | 19 | 0.04448496010183497 | 28.41611013095535299 | 37.81434538121546041 | 11–20 | asphalt, concrete |

These dense Python measurements are layout screens, not handling or intersection acceptance. Emerald metrics match the supplied baseline. Metro changed as recorded above; its corrected minimum radius is 28.416110130955353 m, above the 28 m gate.

## Committed Godot pipeline results

| Course | Length m | Frames | Gates | Reset anchors | Grid slots | Clearance checks | Checks |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| emerald_rally | 3500.002899174409777 | 1752 | 45 | 72 | 8 | 592 | 1942 |
| metro_sunset | 3800.004268944883734 | 1902 | 49 | 78 | 8 | 640 | 2066 |

Each course ran twice in separate Godot processes and regenerated its derived data inside each process. All seven hashes below matched across passes. The 2 m sampler, closed transport, scene-description baker, progress builder and clearance validator are the committed implementations. No scene was instantiated.

### emerald_rally

- `clearance_sha256`: `bfb2fcb05016cbd896bc52d0a3888f3bbb51440ada540ff5f909ba8df7dd6d0f`
- `frame_table_sha256`: `ef41140c1a97d1a9034be7c061a761edf3c3cf71831b63d888578a48bb04b0c6`
- `progress_sha256`: `af43d85ef7d700c529643479b2c50ac0ca2d7b4326002e9085045a07bc067b89`
- `scene_canonical_sha256`: `44408267dd38d93fe150bae8d2c91e8104aee77b2555ba0a7997aab959807f72`
- `scene_sha256`: `c30fe27955c3284460b2b15f062d3e9aecd51170743a6d726b2a9ecef009ad70`
- `source_document_sha256`: `338b31b7c2d85b4927def21b7a11efd059d86d6d55ec816b2b8004771aad957b`
- `source_text_sha256`: `9e27a0d54608fa362dc68eb52f8bbda39e385b98e9f0e8dec55a84b0316c430e`

### metro_sunset

- `clearance_sha256`: `961acef47a437d2796371e52801472b9121e8726c687e1834530523f846f39ff`
- `frame_table_sha256`: `859441b78b0349c5157906c773cea2e653539aa90d7ee77fe5cebf69adee2d12`
- `progress_sha256`: `7329eb13a209cd6f46f62ac81443b66368f1bb630d887c277a7d908b7f2a718a`
- `scene_canonical_sha256`: `8e183754a93028b32018e98cf115edb993d4797aea0ed94234229d07947cf094`
- `scene_sha256`: `2c99ca4e9d048f31100da1b14c70adbb593dc75f90919112db3e8547e8bb9776`
- `source_document_sha256`: `dc01f02526af6bfcce05f78bbdd21a489e2a27548864ddb86bc4e1fd7b1aa491`
- `source_text_sha256`: `ff35e3d87a791b1822e6aedc8caaee7cd3f4b7856604ff89019e229c7cd75f6a`

## Negative controls

All controls use Emerald Rally. Python and Godot agree that all four are detected.

| Control | Authoritative gate | Result |
| --- | --- | --- |
| Nonclosed geometry | Shared parser with open span count, then cohort closed flag | Detected |
| Duplicate stations | Emerald `CourseProgress` | `duplicate_gate` |
| Invalid cohort surface ID | Cohort allowlist after shared parser/sampler | `moon-dust` rejected |
| Missing start grid | Emerald `CourseProgress`, zero rows | `bad_grid` |

The shared source schema intentionally accepts route-local surface IDs; the cohort allowlist is the additional content rule.

## Log hashes

| Log | SHA-256 |
| --- | --- |
| `engine_version.log` | `edff16c1721dd4ae989cadf29a01f574ae8d51b118221f664725bd6980bbba5d` |
| `godot_import.log` | `06bb70fb62105d3436e93c91e37725f82e929a00198b1fc1bab9832faeff51cd` |
| `godot_pass1_emerald_rally.log` | `05dfeb58b77082ca1ba7d1df04cba898e12c2bf78a66f79c84d01aa7045d76fc` |
| `godot_pass1_metro_sunset.log` | `7efdb19fac7a7067450fc6a39cea107c6780d6b32038b0b2a41c80880aeb5ce7` |
| `godot_pass2_emerald_rally.log` | `05dfeb58b77082ca1ba7d1df04cba898e12c2bf78a66f79c84d01aa7045d76fc` |
| `godot_pass2_metro_sunset.log` | `7efdb19fac7a7067450fc6a39cea107c6780d6b32038b0b2a41c80880aeb5ce7` |
| `source_gate.log` | `9be5799400e14f9f8feceb4cb3350dd02dcf3f4303d36c70bf2d08820c780af5` |

## Lab input hashes

| Input | SHA-256 |
| --- | --- |
| `content/courses/emerald_rally.json` | `ac6c6087bc12fe5bd292659b043a3397925594d0b015c066a016f2f56af18cdc` |
| `content/courses/metro_sunset.json` | `ccf66ee3286da9f63791bda3380646dfccfe42fa77ed3e398bd87ae1c52d705f` |
| `tools/course_pair_content_lab/README.md` | `b8abd497bb861fdf11e19607c6c19e6ff94d2a28632a4af789f991d38614521b` |
| `tools/course_pair_content_lab/courses.json` | `ec03b2f533c7c223f29fcdad5ea1577484d08c8a57617d01d5bfd6558737282b` |
| `tools/course_pair_content_lab/generate_sources.py` | `b89a9d408f6624bb207f61e470294c624b55e757c1e97e02e4c3836d205666ea` |
| `tools/course_pair_content_lab/run_validation.py` | `92c6343da830faa0aa4aade0d5aef86ed4ca0a3add1b14bb3a13835248936860` |
| `tools/course_pair_content_lab/validate_course_pair_content_lab.gd` | `36e854ffe8a69dda479e23b6c0ffaed4c4cf13d9105c17637ad41c5cea16402d` |
| `tools/course_pair_content_lab/validate_source.py` | `9c604ddf19885d93e649af95cd77e4cefaaf74b5493d02b404e8446a6b308a95` |

## Limitations

- No M7, handling, curvature suitability, visual, rendered-art, platform/controller, export or release acceptance is claimed.
- No car was driven and no lap pace, runtime occupancy or gameplay behavior was measured.
- Static clearance covers the three starter-car recipes against generated grid, anchors, gates and generated-scenery bounds. It does not cover future authored landmarks or final art.
- Python nonlocal separation is a coarse screen, not proof that intersections are legal or absent.
- Gate placement is lab-authored through the existing progress option, not a source-recipe change.
- The final run directory is ignored local evidence and is not a distribution artifact.
