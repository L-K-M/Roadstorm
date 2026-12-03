# Bounded retry for a completed headless import

Hosted runs 47199612204 and 47200532179 failed during the third cold
runtime-error fixture import, before the injected error was exercised.
Run 47203798262 also hit editor exit 134 while preparing the Windows
export. The retained engine log completed asset import and editor layout
loading before the abort and reported no script error. The abort's engine
root cause is unverified.

The canonical scratch importer now retries once after that specific
completed, error-free import abort. It retains the first log, removes
only the private cache, and requires a successful second invocation,
engine warning/error gates and a real cache. It writes the reuse marker
after verification. Earlier aborts and diagnostic failures remain fatal.

The diagnostic test passes under sh and dash. It checks a completed
abort, a repeated abort, an early abort, a script error and a clean
first import. The full pinned runtime-error lab also passed its six
cases in an isolated local archive with the change. Hosted follow-up
is tracked separately.

The first complete hosted run with the retry passed the main CI job. Its
export self-test exposed two old mock exporters that reported a successful
import without creating a cache. Those fixtures now call the verified
editor for import, then retain their simulated report-deletion/replacement
failure. The runtime importer keeps its cache check.
