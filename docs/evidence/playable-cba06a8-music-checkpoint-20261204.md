# Main menu and results audio reviews at cba06a8

[Reflection Beam Contributor](../../review/implementation/music-cba06a8-beam-contributor.md)
through Command Code and [GLM 5.4](../../review/implementation/music-cba06a8-glm-5-4.md)
through Z.ai and Pi reviewed the same immutable source separately. They
verified the actual Arcade Rush finish and timeout result, menu and Garage
ownership, adjusted music gain, original asset hashes and QOA loop
durations. Both requested a correction to the audio integration lab.

The lab assumed menu playback starts automatically under the Dummy
driver. The application suppresses that playback on a headless boot with
Dummy. The corrected lab starts its own stream before the focus check.
The pinned engine reproduced 133 passing checks on Dummy and CoreAudio,
including focus loss and regain. The known deliberate invalid-profile
refusal was preserved.

The added manifest references also reconcile all 14 missing
candidate-limitation references found on the full registry. The candidate
checker now passes for all 24 entries. The rights dispositions and
release flags remain gated. Actual listening and mix acceptance are
still open.
