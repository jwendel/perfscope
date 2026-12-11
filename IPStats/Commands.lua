local addonName, ns = ...

local VALID_METRICS = {
    fps = true,
    ping = true,
    packetloss = true,
    bandwidth = true,
    freezes = true,
    memory = true,
    cpu = true,
}

local VALID_GRAPHS = {
    fps = true,
    ping = true,
}

local function printHelp()
    ns.Print("v" .. ns.version .. " commands:")
    ns.Print("  /ipstats show | hide | toggle  - Show or hide the HUD window")
    ns.Print("  /ipstats lock | unlock         - Lock or unlock dragging")
    ns.Print("  /ipstats scale <0.6-2.0>       - Resize the HUD window")
    ns.Print("  /ipstats hide <metric>         - Hide metric (fps, ping, packetloss, bandwidth, freezes, memory, cpu)")
    ns.Print("  /ipstats showmetric <metric>   - Show a hidden metric")
    ns.Print("  /ipstats hidegraph <fps|ping>  - Hide a live graph")
    ns.Print("  /ipstats showgraph <fps|ping>  - Show a live graph")
    ns.Print("  /ipstats probe on|off|reset    - Control loopback packet-loss probe")
    ns.Print("  /ipstats record start|stop|status|clear - Control session recording")
    ns.Print("  /ipstats stats                 - Print current metrics snapshot")
    ns.Print("  /ipstats reset                 - Reset HUD position & settings (keeps recorded sessions)")
end

local function printSnapshot()
    local cur = ns.stats and ns.stats.current
    if not cur then
        return
    end
    local probe = ns.probe and ns.probe.GetState() or nil
    local lossText = probe and string.format("%.1f%% (%d/%d lost, %s)", probe.lossPct, probe.lost, probe.sent, probe.status) or "n/a"
    ns.Print(string.format(
        "FPS: %.1f (%.1f ms) | Ping H/W: %d/%d ms (±%.1f) | BW: %.1f↓ %.1f↑ KB/s [%s] | Loss: %s | Freezes: %d",
        cur.fps,
        cur.maxFrameMs > 0 and cur.maxFrameMs or cur.frameMs,
        cur.homePing,
        cur.worldPing,
        cur.worldJitter,
        cur.bwIn,
        cur.bwOut,
        cur.worldIpType,
        lossText,
        cur.freezeCount
    ))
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
        if VALID_METRICS[arg] then
            ns.db.metrics[arg] = false
            ns.ui.ApplyLayout()
            ns.Print("Hidden metric: " .. arg)
        else
            ns.Print("Unknown metric '" .. arg .. "'. Valid: fps, ping, packetloss, bandwidth, freezes, memory, cpu")
        end
    elseif cmd == "showmetric" then
        if VALID_METRICS[arg] then
            ns.db.metrics[arg] = true
            ns.ui.ApplyLayout()
            ns.ui.Refresh(ns.stats.current)
            ns.Print("Showing metric: " .. arg)
        else
            ns.Print("Unknown metric '" .. arg .. "'. Valid: fps, ping, packetloss, bandwidth, freezes, memory, cpu")
        end
    elseif cmd == "hidegraph" then
        if VALID_GRAPHS[arg] then
            ns.db.graphs[arg] = false
            ns.ui.ApplyLayout()
            ns.Print("Hidden graph: " .. arg)
        else
            ns.Print("Unknown graph '" .. arg .. "'. Valid: fps, ping")
        end
    elseif cmd == "showgraph" then
        if VALID_GRAPHS[arg] then
            ns.db.graphs[arg] = true
            ns.ui.ApplyLayout()
            ns.ui.Refresh(ns.stats.current)
            ns.Print("Showing graph: " .. arg)
        else
            ns.Print("Unknown graph '" .. arg .. "'. Valid: fps, ping")
        end
    elseif cmd == "toggle" then
        ns.db.visible = not ns.db.visible
        ns.ui.ApplyLayout()
        ns.ui.Refresh(ns.stats.current)
    elseif cmd == "lock" then
        ns.db.locked = true
        ns.Print("Window locked.")
    elseif cmd == "unlock" then
        ns.db.locked = false
        ns.Print("Window unlocked. Drag the window to reposition.")
    elseif cmd == "scale" then
        local num = tonumber(arg)
        if num and num >= 0.6 and num <= 2.0 then
            ns.db.scale = num
            ns.ui.ApplyLayout()
            ns.Print(string.format("Scale set to %.2f.", num))
        else
            ns.Print("Usage: /ipstats scale <0.6 - 2.0>")
        end
    elseif cmd == "probe" then
        if arg == "on" then
            ns.db.probe.enabled = true
            ns.probe.Start()
            ns.Print("Loopback packet-loss probe enabled.")
        elseif arg == "off" then
            ns.db.probe.enabled = false
            ns.probe.Stop()
            ns.Print("Loopback packet-loss probe disabled.")
        elseif arg == "reset" then
            ns.probe.Reset()
            ns.Print("Loopback probe counters reset.")
        else
            ns.Print("Usage: /ipstats probe on | off | reset")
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
            ns.Print("Usage: /ipstats record start | stop | status | clear")
        end
    elseif cmd == "stats" then
        printSnapshot()
    elseif cmd == "reset" then
        ns.ResetConfig()
        ns.stats.ResetCounters()
        ns.Print("Configuration and live counters reset.")
    else
        ns.Print("Unknown command '" .. cmd .. "'. Type /ipstats help.")
    end
end

SLASH_IPSTATS1 = "/ipstats"
SLASH_IPSTATS2 = "/ips"
SlashCmdList["IPSTATS"] = handleSlashCommand
