## PerfScope (Upcoming Release)

Adds **World of Warcraft Retail (`12.1.7`)** support alongside **WoW Forever (`1.60.1`)**, a wider 2-column Diagnostics Dashboard, full 9-graph Session Replay, 5-minute auto-clearing health alerts, and major performance optimizations.

### New
- **World of Warcraft Retail Support**: Packaged with multi-interface support for both **WoW Retail (`12.1.7`)** and **WoW Forever (`1.60.1`)**.
- **Wider 2-Column Diagnostics Dashboard**: Rearranged the 9 synchronized Diagnostics charts into 2 wider columns (`+52%` chart width) with the live **Recent Problems & Events** feed paired cleanly beside **Lua Churn**.
- **Full 9-Graph Session Replay & Paging**: Added **Jitter**, **Loss**, **BW**, and **Churn** graphs to the **Sessions** tab (matching all 9 Diagnostics timelines), plotted recorded incident markers on the replay chart, expanded the session summary with full network/hardware/top-addon metrics, and added mouse-wheel scrolling + `< / >` paging to browse all 50 saved sessions.
- **0.1s (10 Hz) Poll Rate**: Added an ultra-high-resolution `0.1s` sampling option in **Settings & API** and `/perfscope poll <0.1-10>`.
- **5-Minute Auto-Clearing Health Alerts & Conditional `Clear` Button**: Health card alerts (**Rendering**, **Network**, **Addons CPU**) now auto-clear after 5 minutes of smooth play instead of staying permanently red/amber from earlier spikes, and a `Clear` button appears automatically whenever there are active incidents to dismiss.

### Improved
- **Richer Structured Tooltips**: Redesigned all 4 Health Card tooltips with aligned sections, color-coded status badges, top 3 recent/session spike & CPU addons, and display/network CVars. Hovering any Diagnostics or Session Replay chart now shows a full multi-section snapshot (including Home Ping, Bandwidth Out, and exact matching incident messages).
- **Clearer Diag History Labels**: Renamed `Live History` to **Diag History** displaying actual wall-clock durations for your current Poll Rate (`30s`–`30m`), with an inline summary and hover tooltip noting that it controls the Dashboard Diagnostics **Full** zoom view.
- **Clearer Compact Strip Label**: Renamed `CPU 0.02ms` to `AddOns 0.02ms` in Compact Strip mode.
- **Lower Dashboard & HUD Overhead**: Built health card tooltips lazily on hover, fused Diagnostics timeline extraction into a single pass, cached unchanged HUD card text/colors, and eliminated redundant per-tick environment recapturing.
- **Cleaner GC Sweep Logging**: Coalesced multi-second incremental Lua garbage-collection cycles into a single summary event instead of logging consecutive harmless frames.

### Fixed
- **HUD Scaling Position Pinning**: Changing HUD Scale now keeps the HUD's top-left corner pinned at the same physical screen position.
- **Long Loading Screen False Freezes**: Loading screens longer than 3.5 seconds no longer log bogus freezes on exit.
- **Active Session Summary Preservation**: Resetting live counters no longer wipes already-recorded totals from the active session.
- **HUD Timeline Sync & Tooltip Cleanup**: Kept HUD 60s event markers aligned during zero-ping ticks, fixed Session Replay boundary event matching, prevented Diagnostics `mid` zoom from exceeding `full`, and ensured tooltips close cleanly when hiding windows with `ESC`.
