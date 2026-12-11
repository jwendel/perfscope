<p align="center">
  <img src="assets/logo.png" alt="PerfScope Logo" width="160" />
</p>

# PerfScope

A lightweight network, latency, packet-loss estimation, FPS, frame-time, freeze, and profiler HUD + diagnostics dashboard & session recorder addon for **World of Warcraft** (**Retail** `12.1.7` / Interface `120107` and **Forever** `1.60.1` / Interface `16001`).

Inspired by [NetStats](https://www.curseforge.com/wow/addons/netstats), expanded with scaled live graphs, full `C_AddOnProfiler` telemetry, top-addon CPU/memory breakdowns, hardware/network CVar capture, and automatic SavedVariables session recording.

## Screenshots

| Full HUD (All 7 Graphs) | Translucent HUD | Detailed Hover Tooltip |
| --- | --- | --- |
| ![Full HUD](assets/screenshot-hud-full.jpg) | ![Translucent HUD](assets/screenshot-hud-translucent.jpg) | ![Hover Tooltip](assets/screenshot-hud-tooltip.jpg) |

## Tracked Metrics & Live Graphs

| Metric | Source API | Notes |
| --- | --- | --- |
| **FPS & 1% Low FPS** | `GetFramerate()`, `OnUpdate` 240-frame ring | Live FPS, 1% low FPS, and scaled history graph |
| **Frame Time, Jitter & Freezes** | `OnUpdate` delta | Avg / p99 / peak frame time (ms), frame-to-frame jitter (`±ms`), stutters (≥100 ms), freezes (≥250 ms), scaled frame-time graph |
| **Home & World Ping + Jitter** | `GetNetStats()` | Home/world ping, rolling baseline, EMA jitter, spike count, scaled world-ping graph |
| **Net Loss / Health** | `GetNetStats()` + passive 60s anomaly estimator | Uses native 5th return if exposed; otherwise estimates loss/instability from socket stalls, severe spikes, and world/home divergence + optional scaled loss graph |
| **Bandwidth & IP Protocol** | `GetNetStats()`, `GetNetIpTypes()` | Download/upload KB/s, IPv4/IPv6 detection, scaled bandwidth-in graph |
| **Streaming / Background DL** | `GetAvailableBandwidth()`, `GetDownloadedPercentage()`, `GetBackgroundLoadingStatus()`, `GetFileStreamingStatus()` | Captured & displayed in tooltip when active |
| **UI Lua Memory & GC Churn** | `collectgarbage("count")`, on-demand `UpdateAddOnMemoryUsage()` | Live UI Lua heap, allocation churn rate (`+KB/s`), GC sweep counter, Top 10 memory addons (on-demand), optional scaled UI Lua Memory graph |
| **Addon & App CPU + Spikes** | `C_AddOnProfiler` (dynamic `Enum.AddOnProfilerMetric`) | Captures every available metric for overall addons, game app, PerfScope, and Top 10 CPU addons sortable by Recent / Session / Peak / `>10ms` spikes + dual-layer scaled CPU graph |
| **Environment & Context** | `GetBuildInfo()`, `GetPhysicalScreenSize()`, `C_VideoOptions`, `GetCVar`, `GetInstanceInfo()`, `C_Map` | Captures `gxApi`, GPU adapter, resolution, `disableServerNagle`, `useIPv6`, combat state, group size, and zone |
| **Session Recording & Replay** | `SavedVariables: PerfScopeDB` | Persists 2s time-series samples (including frame jitter, GC churn, background-cap flags), timestamped incident events (freezes, stutters, ping spikes, stalls, GC sweeps, addon spikes), top stutter offenders, and interactive Session Replay graphs |

## Installation (WoW Retail & Forever)

```bash
# Retail
./scripts/link-addon.sh "/path/to/World of Warcraft/_retail_/Interface/AddOns"

# Forever
./scripts/link-addon.sh "/path/to/World of Warcraft/_forever_/Interface/AddOns"
```

## Slash Commands

Use `/perfscope` (or `/ps`), click **PerfScope** in the minimap Addon Compartment, or open **ESC → Options → AddOns → PerfScope**:

- `/perfscope dashboard | ui` — Open the 4-tab Diagnostics Dashboard (Health & Synced Timelines, Top Addons, Session Replay, Settings & API)
- `/perfscope health` — Print the 4-subsystem health scorecard and latest incident to chat
- `/perfscope compact` — Toggle compact single-line strip mode
- `/perfscope show | hide | toggle` — Show or hide the HUD
- `/perfscope lock | unlock` — Lock or unlock window dragging
- `/perfscope scale <0.6-2.0>` — Scale the HUD
- `/perfscope poll <0.1-10>` — Set sampling interval in seconds (default `1.0`)
- `/perfscope history <60-3600>` — Set Diagnostics live history sample count (default `300`)
- `/perfscope hidegraph <graph>` / `/perfscope showgraph <graph>` — Toggle `fps`, `ping`, `loss`, `frametime`, `bandwidth`, `cpu`, `memory` (or click the pills directly on the HUD)
- `/perfscope probe status | reset` — View passive network health stats or reset loss counters
- `/perfscope debug on | off | status | clear` — Toggle optional internal microsecond phase profiling (`PerfScopeDB.debugStats`)
- `/perfscope record start | stop | status | clear` — Manage SavedVariables session recording
- `/perfscope stats | top | api` — Print live snapshot, top CPU/memory addons, or live client API audit
- `/perfscope reset` — Reset HUD position & settings (keeps saved sessions)

## Recorded Data Location

Written by WoW on logout or `/reload`:
`.../World of Warcraft/<_retail_|_forever_>/WTF/Account/<ACCOUNT>/SavedVariables/PerfScope.lua`
