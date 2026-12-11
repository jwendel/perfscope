# IPStats

A lightweight network, latency, packet-loss estimation, FPS, freeze, and profiler HUD + session recorder addon for **World of Warcraft: Forever** (`_forever_`, Interface `16001`).

Inspired by [NetStats](https://www.curseforge.com/wow/addons/netstats), expanded with modern WoW Forever API telemetry and automatic SavedVariables session recording.

## Tracked Metrics

| Metric | Source API | Notes |
| --- | --- | --- |
| **FPS & Frame Time** | `GetFramerate()`, `OnUpdate` delta | Live FPS, current/peak frame time (ms), and live sparkline |
| **Freezes & Stutters** | `OnUpdate` frame delta | Counts stutters (≥100 ms) and freezes (≥250 ms), ignoring loading screens |
| **Home & World Ping + Jitter** | `GetNetStats()` | Home/world latency (ms), rolling jitter EMA, spike counter, and live sparkline |
| **Packet Loss & Loopback RTT** | `C_ChatInfo.SendAddonMessage` self-whisper | WoW exposes no native `GetPacketLoss()` API; IPStats sends a low-rate (3s) self-whisper probe to estimate rolling drop % and RTT, safely skipping `AddOnMessageLockdown` / throttles |
| **Bandwidth & IP Protocol** | `GetNetStats()`, `GetNetIpTypes()` | Download/upload KB/s, IPv4/IPv6 detection, passive bandwidth-stall counter |
| **Streaming / Background DL** | `GetAvailableBandwidth()`, `GetDownloadedPercentage()`, `GetBackgroundLoadingStatus()` | Shown in tooltip when active/available |
| **Addon & Lua Memory** | `collectgarbage("count")`, `UpdateAddOnMemoryUsage()` | Low-overhead Lua heap + periodic addon memory scan |
| **Addon & App CPU** | `C_AddOnProfiler` | Overall addons CPU, application CPU, peak ms, and >5ms/>10ms frame spikes (when enabled) |
| **Session Recording** | `SavedVariables: IPStatsDB` | Persists rolling session summaries, downsampled snapshots, and anomaly events (`freeze`, `ping_spike`, `probe_timeout`, `zone_change`) |

## Installation (WoW Forever)

Symlink or copy the `IPStats/` folder into your WoW Forever AddOns directory:

```bash
./scripts/link-addon.sh "/path/to/World of Warcraft/_forever_/Interface/AddOns"
```

Or copy it manually to:
`.../World of Warcraft/_forever_/Interface/AddOns/IPStats`

## Slash Commands

Use `/ipstats` (or `/ips`):

- `/ipstats show | hide | toggle` — Show or hide the HUD
- `/ipstats lock | unlock` — Lock or unlock window dragging
- `/ipstats scale <0.6-2.0>` — Scale the HUD
- `/ipstats hide <metric>` / `/ipstats showmetric <metric>` — Toggle `fps`, `ping`, `packetloss`, `bandwidth`, `freezes`, `memory`, `cpu`
- `/ipstats hidegraph <fps|ping>` / `/ipstats showgraph <fps|ping>` — Toggle live sparklines
- `/ipstats probe on | off | reset` — Control loopback packet-loss probing
- `/ipstats record start | stop | status | clear` — Manage SavedVariables session recording
- `/ipstats stats` — Print a one-line snapshot to chat
- `/ipstats reset` — Reset HUD position & settings (keeps saved sessions)

## Recorded Data Location

Recorded sessions are written by WoW on logout / `/reload` to:
`.../World of Warcraft/_forever_/WTF/Account/<ACCOUNT>/SavedVariables/IPStats.lua`
