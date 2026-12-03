# M4B iteration 3 frozen dry run at 7dcc76e

The coordinator ran the real check-only path from
`7dcc76e32080926433cf185db85e66f7a0a167aa` with the pinned Python
environment and Godot 4.7.2. Git provided the explicit 2,418-file
archive. The runner verified the extracted source bytes, and the
matrix used the same archive without a working-tree overlay.

- Source tree `18247a26f891e02edb35e7774ecf2e7dc23ae616`
- Source archive SHA-256 `d0ff76d23835f397644eda454e633829ab8ad522dadca3819494ba3492616514`
- Check-only ledger SHA-256 `973c1df8fbf64bba6b5d0d6dc71847e89ba4568ff5a69b546cfa85d605de2403`
- Matrix SHA-256 `e1d2fc6b26407b3c0a0ab1502646b560f44eb87d654785c0d3d57d3bd4002d43`

Exit 0, `dry_run_passed`. The check produced four real decisions
per style, zero optimizer state entries and zero optimized decisions.
Intent export parity error was 2.6524e-6. The real 54-row midpoint
matrix completed 742 checks, with zero procedure failures and zero
Classic rows. It took 79.401408 seconds inside the evaluator.
The complete operation took 93.700581 seconds. The broader Python
learning suite passed 113 checks, including the archive integrity
and immutable evaluator-route coverage.

Artifacts are in
`work/agents/continuation-20261203/7dcc76e-frozen-dry/run/`.
The ledger records frozen dry-run evidence and eight check-only
decisions for the cumulative ledger. This run measures the real
pipeline using the transfer actor. Two independent implementation
reviews, the separately authorized initialization probe and its
measured projection, the bounded training run, and selection and
holdout checks remain open.
