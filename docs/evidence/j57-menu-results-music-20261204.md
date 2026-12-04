# Original main menu and results music

The main menu and Garage share **Open Road Welcome**, a 40-second F-major
loop. Classified results play **Podium Spark**, a 16-second D-major loop
with a bell arpeggio and a four-note motif. StepFun 5 Preview through Pi
authored both scores under the recorded StepFun terms disposition.

| Measure | Open Road Welcome | Podium Spark |
| --- | ---: | ---: |
| Tempo | 96 BPM | 120 BPM |
| Integrated loudness | −14.5 LUFS | −14.7 LUFS |
| True peak | −1.5 dBTP | −1.5 dBTP |
| Maximum boundary step | 0.002899 FS | 0.001617 FS |

Both are stereo 48 kHz signed 16-bit PCM. Independent regeneration matched
both committed WAV hashes. The asset manifest records the exact editable
scores, recipes, hashes, meters and commands.

The menu's Music volume setting applies immediately. Opening Garage keeps
the same player. The race uses one music player for the selected circuit
and its classified results. Finishing or timing out switches the stream,
mutes the cars and leaves the result music on the same Music setting.
Rematch restores the course loop. Loss of focus pauses both menu and
results music.

The pinned engine audio lab now passes 133 checks on both Dummy and
CoreAudio, including its deliberate invalid-profile refusal. On Dummy the
lab starts the menu player explicitly before testing focus. The actual Arcade Rush regression passed 28,
including a completed run, a saved time, rematch, timeout, returning to
the menu and track changes on both result paths. The six-course music lab
again passed 54 checks after sharing the loop-loading code.

Both WAVs are development candidates excluded from release. Independent
listening, audible QOA seam quality and mix approval remain open.
