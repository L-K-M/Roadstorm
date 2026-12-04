# Banked sliding-spark preparation

The opt-in terrain cosmetic controller now supplies the full velocity tangent
to the accepted support plane, including its vertical component, to the shared
spark pool. The pool validates the optional support normal and tangent, uses
that plane for the backward and lateral directions, and retains the existing
flat-source behavior when no normal is provided. Its launch kick remains
world-up; the terrain sampler accepts only upward-facing support normals.
No authoritative physics, collision, race rules, RNG, capacity, source order,
pause or visibility behavior is changed.

## Validation

The author observed the same expanded tests fail before the fix: five of 57
terrain checks and 18 of 154 spark checks failed. Afterward all passed. The
coordinator applied patch SHA-256
`2246e6e0c143f04e8353cde0c39f1113b1ced19de450aeab0be1f47bb9209068`
to a fresh archive of `a7b555f` and reproduced 57 terrain and 154 spark
checks on the pinned Godot editor. The author also ran 120 existing cosmetic
damage checks. The exact patched archive passed
`scripts/build.sh -- --strict-warnings`.

The [Mistral review](../../review/implementation/banked-sparks-mistral-20261204.md)
passed this development slice by static inspection of the patch and retained
evidence; it did not rerun the engine. A separate GLM review ended with an
incomplete sentence and no verdict, and a replacement free route returned a
server error. Earlier required review attempts also hit rate limits and other
replacement failures. Under the user's explicit direction to waive unavailable
reviews after alternatives fail, the missing second review is **waived, not
passed**.

The tests cover a 20-degree bank and selected velocities, not every terrain
normal. No rendered spark appearance, audio, four-view readability, full-race
behavior, frame budget or release acceptance is claimed. The feature remains
behind the development cosmetic and terrain flags; prepared assets remain
release-excluded.
