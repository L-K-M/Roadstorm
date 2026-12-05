#!/usr/bin/env bash
# Test-only fake. Every hang mode expires on its own within FAKE_CHILD_LIFETIME.
# PID files are evidence, never cleanup handles. No process enumeration.
set -u
lifetime="${FAKE_CHILD_LIFETIME:-2}"
if [[ ${1:-} == "--version" ]]; then
  if [[ ${FAKE_GODOT_VERSION_HANG:-0} == 1 ]]; then
    : > "${FAKE_GODOT_HANG_START_FILE:?}"
    # Grandchild self-expires even if its parent is interrupted.
    bash -c 'sleep "$1"; : > "$2"' _ "$lifetime" "${FAKE_GODOT_CHILD_DONE_FILE:?}" &
    child=$!
    printf '%s\n' "$child" > "${FAKE_GODOT_HANG_PID_FILE:?}"
    trap ': > "${FAKE_GODOT_TERM_FILE:?}"; exit 143' TERM INT HUP
    wait "$child"
    exit 0
  fi
  if [[ ${FAKE_GODOT_VERSION+set} == set ]]; then
    printf '%s' "$FAKE_GODOT_VERSION"
  else
    printf '%s\n' '4.7.2.stable.official.ed1daf0bf'
  fi
  exit "${FAKE_GODOT_VERSION_RC:-0}"
fi

if [[ -n ${FAKE_GODOT_LOG:-} ]]; then
  printf '%s\n' "$*" >> "$FAKE_GODOT_LOG"
fi

if [[ ${FAKE_GODOT_SIGNAL_TEST:-0} == 1 ]]; then
  if [[ -n ${FAKE_GODOT_START_FILE:-} && ! -e "$FAKE_GODOT_START_FILE" ]]; then
    bash -c 'sleep "$1"; : > "$2"' _ "$lifetime" "${FAKE_GODOT_CHILD_DONE_FILE:?}" &
    child=$!
    printf '%s\n' "$child" > "${FAKE_GODOT_CHILD_PID_FILE:?}"
    : > "$FAKE_GODOT_START_FILE"
    trap ': > "${FAKE_GODOT_TERM_FILE:?}"; exit 143' TERM INT HUP
    wait "$child"
    exit 0
  fi
fi

if [[ -n ${FAKE_GODOT_MUTATE_SOURCE_FILE:-} ]]; then
  printf '\n# synthetic source mutation\n' >> "$FAKE_GODOT_MUTATE_SOURCE_FILE"
fi
if [[ ${FAKE_GODOT_MUTATE_STAGE:-0} == 1 ]]; then
  for arg in "$@"; do
    case "$arg" in
      */stage|*/stage/)
        printf '\n# synthetic stage mutation\n' >> "$arg/src/race/race_jolt_backend.gd"
        break
        ;;
    esac
  done
fi

for arg in "$@"; do
  case "$arg" in
    *jolt_ranking_reuse_lab.gd)
      if [[ -n ${FAKE_GODOT_LAB_MARKER:-} ]]; then
        : > "$FAKE_GODOT_LAB_MARKER"
      fi
      printf '%s\n' 'JOLT_RANKING_SUMMARY {"pass":true,"failed":0,"trace_parity":true,"invalid_world_recoveries":1}'
      exit 0
      ;;
    *runtime_trace_lab.gd)
      python3 - "${JOLT_RUNTIME_TRACE_OUT:?}" <<'PY'
import json
import sys

trace = []
for tick in range(120):
    trace.append({
        "tick": tick,
        "ranking": ["p1", "p2"] if tick < 60 else ["p2", "p1"],
        "invalid_recoveries": ["p1"] if tick == 0 else [],
    })
with open(sys.argv[1], "w", encoding="utf-8") as handle:
    json.dump({"trace": trace, "invalid_world_recoveries": 1}, handle)
PY
      exit 0
      ;;
  esac
done
exit 0
