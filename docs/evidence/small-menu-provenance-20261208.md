# Small-window menu and review attribution

## Small-window menu

The menu raises the body text from 8 to 12 screen px in a 960×540 window
and from about 10.7 to 12 at 1280×800. It preserves the menu's node paths
and confines the resized theme to the menu panel. The center stays fixed
when the content fits, and the panel scrolls vertically when necessary.

A longer pending save-failure message reproduced a clipped Quit button
at 960×540 in the first version. The final build scrolled 65 canvas px
when Quit received focus, bringing the whole button back inside the
window. The ordinary, pending and discard-confirmation captures at 960×540
and 1280×800 retained access to the menu actions. macOS clamped the
1920×1080 request to 1920×928. The ordinary menu's geometry and default
font size matched the base in that larger window.

The pinned engine passed all seven focused checks for Controls, pending
quit, profile slots, profile saves, profile runtime, race entry and UI
flow. The Controls check uses synthetic events. The coordinator captured
the actual macOS OpenGL viewport using a private profile with fixture
data. The platform checks used the development source. The published
dev.2 packages still have the earlier menu. The captures and test logs
are in `work/agents/resume-menu-native-check/`.

## Review attribution

The register recognizes more explicit route and model spellings in
historical report headers. The audit fell from 176 findings to 121.
Fifty-two previously unattributed reports now resolve to their named
routes, and three explicit StepFun identifier errors are resolved. All
380 previous attributions matched the baseline, and no findings were
added. The 25 fixture tests passed. The live zero-findings test still
fails on the 121 unresolved headers. The change leaves those entries open
where evidence does not establish the route.

## Independent review

Both first-round reviewers passed the measured layout. The GLM review
raised the vertical-margin risk. The coordinator reproduced the clipped button
with a longer message and added scrolling. The two scoped rechecks passed
the scrolling patch and explicit route-register changes. The reviewed
base was `ff923ca`, the menu patch SHA-256 was
`16c5a9b52df64aa1af0ed656352540074b7f13605fd1ee65e26f7002c311a281`,
and the route-register patch was
`1d8fdc9c3017b4cb3987bac76d41293c12775b297df7b4777b5b726ad7440d8b`.
The Mistral recheck's closing line names the r1 file. Its header hashes
and analysis cover the r2 ScrollContainer patch.
[Mistral r1](../../review/implementation/main-menu-readability-mistral-medium-r1-20261208.md), [GLM r1](../../review/implementation/main-menu-readability-glm53-flash-r1-20261208.md), [Mistral r2](../../review/implementation/menu-provenance-mistral-medium-r2-20261208.md), [GLM r2](../../review/implementation/menu-provenance-glm53-flash-r2-20261208.md).
