# Riviera production mix captured in-engine

The `d7e83ee` source ran the real Riviera RaceWorld under pinned Godot 4.7.2,
with the Dummy audio driver and real-time physics. The solo Quick Race used
the lab driver. Four-seat Local Exhibition used the existing local control
frame driver with four synthetic seats. An `AudioEffectCapture` on the
Master bus recorded the first 12 wall-clock seconds after GO. Each run
played its course score and kept the production engine and tire voices.

| Run | Running ticks | Stereo frames at 44.1 kHz | Peak | Frames above full scale | Discarded frames | Max active voices |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Solo Quick Race | 721 | 503,808 | 0.692 | 0 | 0 | 15 |
| Four-seat Local Exhibition | 720 | 507,904 | 0.754 | 0 | 0 | 12 |

The project loudness meter measured −14.90 LUFS and −2.99 dBTP for solo,
and −14.61 LUFS and −2.38 dBTP for four-seat over these excerpts.

The WAV SHA-256 values are
`c801a03c481cbc61ed9b3e27681cf1835fdef4f3fb75c63127114db0a6d60e2b`
for solo and
`b078289cf881c6c0c0662e725500534f7e3cb85eb454d1f36a55dfcbe19a5114`
for four-seat. The exact commands, runner, track source hashes and clip
recipes are in `work/agents/resume-audio-listening-pack/`. The local
review set also includes eight production theme excerpts with original
levels and a four-second end-to-start excerpt for each loop.

The capture establishes the mixed signal and headroom in these two scenes.
No review route passed the blinded waveform control. Perceptual balance,
speaker or headphone output, device latency and the final listening gate
remain open.

## Listening controls

Two local Qwen2.5-Omni builds received the same blinded 6.5-second WAV
through the llama.cpp audio input. The 3B model returned a third onset
outside the file. The 7B model located all three groups within 0.25
seconds and reported two pitch directions and one tone count incorrectly.
The WAV was synthetic and the answer key was withheld. Both weight files
and projectors matched their publisher hashes.
[3B weights](https://huggingface.co/ggml-org/Qwen2.5-Omni-3B-GGUF),
[7B weights](https://huggingface.co/ggml-org/Qwen2.5-Omni-7B-GGUF).

The controls yielded no reliable listening reviewer. No Roadstorm audio
was sent to either model. The measured captures, separate theme cues
and blinded control results are retained for review under
`work/agents/resume-audio-listening-pack/` and
`work/agents/resume-listening-capability/`.

## macOS native audio driver

The same pinned source and capture harness ran both Riviera cases with
the CoreAudio driver and a headless display. Each capture delivered
576,000 stereo frames at 48 kHz across 720 running ticks. Solo and
four-seat peaks were 0.756 and 0.839. Both played music with zero
discarded or over-range frames. The highest active voice counts were
15 and 12. The observations describe the Master bus driven by the
native audio driver.

The CoreAudio log and waveforms are under
`work/agents/resume-audio-listening-pack/`. Device-to-ear listening
and the mix approval still need verification.
