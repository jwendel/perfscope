local addonName, ns = ...

local VALID_GRAPHS = {
    fps = true,
    ping = true,
    loss = true,
    frametime = true,
    bandwidth = true,
    cpu = true,
    memory = true,
}

local function printHelp()
    ns.Print("v" .. ns.version .. " commands:")
    ns.Print("  /perfscope dashboard | ui              - Open the 4-tab Diagnostics Dashboard")
    ns.Print("  /perfscope health                      - Print 4-subsystem health verdict & recent incidents")
    ns.Print("  /perfscope compact                     - Toggle compact single-line strip mode")
    ns.Print("  /perfscope show | hide | toggle        - Show or hide the HUD window")
    ns.Print("  /perfscope lock | unlock               - Lock or unlock dragging")
    ns.Print("  /perfscope scale <0.6-2.0>             - Resize the HUD window")
    ns.Print("  /perfscope poll <0.1-10>               - Set sampling interval in seconds (default 1.0)")
    ns.Print("  /perfscope history <60-3600>           - Set Diagnostics live history sample count (default 300)")
    ns.Print("  /perfscope hidegraph <graph>           - Hide graph (fps, ping, loss, frametime, bandwidth, cpu, memory)")
    ns.Print("  /perfscope showgraph <graph>           - Show a graph")
    ns.Print("  /perfscope probe status | reset        - View or reset passive network loss/health stats")
    ns.Print("  /perfscope debug on|off|status|clear   - Toggle internal microsecond profiling log")
    ns.Print("  /perfscope record start|stop|status|clear - Control session recording")
    ns.Print("  /perfscope stats | top | api           - Print live snapshot, top addons, or API audit")
    ns.Print("  /perfscope reset                       - Reset HUD position & settings (keeps saved sessions)")
end

local function printSnapshot()
    local cur = ns.stats and ns.stats.current
    if not cur then
        return
    end
    local probe = ns.probe and ns.probe.GetState() or nil
    local lossText = probe and string.format("%.1f%% (%s)", probe.lossPct, probe.health) or "0.0%"
    ns.Print(string.format(
        "FPS: %.1f (1%%L %.1f, pk %.1fms, ±%.1fms) | Ping H/W: %d/%d ms (±%.1f) | BW: %.1f/%.1f KB/s [%s] | Loss: %s | CPU: %s/%s ms | Lua: %.1fMB (+%.0f KB/s, %d GC) | Frz: %d",
        cur.fps,
        cur.fps1Low,
        cur.maxFrameMs > 0 and cur.maxFrameMs or cur.frameMs,
        cur.frameJitterMs or 0,
        cur.homePing,
        cur.worldPing,
        cur.worldJitter,
        cur.bwIn,
        cur.bwOut,
        cur.worldIpType,
        lossText,
        cur.overallCpuMs and string.format("%.2f", cur.overallCpuMs) or "n/a",
        cur.appCpuMs and string.format("%.1f", cur.appCpuMs) or "n/a",
        (cur.luaMemKB or 0) / 1024,
        cur.gcRateKBs or 0,
        cur.gcSweepCount or 0,
        cur.freezeCount
    ))
end

