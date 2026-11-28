# M1.8/M5.9 cosmetic damage lab

Headless contract lab for `src/presentation/cosmetic_damage_state.gd`.

## Files

- `validate_cosmetic_damage_lab.gd` headless SceneTree entry point
- `cosmetic_damage_lab_checks.gd` cases and assertions
- `failure_probe.gd` deliberate failing-check proof
- `run_validation.sh` private frozen-archive runner

## Running

```sh
tools/cosmetic_damage_lab/run_validation.sh
```

Exit 0 requires validator `pass:true`, zero failed checks, and a nonzero failure probe. No M1.8/M5.9/full game acceptance is claimed.

## Bounded retention

The reducer retains a bounded number of events and contact links per car. A
replay of an ID that was evicted from that window is refused as
`TICK_OUT_OF_ORDER` when its tick is older than the watermark, and re-applied
when its tick equals the watermark. That is the documented cost of the bound:
idempotency is guaranteed only inside the retained window, and contact-ID
eviction follows the FIFO order the content digest fingerprints.
