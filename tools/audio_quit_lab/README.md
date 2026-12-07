# Quit with live audio

Regression lab for the audio shutdown warning: quitting while race or menu
audio plays, or within one audio mix of stopping it, left AudioServer
playbacks and their streams alive at exit, and the engine printed
`WARNING: N ObjectDB instances were leaked at exit`
(`docs/evidence/race-audio-cleanup-20261207.md`). `src/boot/app_quit.gd` now
releases that audio before every product quit.

`audio_quit_lab.gd` runs `quit_probe.gd` once per case in a child process of
the same engine on the same project (`--headless --fixed-fps 60
--audio-driver <driver>`) and judges the child's log and exit code. The probe
boots the real game (boot scene, menu, the default eight-car race scene),
waits until the race audio has been live for 300 ms of wall-clock time, takes
a weak reference to every live playback and quits:

| Case | Quit path | Passes when |
| --- | --- | --- |
| `close-race` | window close request during the race (notification, then the root window's `close_requested`, as the close button and Cmd+Q deliver it) | race audio was live, every tracked playback is released before exit, no leak warning |
| `menu-quit` | return to the menu, then its Quit button on the menu's first frame | every tracked playback (the race's, and the menu theme's when a real driver plays it) is released, no leak warning |
| `direct-quit` | control: `SceneTree.quit()` during the race, bypassing the product paths | tracked playbacks are still alive at exit, so the probe detects unreleased audio |
| `stalled-driver` | `close-race` while the probe holds the AudioServer lock, so nothing mixes | the quit still finishes within 2 s, after the quit handler's timeout warning |

Every case must also exit 0 without engine or script errors, and the product
cases must quit within 2 s of the request.

The deterministic signal is the count of tracked playbacks still alive in the
probe's `_finalize()`, which runs after the scene tree is freed, when the main
loop no longer updates the AudioServer. Whether the engine then prints the
leak warning depends on whether its audio thread happens to mix once more
during shutdown, so the warning is checked as absent on the product paths and
only recorded for the control. With CoreAudio no warning was printed on
`a47e0ed`, but the playbacks were equally unreleased.

```sh
godot --headless --fixed-fps 60 --path <imported scratch copy> \
  --script res://tools/audio_quit_lab/audio_quit_lab.gd -- \
  [--driver=Dummy|CoreAudio] [--cases=close-race,menu-quit,direct-quit,stalled-driver] \
  [--out-dir=<absolute directory for the child logs>]
```

It prints `AUDIO_QUIT_RESULT {...}` and exits 1 when a check fails. The waits
are wall-clock time because `--fixed-fps 60` decouples frames from the audio
thread, so the lab is in the `extended` tier, not the blocking one. Child
output goes through `/bin/sh`, so it runs on macOS and Linux only. Under the
Dummy driver the menu theme does not play, so `menu-quit` only checks the
race's playbacks there. It does not test audible output, other platforms'
drivers, the Steam Deck, or a quit from a signal (Ctrl+C in a terminal).