local function printTopAddons()
    ns.stats.RefreshAddonBreakdown(true)
    local cur = ns.stats.current
    ns.Print("Top Addons by CPU (recent / session / peak / >10ms):")
    if cur.topCpuAddons and #cur.topCpuAddons > 0 then
        for i = 1, math.min(5, #cur.topCpuAddons) do
            local item = cur.topCpuAddons[i]
            ns.Print(string.format(
                "  %d. %s: %.3f ms (sess %.3f, pk %s, >10ms: %d)",
                i, item.name, item.ms or 0, item.sessionMs or 0,
                item.peakMs and string.format("%.1f", item.peakMs) or "?",
                item.over10 or 0
            ))
        end
    else
        ns.Print("  (C_AddOnProfiler unavailable or no CPU data yet)")
    end
    ns.Print("Top Addons by Memory:")
    if cur.topMemAddons and #cur.topMemAddons > 0 then
        for i = 1, math.min(5, #cur.topMemAddons) do
            local item = cur.topMemAddons[i]
            ns.Print(string.format("  %d. %s: %.1f MB", i, item.name, item.kb / 1024))
        end
    end
end

local function printApiAudit()
    local audit = ns.stats.RunApiAudit()
    local profList = {}
    for k in pairs(audit.addOnProfilerMetrics or {}) do
        table.insert(profList, k)
    end
    table.sort(profList)
    ns.Print(string.format(
        "API Audit: GetNetStats() returns %d vals | GetNetIpTypes=%s | Profiler=%s (%d metrics)",
        audit.getNetStatsCount or 0,
        tostring(audit.hasGetNetIpTypes),
        tostring(audit.addOnProfilerEnabled),
        #profList
    ))
    if #profList > 0 then
        ns.Print("  Profiler metrics: " .. table.concat(profList, ", "))
    end
    ns.Print("  Full audit saved to PerfScopeDB.apiAudit.")
end

local function printHealthReport()
    if not (ns.stats and ns.stats.GetHealthReport) then
        return
    end
    local r = ns.stats.GetHealthReport()
    ns.Print("System Health Report:")
    for _, key in ipairs({ "rendering", "network", "addons", "memory" }) do
        local info = r[key]
        if info then
            ns.Print(string.format("  [%s] %s: %s — %s", info.badge, info.title, info.primary, info.secondary))
        end
    end
    local inc = ns.stats.incidents or {}
    if #inc > 0 then
        local last = inc[#inc]
        ns.Print(string.format("  Latest incident (+%ds): [%s] %s (%d total)", last.offsetSec or 0, tostring(last.kind), tostring(last.message), #inc))
    end
end

local function printDebugStatus()
    local on = ns.db and ns.db.debug
    ns.Print("Debug timing: " .. (on and "ON" or "OFF"))
    local ds = ns.db and ns.db.debugStats
    if not ds or not ds.phases then
        ns.Print("  No debug samples collected yet. Run /perfscope debug on.")
        return
    end
    local cb = ds.chartBars or {}
    local totalBars = (cb.updated or 0) + (cb.skipped or 0)
    if totalBars > 0 then
        ns.Print(string.format("  Chart bar cache hit: %.1f%% (%d skipped, %d updated)", ((cb.skipped or 0) / totalBars) * 100, cb.skipped or 0, cb.updated or 0))
    end
    local names = {}
    for k in pairs(ds.phases) do
        table.insert(names, k)
    end
    table.sort(names)
    for _, name in ipairs(names) do
        local p = ds.phases[name]
        if p and p.count > 0 then
            local allocStr = p.allocKbSum > 0 and string.format(" | avg %.1f KB", p.allocKbSum / p.count) or ""
            ns.Print(string.format("  %s: n=%d avg %.3fms max %.3fms (>1ms: %d)%s", name, p.count, p.sumMs / p.count, p.maxMs, p.over1Ms, allocStr))
        end
    end
    ns.Print(string.format("  Recorded >1ms spikes: %d (saved in PerfScopeDB.debugStats)", ds.spikes and #ds.spikes or 0))
end

local function handleSlashCommand(msg)
    if not ns.db then
        return
    end

    local cmd, arg = string.match(msg or "", "^%s*(%S+)%s*(.-)%s*$")
    cmd = cmd and string.lower(cmd) or "help"
    arg = arg and string.lower(arg) or ""

    if cmd == "help" or cmd == "?" then
        printHelp()
    elseif cmd == "dashboard" or cmd == "dash" or cmd == "ui" or cmd == "config" or cmd == "options" then
        if ns.dashboard then
            ns.dashboard.Toggle()
        end
    elseif cmd == "compact" then
        ns.db.compact = not ns.db.compact
        ns.db.visible = true
        ns.ui.ApplyLayout()
        ns.ui.Refresh(ns.stats.current)
        ns.Print(ns.db.compact and "Switched to compact strip mode." or "Expanded to full HUD mode.")
    elseif cmd == "show" then
        ns.db.visible = true
        ns.ui.ApplyLayout()
        ns.ui.Refresh(ns.stats.current)
        ns.Print("Window shown.")
    elseif cmd == "hide" and arg == "" then
        ns.db.visible = false
        ns.ui.ApplyLayout()
        ns.Print("Window hidden.")
    elseif cmd == "hide" and arg ~= "" then
        if VALID_GRAPHS[arg] then
            ns.db.graphs[arg] = false
            ns.ui.ApplyLayout()
            ns.Print("Hidden graph: " .. arg)
        else
            ns.Print("Use /perfscope hide (to hide the HUD) or /perfscope hidegraph <fps|ping|loss|frametime|bandwidth|cpu|memory>.")
        end
    elseif cmd == "showmetric" then
        ns.Print("HUD displays all 4 KPI cards. Toggle graphs with /perfscope showgraph or /perfscope hidegraph.")
    elseif cmd == "hidegraph" then
        if VALID_GRAPHS[arg] then
            ns.db.graphs[arg] = false
            ns.ui.ApplyLayout()
            ns.Print("Hidden graph: " .. arg)
        else
            ns.Print("Unknown graph '" .. arg .. "'. Valid: fps, ping, loss, frametime, bandwidth, cpu, memory")
        end
    elseif cmd == "showgraph" then
        if VALID_GRAPHS[arg] then
            ns.db.graphs[arg] = true
            ns.ui.ApplyLayout()
            ns.ui.Refresh(ns.stats.current)
            ns.Print("Showing graph: " .. arg)
        else
            ns.Print("Unknown graph '" .. arg .. "'. Valid: fps, ping, loss, frametime, bandwidth, cpu, memory")
        end
    elseif cmd == "toggle" then
        ns.db.visible = not ns.db.visible
        ns.ui.ApplyLayout()
        ns.ui.Refresh(ns.stats.current)
    elseif cmd == "lock" then
        ns.db.locked = true
        ns.ui.ApplyLayout()
        ns.Print("Window locked.")
    elseif cmd == "unlock" then
        ns.db.locked = false
        ns.ui.ApplyLayout()
        ns.Print("Window unlocked. Drag the window to reposition.")
    elseif cmd == "scale" then
        local num = tonumber(arg)
        if num and num >= 0.6 and num <= 2.0 then
            ns.db.scale = num
            ns.ui.ApplyLayout()
            ns.Print(string.format("Scale set to %.2f.", num))
        else
            ns.Print("Usage: /perfscope scale <0.6 - 2.0>")
        end
    elseif cmd == "poll" then
        local num = tonumber(arg)
        if num and num >= 0.1 and num <= 10.0 then
            ns.db.sampleInterval = num
            ns.ui.ApplyLayout()
            ns.ui.Refresh(ns.stats.current)
            if ns.dashboard and ns.dashboard.Refresh then ns.dashboard.Refresh() end
            ns.Print(string.format("Poll interval set to %.2fs.", num))
        else
            ns.Print("Usage: /perfscope poll <0.1 - 10.0> (seconds)")
        end
    elseif cmd == "history" then
        local num = tonumber(arg)
        if num and num >= 60 and num <= 3600 then
            ns.stats.SetLongHistorySize(num)
            if ns.dashboard and ns.dashboard.Refresh then ns.dashboard.Refresh() end
            ns.Print(string.format("Live Diagnostics history set to %d samples.", math.floor(num)))
        else
            ns.Print("Usage: /perfscope history <60 - 3600> (samples)")
        end
    elseif cmd == "probe" then
        if arg == "reset" then
            ns.probe.Reset()
            ns.ui.Refresh(ns.stats.current)
            ns.Print("Network loss/health counters reset.")
        elseif arg == "status" or arg == "" then
            local p = ns.probe.GetState()
            ns.Print(string.format(
                "Net Health (%s): %.1f%% [%s] over %d samples (stalls=%d, spikes=%d, divergence=%d)",
                p.source, p.lossPct, p.health, p.windowSamples, p.stallTicks, p.spikeTicks, p.divergenceTicks
            ))
        else
            ns.Print("Usage: /perfscope probe status | reset")
        end
    elseif cmd == "debug" then
        if arg == "on" then
            if not ns.db.debug then
                ns.DebugClear()
            end
            ns.db.debug = true
            ns.Print("Internal debug timing enabled (fresh log started in PerfScopeDB.debugStats).")
        elseif arg == "off" then
            ns.db.debug = false
            ns.Print("Internal debug timing disabled.")
        elseif arg == "clear" then
            ns.DebugClear()
            ns.Print("Cleared PerfScopeDB.debugStats.")
        elseif arg == "status" or arg == "" then
            printDebugStatus()
        else
            ns.Print("Usage: /perfscope debug on | off | status | clear")
        end
    elseif cmd == "record" then
        if arg == "start" then
            ns.recorder.StartSession()
            ns.ui.Refresh(ns.stats.current)
            ns.Print("Started a new recording session.")
        elseif arg == "stop" then
            ns.recorder.StopSession()
            ns.ui.Refresh(ns.stats.current)
            ns.Print("Stopped recording session.")
        elseif arg == "clear" then
            ns.recorder.ClearSessions()
            ns.Print("Cleared all saved sessions.")
        elseif arg == "status" or arg == "" then
            local session = ns.recorder.GetActiveSession()
            local total = ns.db.sessions and #ns.db.sessions or 0
            if session then
                ns.Print(string.format(
                    "Recording ON: %d samples, %d events in current session (%d total saved sessions).",
                    #session.samples, #session.events, total
                ))
            else
                ns.Print(string.format("Recording OFF (%d total saved sessions).", total))
            end
        else
            ns.Print("Usage: /perfscope record start | stop | status | clear")
        end
    elseif cmd == "stats" then
        printSnapshot()
    elseif cmd == "health" then
        printHealthReport()
    elseif cmd == "top" then
        printTopAddons()
    elseif cmd == "api" then
        printApiAudit()
    elseif cmd == "reset" then
        ns.stats.ResetCounters()
        ns.probe.Reset()
        ns.ResetConfig()
        ns.Print("Configuration and live counters reset.")
    else
        ns.Print("Unknown command '" .. cmd .. "'. Type /perfscope help.")
    end
end

SLASH_PERFSCOPE1 = "/perfscope"
SLASH_PERFSCOPE2 = "/ps"
SlashCmdList["PERFSCOPE"] = handleSlashCommand
