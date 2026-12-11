## PerfScope v0.2.0

Major Diagnostics Dashboard overhaul with interactive chart scrubbing, a 4-subsystem health scorecard, Session Replay, and configurable polling & history settings.

### New
- **All-in-One Diagnostics Dashboard**: Replaces the old Overview tab with a live 4-subsystem Health Scorecard (**Rendering**, **Network**, **Addons CPU**, **UI Lua / GC**), a **3x3 grid of all 9 synchronized charts** on one page (FPS, Frame Time, Frame Jitter, World Ping, Net Loss, Bandwidth In, CPU, UI Lua Memory, and Lua Churn), a live **Recent Problems & Events** feed, and a hoverable system summary footer.
- **Interactive Chart Hover & Event Markers**: Hover any chart on the HUD, Diagnostics Dashboard, or Session Replay to inspect exact historical values and timestamps with synchronized crosshairs across all 9 Dashboard timelines and color-coded markers for freezes, stutters, ping spikes, network stalls, GC sweeps, and addon spikes.
- **Session Replay**: Select any saved session on the **Sessions** tab to scrub through its recorded FPS, Frame Time, Ping, CPU, or UI Lua Memory timeline alongside timestamped incidents, plus **Start New Session** and **Stop & Save** buttons.
- **Configurable Polling Rate, History & Retention**: Choose your **Poll Rate** (`0.5s`, `1s`, `2s`, `5s`), **Live History** depth (`300` to `1800` samples, resized without losing active data), and **Saved Sessions** limit (`5` to `50`) in **Settings & API** or via `/perfscope poll` and `/perfscope history`.
- **HUD Opacity Slider**: Smoothly adjust HUD background transparency from `0%` to `100%` by dragging or scrolling in **Settings & API**.
- **Frame-Time Jitter & Lua GC Churn**: Added frame pacing jitter (`±ms`), UI Lua allocation rate (`+KB/s`), and major GC sweep tracking across the HUD, Dashboard, and recorded sessions.
- **Top Addons Sort Modes & Spike Tooltips**: Sort Top 10 CPU addons by **Recent**, **Session**, **Peak**, or **>10ms** spikes, and hover any bar for detailed CPU averages and spike counts (`>10ms`, `>50ms`, `>100ms`).
- **Chat Health Summary**: Added `/perfscope health` to print the current 4-subsystem health report and latest incidents to chat.

### Improved
- **Cleaner HUD & Compact Strip**: Removed the redundant red `REC` badge from the HUD header and compact strip (sessions record silently in the background) and added the PerfScope icon to the compact strip.
- **Higher-Resolution Session Recording**: Recorded sessions now capture 2-second snapshots (up to 900 samples per session) with frame jitter, Lua GC churn, background FPS cap state, and incident logs.
- **Background FPS Cap Awareness**: Alt-tabbing while WoW's background FPS cap is enabled no longer triggers false rendering warnings or stutter counts.
- **Lower Dashboard Overhead**: Eliminated redundant per-second backdrop and replay redraws when the Diagnostics Dashboard is open.

### Fixed
- **HUD Position Jumping on Reload**: Fixed toggling graphs shifting the HUD vertically right after `/reload` before the window was moved.
- **False Startup Addon Spikes**: Login and reload bursts no longer flood the live incident feed during the initial loading grace window.
- **Session Counter Isolation & Chart Minimums**: Fixed cumulative freeze/stutter/spike counters carrying over into newly started sessions and prevented empty zero samples from skewing FPS and World Ping chart minimums.
