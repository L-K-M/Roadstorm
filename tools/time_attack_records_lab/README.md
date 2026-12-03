# Time Attack record book private lab

Pure `TimeAttackRecords.record_attempt(profile, snapshot, event_id)` checks,
run by `./run_validation.sh` from this archive. The runner requires Godot
`4.7.2.stable.official.ed1daf0bf`, copies only the session, record-book,
profile-schema and roster sources into a temporary stage, redirects all
Godot home/config/data/cache paths there, and removes the stage on exit.
It never imports the shared checkout or touches real profiles, scenes,
physics, ghost storage or the network.

## Contract

- Accept only a complete, internally consistent `TimeAttackSession` snapshot
  with the session schema, completed state, intact canonical identity hash,
  entire ordered route, zero credits, no invalidation and a positive bounded
  microsecond interval equal to finish clock minus flying start. The car must
  already be unlocked. No attempt state is synthesized or repaired.
- `ta1.` plus SHA-256 of sorted JSON binds course ID, car ID, stock/garage
  configuration, configuration hash, assists, course revision, handling
  revision, a hash of the timer and engine revisions, and this slice's
  fixed `roadstorm.time_attack.style.v1` revision. The persisted entry uses
  exactly `ProfileSchemaV2.RECORD_KEYS`; course ID and configuration mode are
  carried by the key rather than extra schema fields.
- Compare positive milliseconds rounded half up, matching the results display.
  A strictly lower value replaces the entry. Ties and slower attempts are
  successful `no_op` results with no profile write or event consumption.
- The profile `event-NNNNNNNNNNNN` ID must equal `next_event_sequence`.
  A committed change appends it once to `applied_transaction_ids` and advances
  the sequence once. An already-applied ID is an
  idempotent `duplicate` no-op. Invalid snapshots consume nothing.
- At `ProfileSchemaV2.MAX_RECORDS` (320), a distinct key is refused with
  `record_capacity`. No eviction or silent destruction occurs. This covers all
  216 Arcade Rush and 72 Time Attack stock bindings plus 32 headroom slots.
  Improving an existing key remains possible. The recent applied-ID window is
  bounded at 128 actual accepted receipts; a full window prunes its oldest
  receipt when a new event commits, rather than refusing the event. Pruned IDs
  fail closed as stale. Invalid snapshots consume nothing.
- Results are `recorded`, `no_op`, `duplicate`, or `refused`. Only `recorded`
  returns a detached, validated, sealed `profile`. Every disposition leaves the
  input untouched. All unrelated fields, previous ghost-index entries,
  credits and progression are preserved by deep copy.

The validator exercises fastest replacement, ties, slower times, sub-ms
rounding, malformed/forged/non-completed snapshots, every missing snapshot
field, all identity dimensions, dictionary order, event idempotence and
sequence controls, locked cars, both capacities, deep detachment and v2 schema
validity. The failure probe deliberately expects `no_op` for a valid first
record and must exit 3 with one failed check.

These are synthetic contract fixtures, not measured gameplay standards,
release evidence or a ghost implementation. Runtime wiring and actual
profile publication through `ProfileSession` remain outside this slice.
