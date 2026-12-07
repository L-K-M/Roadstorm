# Owner decisions, 2026-12-07

The project owner answered the open owner questions in the coordinator
session on 2026-12-07. This record quotes or closely paraphrases those
answers and states how the project applies them. It records decisions only;
it does not claim that any review, test or platform check took place.

| Question | Owner answer | How it is applied |
| --- | --- | --- |
| First cup length: about 13 to 16 minutes against the roughly 10-minute target (`economy-pacing-20261206.md`) | Leave it for now; the owner wants to test manually how it feels. | No change to laps, events or course length. The question stays open until the owner's playtest. |
| Learned opponent training (M4B) | "Authorized." | Training may start once its technical prerequisites hold (Jolt as the production backend, the M4B freeze rebound to it). The budget is the ceilings in `docs/OPPONENT_AI.md` "Experiment budgets and handling freeze": pilot at most three iterations, each at most 500,000 decision steps or eight local-machine hours, total at most 24 machine-hours or 96 CPU-core-hours with at most four workers; final training at most 48 machine-hours or 192 core-hours across three seeds, and one diagnosed revision round with the same allocation. Local machine only, no paid compute. These ceilings were proposed back to the owner on 2026-12-07; a different owner budget replaces them. |
| Release inclusion of the registered candidate assets (38 entries in `assets/manifest.json`, all `llm_script_generated`) | "Anything an LLM made is fine to use." | The owner approves use and release inclusion of project assets made by LLMs or by LLM-written generators. Each entry's rights record keeps its provenance. This approval is not a perceptual review: listening, visual and play reviews that the entries record as not done remain not done. |
| Product title (M9.6) | The title is decided: Roadstorm Racer!. The owner will not register or clear a trademark. | Roadstorm Racer! is the final title. No trademark search, registration or clearance is planned; the public-domain dedication still is not trademark clearance, and the owner accepts that risk. |
| Release destination (M9.6) and publication (M9.7) | "I think just push a build to GitHub." | The release destination is GitHub Releases on the project's public GitHub repository. The owner authorizes publishing builds there. While M9 gates remain open (target-platform verification, rights audit), a published build is labelled a development pre-release, not the finished game. |

Still open with the owner after this record: the first-cup length (above),
the Thunderbrick unlock rule (Storm Tour standings victory; see
`economy-pacing-20261206.md` recommendation 3), and whether to integrate the
uncommitted theme set under `assets/audio/themes/` and `tools/music_lab/`.
