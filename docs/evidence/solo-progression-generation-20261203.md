# Repeat solo progression saves

A normal solo finish could write a new profile but failed if a profile
already existed. The result candidate carried its loaded generation, and
the profile store required a newer generation. Earlier race checks began
with an empty user directory and had missed the second write.

RaceWorld now applies the new generation when it submits a detached
candidate to the existing optimistic profile writer. Each attempt binds
its event ID before driving so a duplicate result retains its original
identity across the save. Rematch binds a fresh attempt ID. The profile
writer still checks that its base snapshot is current.

The real Quick Race lab saved a profile through the menu before racing.
With the probe alone, the previous source failed six checks including
credit publication, generation, and the menu wallet. The fixed
candidate passed 18 checks. Two actual finishes, including a rematch,
each updated the wallet and a replay of the first result stayed
idempotent. The Time Attack lab passed 32 checks with an existing
profile, including one new best and its ghost, plus an equal-time
no-op. Both used private user data and the pinned Godot editor.

Logs are under
`work/agents/continuation-20261203/solo-generation-regression/`.
