# Local Cup host authority after reconnect

If the connected host withdraws while the other player is disconnected,
the remaining player keeps their slot, device binding and current race.
The race stays paused. Reconnect or explicit device replacement transfers
authority from the retired host to the lowest eligible human slot. A host
who only disconnected keeps authority.

The pre-fix lifecycle control failed ten new assertions for reconnect
and replacement. The corrected lifecycle suite passed 909 checks and
the real deferred-host scenario passed 35. The real race remained
unscored during withdrawal and reconnect, advanced after an explicit
resume and returned to the main menu. The adjacent Stock and Garage rules
passed 914 and 159 checks. The implementation worker reran the existing
34-check live withdrawal scenario and 107-check lobby suite.

The real race harness used synthetic device events through the local
controls API. The lifecycle tests cover explicit device replacement.
Physical controller reconnect and replacement require hardware.
