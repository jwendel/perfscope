local addonName, ns = ...

local UI = {}
ns.ui = UI

local FRAME_WIDTH = 256
local PADDING_X = 8
local PADDING_Y = 7
local ROW_HEIGHT = 15
local AXIS_WIDTH = 28
local GRAPH_HEIGHT = 28
local GRAPH_HEADER_H = 13
local GRAPH_BARS = 42

local mainFrame = nil
local titleText = nil
local recDot = nil
local recText = nil
local rows = {}
local graphs = {}

-- Snap graph Y-axis ceilings to clean, human-readable scale steps.
local SCALE_STEPS = {
    fps       = { 60, 120, 144, 165, 240, 360, 500 },
    ping      = { 50, 100, 150, 200, 300, 500, 1000, 2000 },
    frametime = { 16, 33, 50, 100, 250, 500, 1000 },
    bandwidth = { 10, 25, 50, 100, 250, 500, 1000 },
    cpu       = { 5, 10, 20, 40, 80, 160 },
    memory    = { 50, 100, 200, 300, 500, 750, 1000, 2000 },
}

local function snapCeiling(maxObserved, steps)
    for i = 1, #steps do
        if maxObserved <= steps[i] then
            return steps[i]
        end
    end
    local top = steps[#steps] or 100
    return math.ceil(maxObserved / top) * top
end

local function formatAxisTick(val)
    if val >= 1000 then
        return string.format("%.1fk", val / 1000)
    elseif val == math.floor(val) then
        return string.format("%d", val)
    end
    return string.format("%.1f", val)
end

local function fpsColor(fps)
    if fps >= 60 then
        return 0.30, 0.90, 0.45
    elseif fps >= 30 then
        return 1.00, 0.82, 0.25
    else
        return 1.00, 0.32, 0.32
    end
end

local function pingColor(ms)
    if ms <= 60 then
        return 0.30, 0.90, 0.45
    elseif ms <= 140 then
        return 1.00, 0.82, 0.25
    else
        return 1.00, 0.32, 0.32
    end
end

local function frameTimeColor(ms)
    if ms <= 18 then
        return 0.30, 0.90, 0.45
    elseif ms <= 40 then
        return 1.00, 0.82, 0.25
    else
        return 1.00, 0.32, 0.32
    end
end

local function bwColor(kbps)
    if kbps <= 0.01 then
        return 0.65, 0.70, 0.78
    elseif kbps <= 50 then
        return 0.35, 0.78, 0.98
    else
        return 0.55, 0.88, 1.00
    end
end

local function cpuColor(ms)
    if ms < 3.0 then
        return 0.30, 0.90, 0.45
    elseif ms < 8.0 then
        return 1.00, 0.82, 0.25
    else
        return 1.00, 0.32, 0.32
    end
end

local function memColor(mb)
    if mb < 250 then
        return 0.58, 0.78, 0.98
    elseif mb < 500 then
        return 1.00, 0.82, 0.25
    else
        return 1.00, 0.32, 0.32
    end
end

local function lossColor(pct)
    if pct < 1.0 then
        return 0.30, 0.90, 0.45
    elseif pct < 5.0 then
        return 1.00, 0.82, 0.25
    else
        return 1.00, 0.32, 0.32
    end
end

local function freezeColor(count)
    if count == 0 then
        return 0.30, 0.90, 0.45
    elseif count <= 3 then
        return 1.00, 0.82, 0.25
    else
        return 1.00, 0.32, 0.32
    end
end

local function formatMemory(kb)
    if not kb or kb <= 0 then
        return "0 KB"
    end
    if kb >= 1024 then
        return string.format("%.1f MB", kb / 1024)
    end
    return string.format("%.0f KB", kb)
end

local function createRow(parent, label)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(FRAME_WIDTH - (PADDING_X * 2), ROW_HEIGHT)

    local lbl = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lbl:SetPoint("LEFT", row, "LEFT", 0, 0)
    lbl:SetTextColor(0.70, 0.76, 0.84)
    lbl:SetText(label)

    local val = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    val:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    val:SetJustifyH("RIGHT")
    val:SetText("--")

    row.label = lbl
    row.value = val
    return row
end

local function setTinyFont(fs)
    local fontPath = fs:GetFont()
    if fontPath then
        fs:SetFont(fontPath, 9, "")
    end
end

local function createScaledGraph(parent, title, dualLayer)
    local totalW = FRAME_WIDTH - (PADDING_X * 2)
    local container = CreateFrame("Frame", nil, parent)
    container:SetSize(totalW, GRAPH_HEADER_H + GRAPH_HEIGHT + 2)

    local header = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    header:SetPoint("TOPLEFT", container, "TOPLEFT", 0, 0)
    header:SetTextColor(0.68, 0.74, 0.82)
    header:SetText(title)
    container.header = header

    local summary = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    summary:SetPoint("TOPRIGHT", container, "TOPRIGHT", 0, 0)
    summary:SetJustifyH("RIGHT")
    summary:SetTextColor(0.55, 0.65, 0.76)
    summary:SetText("--")
    setTinyFont(summary)
    container.summary = summary

    -- Plot area sits to the right of the Y-axis scale gutter.
    local plotW = totalW - AXIS_WIDTH - 2
    local plot = CreateFrame("Frame", nil, container)
    plot:SetPoint("TOPLEFT", container, "TOPLEFT", AXIS_WIDTH + 2, -GRAPH_HEADER_H)
    plot:SetSize(plotW, GRAPH_HEIGHT)

    local border = plot:CreateTexture(nil, "BACKGROUND")
    border:SetAllPoints(plot)
    border:SetColorTexture(0.20, 0.26, 0.36, 0.70)

    local bg = plot:CreateTexture(nil, "BORDER")
    bg:SetPoint("TOPLEFT", plot, "TOPLEFT", 1, -1)
    bg:SetPoint("BOTTOMRIGHT", plot, "BOTTOMRIGHT", -1, 1)
    bg:SetColorTexture(0.04, 0.06, 0.09, 0.90)

    -- Subtle 50% horizontal reference line
    local midLine = plot:CreateTexture(nil, "ARTWORK")
    midLine:SetPoint("LEFT", bg, "LEFT", 0, 0)
    midLine:SetPoint("RIGHT", bg, "RIGHT", 0, 0)
    midLine:SetHeight(1)
    midLine:SetColorTexture(0.45, 0.55, 0.68, 0.22)

    -- Y-axis tick labels (max, mid, 0) right-aligned in the left gutter
    local maxLbl = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    maxLbl:SetPoint("TOPRIGHT", plot, "TOPLEFT", -3, 1)
    maxLbl:SetJustifyH("RIGHT")
    maxLbl:SetTextColor(0.52, 0.60, 0.70)
    setTinyFont(maxLbl)
    maxLbl:SetText("--")

    local midLbl = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    midLbl:SetPoint("RIGHT", plot, "LEFT", -3, 0)
    midLbl:SetJustifyH("RIGHT")
    midLbl:SetTextColor(0.42, 0.49, 0.58)
    setTinyFont(midLbl)
    midLbl:SetText("--")

    local minLbl = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    minLbl:SetPoint("BOTTOMRIGHT", plot, "BOTTOMLEFT", -3, -1)
    minLbl:SetJustifyH("RIGHT")
    minLbl:SetTextColor(0.42, 0.49, 0.58)
    setTinyFont(minLbl)
    minLbl:SetText("0")

    container.maxLbl = maxLbl
    container.midLbl = midLbl
    container.minLbl = minLbl
    container.plot = plot

    local innerW = plotW - 2
    local pitch = math.max(1, math.floor(innerW / GRAPH_BARS))
    local barW = math.max(1, pitch - 1)
    local leftPad = math.floor((innerW - (pitch * GRAPH_BARS)) / 2)

    container.bgBars = dualLayer and {} or nil
    container.bars = {}

    for i = 1, GRAPH_BARS do
        local xPos = 1 + leftPad + (i - 1) * pitch
        if dualLayer then
            local bgBar = plot:CreateTexture(nil, "ARTWORK", nil, 0)
            bgBar:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", xPos, 1)
            bgBar:SetSize(barW, 1)
            bgBar:SetColorTexture(0.28, 0.44, 0.66, 0.55)
            bgBar:Hide()
            container.bgBars[i] = bgBar
        end

        local bar = plot:CreateTexture(nil, "ARTWORK", nil, 1)
        bar:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", xPos, 1)
        bar:SetSize(barW, 1)
        bar:SetColorTexture(0.30, 0.90, 0.45, 0.90)
        bar:Hide()
        container.bars[i] = bar
    end

    return container
end

local function updateScaledGraph(graph, ring, steps, colorFn, summaryFmt, bgRing)
    local count = ring.count
    local observedMax = 0
    local observedMin = nil
    local latest = 0

    for i = 1, count do
        local v = ring:Get(i) or 0
        if v > observedMax then observedMax = v end
        if observedMin == nil or v < observedMin then observedMin = v end
        if i == count then latest = v end
    end

    if bgRing then
        for i = 1, bgRing.count do
            local bv = bgRing:Get(i) or 0
            if bv > observedMax then observedMax = bv end
        end
    end

    local ceiling = snapCeiling(observedMax, steps)
    graph.maxLbl:SetText(formatAxisTick(ceiling))
    graph.midLbl:SetText(formatAxisTick(ceiling / 2))

    if count > 0 and summaryFmt then
        graph.summary:SetText(summaryFmt(observedMin or 0, latest, observedMax))
    else
        graph.summary:SetText("--")
    end

    local maxBarH = GRAPH_HEIGHT - 2
    local offset = GRAPH_BARS - count
    for i = 1, GRAPH_BARS do
        local bar = graph.bars[i]
        local bgBar = graph.bgBars and graph.bgBars[i] or nil
        local idx = i - offset

        if idx >= 1 and idx <= count then
            local v = ring:Get(idx) or 0
            local ratio = math.min(1, math.max(0.04, v / ceiling))
            local h = math.max(1, math.floor(ratio * maxBarH + 0.5))
            local r, g, b = colorFn(v)
            bar:SetHeight(h)
            bar:SetColorTexture(r, g, b, 0.90)
            bar:Show()

            if bgBar and bgRing and idx <= bgRing.count then
                local bv = bgRing:Get(idx) or 0
                local bRatio = math.min(1, math.max(0.04, bv / ceiling))
                local bh = math.max(1, math.floor(bRatio * maxBarH + 0.5))
                bgBar:SetHeight(bh)
                bgBar:Show()
            elseif bgBar then
                bgBar:Hide()
            end
        else
            bar:Hide()
            if bgBar then
                bgBar:Hide()
            end
        end
    end
end

local function populateTooltip()
    if not mainFrame or not ns.stats then
        return
    end
    ns.stats.RefreshAddonBreakdown()

    local cur = ns.stats.current
    local env = ns.stats.environment or {}
    local probe = ns.probe and ns.probe.GetState() or nil
    local session = ns.recorder and ns.recorder.GetActiveSession() or nil

    GameTooltip:SetOwner(mainFrame, "ANCHOR_RIGHT")
    GameTooltip:ClearLines()
    GameTooltip:AddDoubleLine("IPStats", "v" .. ns.version, 0.31, 0.76, 0.97, 0.7, 0.7, 0.7)

    if env.clientVersion then
        GameTooltip:AddDoubleLine(
            "Client / API",
            string.format("%s (%s) / %s", tostring(env.clientVersion), tostring(env.buildNumber), tostring(env.interfaceVersion)),
            0.65, 0.65, 0.65, 0.85, 0.85, 0.85
        )
    end
    if env.gxApi or env.physicalRes then
        GameTooltip:AddDoubleLine(
            "Display / GPU",
            string.format("%s | %s | %s", tostring(env.physicalRes or "?"), tostring(env.gxApi or "?"), tostring(env.gxAdapter or "default")),
            0.65, 0.65, 0.65, 0.85, 0.85, 0.85
        )
    end

    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Performance", 1, 0.82, 0)
    GameTooltip:AddDoubleLine(
        "FPS / 1% Low",
        string.format("%.1f fps / %.1f fps", cur.fps, cur.fps1Low),
        0.8, 0.8, 0.8, 1, 1, 1
    )
    GameTooltip:AddDoubleLine(
        "Frame Time (avg / p99 / pk)",
        string.format("%.1f / %.1f / %.1f ms", cur.avgFrameMs, cur.p99FrameMs, cur.maxFrameMs),
        0.8, 0.8, 0.8, 1, 1, 1
    )
    GameTooltip:AddDoubleLine(
        "Freezes / Stutters",
        string.format("%d / %d (last %.0f ms)", cur.freezeCount, cur.stutterCount, cur.lastFreezeMs),
        0.8, 0.8, 0.8, 1, 1, 1
    )
    GameTooltip:AddDoubleLine(
        "Memory (Addons / IPStats / Lua)",
        string.format("%s / %s / %s", formatMemory(cur.addonMemKB), formatMemory(cur.selfMemKB), formatMemory(cur.luaMemKB)),
        0.8, 0.8, 0.8, 1, 1, 1
    )

    if cur.profilerEnabled and cur.overallCpuMs then
        GameTooltip:AddDoubleLine(
            "CPU Recent (Addons / App)",
            string.format("%.2f / %s ms", cur.overallCpuMs, cur.appCpuMs and string.format("%.2f", cur.appCpuMs) or "?"),
            0.8, 0.8, 0.8, 1, 1, 1
        )
        GameTooltip:AddDoubleLine(
            "CPU Session / Peak (Addons)",
            string.format(
                "%s / %s ms (IPStats %.3f ms)",
                cur.sessionCpuMs and string.format("%.2f", cur.sessionCpuMs) or "?",
                cur.peakCpuMs and string.format("%.2f", cur.peakCpuMs) or "?",
                cur.selfCpuMs or 0
            ),
            0.8, 0.8, 0.8, 1, 1, 1
        )

        local po = cur.profilerOverall or {}
        if po.CountTimeOver5Ms or po.CountTimeOver10Ms or po.CountTimeOver50Ms then
            GameTooltip:AddDoubleLine(
                "Addon Hitch Frames (>5/10/50ms)",
                string.format(
                    "%d / %d / %d",
                    po.CountTimeOver5Ms or 0,
                    po.CountTimeOver10Ms or 0,
                    po.CountTimeOver50Ms or 0
                ),
                0.8, 0.8, 0.8, 1, 1, 1
            )
        end
    end

    if cur.topCpuAddons and #cur.topCpuAddons > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Top Addons (CPU / Memory)", 1, 0.82, 0)
        for i = 1, math.min(3, #cur.topCpuAddons) do
            local item = cur.topCpuAddons[i]
            GameTooltip:AddDoubleLine(
                "  CPU: " .. item.name,
                string.format("%.2f ms (pk %s)", item.ms, item.peakMs and string.format("%.1f", item.peakMs) or "?"),
                0.75, 0.82, 0.90, 1, 1, 1
            )
        end
    end
    if cur.topMemAddons and #cur.topMemAddons > 0 then
        for i = 1, math.min(3, #cur.topMemAddons) do
            local item = cur.topMemAddons[i]
            GameTooltip:AddDoubleLine(
                "  Mem: " .. item.name,
                formatMemory(item.kb),
                0.75, 0.82, 0.90, 0.9, 0.9, 0.9
            )
        end
    end

    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Network", 1, 0.82, 0)
    GameTooltip:AddDoubleLine(
        "Home / World Ping",
        string.format("%d ms / %d ms (base %.0f ms)", cur.homePing, cur.worldPing, cur.worldBaseline or cur.worldPing),
        0.8, 0.8, 0.8, 1, 1, 1
    )
    GameTooltip:AddDoubleLine(
        "Jitter (Home / World)",
        string.format("%.1f / %.1f ms | spikes %d", cur.homeJitter, cur.worldJitter, cur.pingSpikeCount),
        0.8, 0.8, 0.8, 1, 1, 1
    )
    GameTooltip:AddDoubleLine(
        "Bandwidth (In / Out)",
        string.format("%.2f / %.2f KB/s", cur.bwIn, cur.bwOut),
        0.8, 0.8, 0.8, 1, 1, 1
    )
    GameTooltip:AddDoubleLine(
        "IP Protocol (Home / World)",
        string.format("%s / %s (Nagle=%s)", cur.homeIpType, cur.worldIpType, env.disableServerNagle == "1" and "Off" or "On"),
        0.8, 0.8, 0.8, 1, 1, 1
    )

    if probe then
        GameTooltip:AddDoubleLine(
            "Net Loss (" .. probe.source .. ")",
            string.format(
                "%.1f%% [%s] (stalls %d, spikes %d, div %d)",
                probe.lossPct, probe.health, probe.stallTicks, probe.spikeTicks, probe.divergenceTicks
            ),
            0.8, 0.8, 0.8, 1, 1, 1
        )
    end

    if cur.bwAvailable and cur.bwAvailable > 0 then
        GameTooltip:AddDoubleLine(
            "Streaming BW Available",
            string.format("%.2f MB/s", cur.bwAvailable),
            0.8, 0.8, 0.8, 1, 1, 1
        )
    end
    if cur.downloadedPct then
        local pct = cur.downloadedPct <= 1.0 and (cur.downloadedPct * 100) or cur.downloadedPct
        if pct < 99.9 then
            GameTooltip:AddDoubleLine(
                "Background Download",
                string.format("%.1f%% (%s)", pct, cur.bgLoading and "active" or "idle"),
                0.8, 0.8, 0.8, 1, 1, 1
            )
        end
    end

    GameTooltip:AddLine(" ")
    local totalSessions = ns.db and ns.db.sessions and #ns.db.sessions or 0
    if session then
        GameTooltip:AddDoubleLine(
            "Recording",
            string.format("ON (%d samples, %d events | %d saved)", #session.samples, #session.events, totalSessions),
            0.30, 0.90, 0.45, 0.85, 0.85, 0.85
        )
    else
        GameTooltip:AddDoubleLine(
            "Recording",
            string.format("OFF (%d saved sessions)", totalSessions),
            0.70, 0.70, 0.70, 0.85, 0.85, 0.85
        )
    end

    local dragHint = (ns.db and ns.db.locked) and "Window locked (/ipstats unlock)" or "Drag to move | /ipstats help"
    GameTooltip:AddLine(dragHint, 0.55, 0.65, 0.75)
    GameTooltip:Show()
end

function UI.ApplyLayout()
    if not mainFrame or not ns.db then
        return
    end

    mainFrame:SetScale(ns.db.scale or 1.0)
    if mainFrame.SetBackdropColor then
        mainFrame:SetBackdropColor(0.05, 0.07, 0.11, ns.db.bgAlpha or 0.78)
    end

    local yOffset = -(PADDING_Y + 17)
    local rowOrder = { "fps", "ping", "packetloss", "bandwidth", "freezes", "memory", "cpu" }

    for _, key in ipairs(rowOrder) do
        local row = rows[key]
        if row then
            if ns.db.metrics[key] then
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", PADDING_X, yOffset)
                row:Show()
                yOffset = yOffset - ROW_HEIGHT
            else
                row:Hide()
            end
        end
    end

    local graphOrder = { "fps", "ping", "frametime", "bandwidth", "cpu", "memory" }
    for _, key in ipairs(graphOrder) do
        local g = graphs[key]
        if g then
            if ns.db.graphs[key] then
                yOffset = yOffset - 5
                g:ClearAllPoints()
                g:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", PADDING_X, yOffset)
                g:Show()
                yOffset = yOffset - (GRAPH_HEADER_H + GRAPH_HEIGHT + 2)
            else
                g:Hide()
            end
        end
    end

    local totalHeight = math.abs(yOffset) + PADDING_Y
    mainFrame:SetSize(FRAME_WIDTH, math.max(36, totalHeight))

    if ns.db.visible then
        mainFrame:Show()
    else
        mainFrame:Hide()
    end
end

function UI.ApplyPosition()
    if not mainFrame or not ns.db or not ns.db.position then
        return
    end
    local pos = ns.db.position
    mainFrame:ClearAllPoints()
    mainFrame:SetPoint(pos.point or "TOPLEFT", UIParent, pos.relativePoint or "TOPLEFT", pos.x or 24, pos.y or -120)
end

function UI.Refresh(cur)
    if not mainFrame or not mainFrame:IsShown() or not cur then
        return
    end

    if ns.recorder and ns.recorder.IsRecording() then
        recDot:SetColorTexture(1.0, 0.30, 0.30, 1.0)
        recText:SetText("REC")
        recText:SetTextColor(1.0, 0.38, 0.38)
    else
        recDot:SetColorTexture(0.45, 0.50, 0.58, 0.90)
        recText:SetText("IDLE")
        recText:SetTextColor(0.55, 0.60, 0.68)
    end

    -- FPS + 1% Low
    if rows.fps:IsShown() then
        local r, g, b = fpsColor(cur.fps)
        rows.fps.value:SetText(string.format("%.0f  (1%%L %.0f)", cur.fps, cur.fps1Low))
        rows.fps.value:SetTextColor(r, g, b)
    end

    -- Ping H/W + Jitter
    if rows.ping:IsShown() then
        local r, g, b = pingColor(cur.worldPing)
        rows.ping.value:SetText(string.format("%d / %d ms (±%.0f)", cur.homePing, cur.worldPing, cur.worldJitter))
        rows.ping.value:SetTextColor(r, g, b)
    end

    -- Net Loss / Health
    if rows.packetloss:IsShown() then
        local probe = ns.probe and ns.probe.GetState() or nil
        if probe then
            local r, g, b = lossColor(probe.lossPct)
            local tag = probe.source == "native" and "" or (" (" .. probe.health .. ")")
            rows.packetloss.value:SetText(string.format("%.1f%%%s", probe.lossPct, tag))
            rows.packetloss.value:SetTextColor(r, g, b)
        else
            rows.packetloss.value:SetText("0.0%")
            rows.packetloss.value:SetTextColor(0.30, 0.90, 0.45)
        end
    end

    -- Bandwidth + IP protocol in label (pure ASCII, zero missing glyphs)
    if rows.bandwidth:IsShown() then
        local ipTag = cur.worldIpType ~= "?" and (" (" .. cur.worldIpType .. ")") or ""
        rows.bandwidth.label:SetText("BW" .. ipTag)
        rows.bandwidth.value:SetText(string.format("%.1f in / %.1f out", cur.bwIn, cur.bwOut))
        rows.bandwidth.value:SetTextColor(0.75, 0.88, 1.0)
    end

    -- Freezes & Stutters
    if rows.freezes:IsShown() then
        local r, g, b = freezeColor(cur.freezeCount)
        rows.freezes.value:SetText(string.format("%d  (stut %d)", cur.freezeCount, cur.stutterCount))
        rows.freezes.value:SetTextColor(r, g, b)
    end

    -- Memory
    if rows.memory:IsShown() then
        local memKB = cur.addonMemKB > 0 and cur.addonMemKB or cur.luaMemKB
        rows.memory.value:SetText(formatMemory(memKB))
        rows.memory.value:SetTextColor(0.82, 0.86, 0.92)
    end

    -- CPU (Addons / App)
    if rows.cpu:IsShown() then
        if cur.profilerEnabled and cur.overallCpuMs then
            local appPart = cur.appCpuMs and string.format(" / %.1f", cur.appCpuMs) or ""
            rows.cpu.value:SetText(string.format("%.2f%s ms", cur.overallCpuMs, appPart))
            local r, g, b = cpuColor(cur.overallCpuMs)
            rows.cpu.value:SetTextColor(r, g, b)
        else
            rows.cpu.value:SetText("n/a")
            rows.cpu.value:SetTextColor(0.6, 0.6, 0.6)
        end
    end

    -- Scaled live graphs
    if graphs.fps:IsShown() then
        updateScaledGraph(graphs.fps, ns.stats.history.fps, SCALE_STEPS.fps, fpsColor, function(lo, nowVal, hi)
            return string.format("min %.0f  now %.0f  max %.0f", lo, nowVal, hi)
        end)
    end
    if graphs.ping:IsShown() then
        updateScaledGraph(graphs.ping, ns.stats.history.worldPing, SCALE_STEPS.ping, pingColor, function(lo, nowVal, hi)
            return string.format("min %.0f  now %.0f  max %.0f ms", lo, nowVal, hi)
        end)
    end
    if graphs.frametime:IsShown() then
        updateScaledGraph(graphs.frametime, ns.stats.history.frameMs, SCALE_STEPS.frametime, frameTimeColor, function(_, nowVal, hi)
            return string.format("now %.1f  pk %.1f ms", nowVal, hi)
        end)
    end
    if graphs.bandwidth:IsShown() then
        updateScaledGraph(graphs.bandwidth, ns.stats.history.bwIn, SCALE_STEPS.bandwidth, bwColor, function(_, nowVal, hi)
            return string.format("in %.1f  pk %.1f KB/s", nowVal, hi)
        end)
    end
    if graphs.cpu:IsShown() then
        updateScaledGraph(
            graphs.cpu,
            ns.stats.history.addonCpuMs,
            SCALE_STEPS.cpu,
            cpuColor,
            function(_, nowVal, hi)
                local appVal = cur.appCpuMs or 0
                return string.format("add %.2f  app %.1f  pk %.1f", nowVal, appVal, hi)
            end,
            ns.stats.history.appCpuMs
        )
    end
    if graphs.memory:IsShown() then
        updateScaledGraph(graphs.memory, ns.stats.history.memMB, SCALE_STEPS.memory, memColor, function(lo, nowVal, hi)
            return string.format("%.0f-%.0f (%.1f MB)", lo, hi, nowVal)
        end)
    end

    if GameTooltip:IsOwned(mainFrame) then
        populateTooltip()
    end
end

local function buildUI()
    if mainFrame then
        return
    end

    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    mainFrame = CreateFrame("Frame", "IPStatsFrame", UIParent, template)
    mainFrame:SetFrameStrata("MEDIUM")
    mainFrame:SetClampedToScreen(true)
    mainFrame:SetMovable(true)
    mainFrame:EnableMouse(true)
    mainFrame:RegisterForDrag("LeftButton")

    if mainFrame.SetBackdrop then
        mainFrame:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            tile = false,
            edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        mainFrame:SetBackdropColor(0.05, 0.07, 0.11, 0.78)
        mainFrame:SetBackdropBorderColor(0.24, 0.32, 0.44, 0.90)
    end

    titleText = mainFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    titleText:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", PADDING_X, -PADDING_Y)
    titleText:SetTextColor(0.31, 0.76, 0.97)
    titleText:SetText("IPStats")

    recText = mainFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    recText:SetPoint("TOPRIGHT", mainFrame, "TOPRIGHT", -PADDING_X, -PADDING_Y)
    recText:SetText("IDLE")
    recText:SetTextColor(0.55, 0.60, 0.68)

    recDot = mainFrame:CreateTexture(nil, "OVERLAY")
    recDot:SetSize(7, 7)
    recDot:SetPoint("RIGHT", recText, "LEFT", -4, 0)
    recDot:SetColorTexture(0.45, 0.50, 0.58, 0.90)

    rows.fps = createRow(mainFrame, "FPS")
    rows.ping = createRow(mainFrame, "Ping H/W")
    rows.packetloss = createRow(mainFrame, "Net Loss")
    rows.bandwidth = createRow(mainFrame, "BW KB/s")
    rows.freezes = createRow(mainFrame, "Freezes")
    rows.memory = createRow(mainFrame, "Memory")
    rows.cpu = createRow(mainFrame, "CPU Add/App")

    graphs.fps = createScaledGraph(mainFrame, "FPS", false)
    graphs.ping = createScaledGraph(mainFrame, "Ping", false)
    graphs.frametime = createScaledGraph(mainFrame, "Frame ms", false)
    graphs.bandwidth = createScaledGraph(mainFrame, "BW In", false)
    graphs.cpu = createScaledGraph(mainFrame, "CPU ms", true)
    graphs.memory = createScaledGraph(mainFrame, "Memory", false)

    mainFrame:SetScript("OnDragStart", function(self)
        if ns.db and not ns.db.locked then
            self:StartMoving()
        end
    end)

    mainFrame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relativePoint, x, y = self:GetPoint(1)
        if ns.db then
            ns.db.position = {
                point = point,
                relativePoint = relativePoint,
                x = math.floor(x + 0.5),
                y = math.floor(y + 0.5),
            }
        end
    end)

    mainFrame:SetScript("OnEnter", function()
        populateTooltip()
    end)

    mainFrame:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    UI.ApplyPosition()
    UI.ApplyLayout()
end

ns.RegisterCallback("ADDON_INITIALIZED", buildUI)
ns.RegisterCallback("STATS_UPDATED", UI.Refresh)
ns.RegisterCallback("CONFIG_RESET", function()
    UI.ApplyPosition()
    UI.ApplyLayout()
    UI.Refresh(ns.stats.current)
end)
