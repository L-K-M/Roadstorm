# Optional learning episode namespace

The experimental Jolt transport reconstructs its bridge when switching action
modes. Before this change, intent -> raw -> intent with the same seed reused
`sparrow.0:1101:racer:2` for both intent episodes, which the training client
correctly rejects. The bridge now accepts an optional deterministic namespace
of at most 64 ASCII letters, digits, underscores or hyphens. It appends a
nonempty namespace to the episode ID; callers are responsible for choosing a
new namespace for each reconstructed bridge. Empty or absent namespaces
preserve existing IDs. Invalid namespaces are refused, and the namespace is not
passed to the simulation recipe. This addition does not select a backend or
start training.

Against the old bridge, the namespace lab failed its first acceptance check
without a script error. The final private source export passed 14 checks,
including deterministic replay, distinct reconstructed bridges, reward ID,
repeat resets, legacy ID, option isolation and invalid input refusal. Existing
bridge and M4B v2 labs passed 684 and 152 checks respectively. The imported
project scan reported zero failures and zero warnings. In a separate private
experimental transport, intent -> raw -> intent produced distinct IDs and the
30-case curriculum matrix passed one 12-tick decision per case, with both
source hashes unchanged during the matrix. That prototype is not connected to
the training client, and this is not training, full-episode, reward-parity or
performance acceptance.

Independent review attempts did not produce verdicts: two OpenCode routes
returned server errors, the Command Code free route reported insufficient
credits, and the Pi Z.ai route timed out. The user explicitly authorized
waiving unavailable reviewers after alternatives; these attempts are a review
gap, not approvals. Hosted checks and later milestone reviews remain separate.
