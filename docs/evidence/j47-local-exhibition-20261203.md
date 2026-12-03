# Local exhibition from the lobby

The actual Local Multiplayer Lobby starts a stock exhibition with one to
four locally owned seats. Classic fills the other eight-grid positions.
The race advances one shared simulation. Each local seat has a camera,
speed and drift HUD, player identity, position, lap and race clock.
Three-player mode draws a standings map in the spare quadrant. The site
of every listener comes from that seat's own camera and the audio director
shares its existing voice budget. This playback adapter renders gain
and pitch; stereo pan is not yet connected.

The pinned headless lab passed 155 checks, using separate synthetic input
frames for each joined slot. A one-seat run drove from grid to finish,
published a no-credit result and rematched. It also proved that a device
loss on results blocks rematch while leaving results intact. The final
windowed run at 1280 by 720 passed 159 checks in GL Compatibility on Apple
M4 Max and captured all four layouts. The captured 3- and 4-player views
show different car positions/speeds and their own seat labels. The three-
player map's standings labels can crowd together at the grid.

Physical controllers, full races with several human seats, rear-view
comfort with a physical pad, graphics timing, accessibility-assist tuning
and the Local Cup remain separate work. Art still includes reward-car
dimension blocks.

Run the frozen-source lab with
`tools/local_exhibition_lab/run_validation.sh --output work/local-exhibition`.
The private runs and PNGs are in `work/agents/continuation-20261203/j47-live/`.
