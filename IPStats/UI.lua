local addonName, ns = ...

local UI = {}
ns.ui = UI

local FRAME_WIDTH = 220
local PADDING_X = 8
local PADDING_Y = 7
local ROW_HEIGHT = 15
local GRAPH_HEIGHT = 24
local GRAPH_BARS = 40

local mainFrame = nil
local titleText = nil
local recBadge = nil
local rows = {}
local graphs = {}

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

local function lossColor(pct)
    if pct <= 0.1 then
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

local function createSparkline(parent, title)
    local container = CreateFrame("Frame", nil, parent)
    local width = FRAME_WIDTH - (PADDING_X * 2)
    container:SetSize(width, GRAPH_HEIGHT + 12)

    local header = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    header:SetPoint("TOPLEFT", container, "TOPLEFT", 0, 0)
    header:SetTextColor(0.62, 0.68, 0.76)
    header:SetText(title)
    container.header = header

    local bg = container:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("TOPLEFT", container, "TOPLEFT", 0, -12)
    bg:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", 0, 0)
    bg:SetColorTexture(0.05, 0.07, 0.10, 0.80)

    local barWidth = math.max(1, math.floor((width - 2) / GRAPH_BARS))
    container.bars = {}
    for i = 1, GRAPH_BARS do
        local bar = container:CreateTexture(nil, "ARTWORK")
        bar:SetPoint("BOTTOMLEFT", bg, "BOTTOMLEFT", 1 + (i - 1) * barWidth, 1)
        bar:SetSize(math.max(1, barWidth - 1), 1)
        bar:SetColorTexture(0.30, 0.90, 0.45, 0.85)
        bar:Hide()
        container.bars[i] = bar
    end

    return container
end

local function updateSparkline(graph, ring, minCap, colorFn)
    local count = ring.count
    local maxVal = minCap
    for i = 1, count do
        local v = ring:Get(i) or 0
        if v > maxVal then
            maxVal = v
        end
    end

    local offset = GRAPH_BARS - count
    for i = 1, GRAPH_BARS do
        local bar = graph.bars[i]
        local idx = i - offset
        if idx >= 1 and idx <= count then
            local v = ring:Get(idx) or 0
            local ratio = math.min(1, math.max(0.05, v / maxVal))
            local h = math.max(1, math.floor(ratio * (GRAPH_HEIGHT - 2)))
            local r, g, b = colorFn(v)
            bar:SetHeight(h)
            bar:SetColorTexture(r, g, b, 0.88)
            bar:Show()
        else
            bar:Hide()
        end
    end
end

local function populateTooltip()
    if not mainFrame or not ns.stats then
        return
    end
    ns.stats.RefreshAddonMemory()

    local cur = ns.stats.current
    local probe = ns.probe and ns.probe.GetState() or nil
    local session = ns.recorder and ns.recorder.GetActiveSession() or nil

    GameTooltip:SetOwner(mainFrame, "ANCHOR_RIGHT")
    GameTooltip:ClearLines()
    GameTooltip:AddDoubleLine("IPStats", "v" .. ns.version, 0.31, 0.76, 0.97, 0.7, 0.7, 0.7)

    local buildVer, buildNum, _, iface = GetBuildInfo()
    GameTooltip:AddDoubleLine(
        "Client",
        string.format("%s (%s) / %s", tostring(buildVer), tostring(buildNum), tostring(iface)),
        0.65, 0.65, 0.65, 0.85, 0.85, 0.85
    )

    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Performance", 1, 0.82, 0)
    GameTooltip:AddDoubleLine(
        "FPS / Frame Time",
        string.format("%.1f fps (%.1f ms, peak %.1f ms)", cur.fps, cur.frameMs, cur.maxFrameMs),
        0.8, 0.8, 0.8, 1, 1, 1
    )
    GameTooltip:AddDoubleLine(
        "Freezes / Stutters",
        string.format("%d freezes / %d stutters (last %.0f ms)", cur.freezeCount, cur.stutterCount, cur.lastFreezeMs),
        0.8, 0.8, 0.8, 1, 1, 1
    )
    GameTooltip:AddDoubleLine(
        "Addon Memory (IPStats)",
        string.format("%s (%s) | Lua %s", formatMemory(cur.addonMemKB), formatMemory(cur.selfMemKB), formatMemory(cur.luaMemKB)),
        0.8, 0.8, 0.8, 1, 1, 1
    )
    if cur.profilerEnabled and cur.overallCpuMs then
        GameTooltip:AddDoubleLine(
            "CPU Addons / App / Peak",
            string.format(
                "%.2f / %s / %s ms",
                cur.overallCpuMs,
                cur.appCpuMs and string.format("%.2f", cur.appCpuMs) or "?",
                cur.peakCpuMs and string.format("%.2f", cur.peakCpuMs) or "?"
            ),
            0.8, 0.8, 0.8, 1, 1, 1
        )
        if cur.cpuOver5Ms or cur.cpuOver10Ms then
            GameTooltip:AddDoubleLine(
                "Addon Spikes (>5ms / >10ms)",
                string.format("%s / %s", tostring(cur.cpuOver5Ms or 0), tostring(cur.cpuOver10Ms or 0)),
                0.8, 0.8, 0.8, 1, 1, 1
            )
        end
    end

    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Network", 1, 0.82, 0)
    GameTooltip:AddDoubleLine(
        "Home / World Latency",
        string.format("%d ms / %d ms (jitter %.1f ms)", cur.homePing, cur.worldPing, cur.worldJitter),
        0.8, 0.8, 0.8, 1, 1, 1
    )
    GameTooltip:AddDoubleLine(
        "Bandwidth In / Out",
        string.format("%.2f / %.2f KB/s", cur.bwIn, cur.bwOut),
        0.8, 0.8, 0.8, 1, 1, 1
    )
    GameTooltip:AddDoubleLine(
        "IP Protocol (Home / World)",
        string.format("%s / %s", cur.homeIpType, cur.worldIpType),
        0.8, 0.8, 0.8, 1, 1, 1
    )
    GameTooltip:AddDoubleLine(
        "Ping Spikes / BW Stalls",
        string.format("%d / %d", cur.pingSpikeCount, cur.bwStallTicks),
        0.8, 0.8, 0.8, 1, 1, 1
    )

    if cur.bwAvailable and cur.bwAvailable > 0 then
        GameTooltip:AddDoubleLine(
            "Available Streaming BW",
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

    if probe then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Loopback Packet-Loss Probe", 1, 0.82, 0)
        GameTooltip:AddDoubleLine(
            "Status / Loss (rolling)",
            string.format("%s | %.1f%% (%d/%d lost)", probe.status, probe.lossPct, probe.lost, probe.sent),
            0.8, 0.8, 0.8, 1, 1, 1
        )
        if probe.lastRttMs then
            GameTooltip:AddDoubleLine(
                "Probe RTT / Avg / Jitter",
                string.format("%.0f / %.0f / %.1f ms", probe.lastRttMs, probe.avgRttMs or 0, probe.jitterMs or 0),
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

    GameTooltip:AddLine(" ")
    local dragHint = (ns.db and ns.db.locked) and "Window locked (/ipstats unlock)" or "Drag to move • /ipstats for commands"
    GameTooltip:AddLine(dragHint, 0.55, 0.65, 0.75)
    GameTooltip:Show()
end

function UI.ApplyLayout()
    if not mainFrame or not ns.db then
        return
    end

    mainFrame:SetScale(ns.db.scale or 1.0)
    if mainFrame.SetBackdropColor then
        mainFrame:SetBackdropColor(0.06, 0.08, 0.12, ns.db.bgAlpha or 0.72)
    end

    local yOffset = -(PADDING_Y + 16)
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

    local graphOrder = { "fps", "ping" }
    for _, key in ipairs(graphOrder) do
        local g = graphs[key]
        if g then
            if ns.db.graphs[key] then
                yOffset = yOffset - 4
                g:ClearAllPoints()
                g:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", PADDING_X, yOffset)
                g:Show()
                yOffset = yOffset - (GRAPH_HEIGHT + 12)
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
        recBadge:SetText("|cffff5252● REC|r")
    else
        recBadge:SetText("|cff778899IDLE|r")
    end

    -- FPS
    if rows.fps:IsShown() then
        local r, g, b = fpsColor(cur.fps)
        rows.fps.value:SetText(string.format("%.0f  (%.1f ms)", cur.fps, cur.maxFrameMs > 0 and cur.maxFrameMs or cur.frameMs))
        rows.fps.value:SetTextColor(r, g, b)
    end

    -- Ping
    if rows.ping:IsShown() then
        local r, g, b = pingColor(cur.worldPing)
        rows.ping.value:SetText(string.format("%d / %d ms (±%.0f)", cur.homePing, cur.worldPing, cur.worldJitter))
        rows.ping.value:SetTextColor(r, g, b)
    end

    -- Packet loss (loopback probe)
    if rows.packetloss:IsShown() then
        local probe = ns.probe and ns.probe.GetState() or nil
        if not probe or probe.status == "disabled" then
            rows.packetloss.value:SetText("off")
            rows.packetloss.value:SetTextColor(0.6, 0.6, 0.6)
        elseif probe.status == "lockdown" then
            rows.packetloss.value:SetText("locked (combat)")
            rows.packetloss.value:SetTextColor(0.85, 0.75, 0.40)
        elseif probe.status == "throttled" then
            rows.packetloss.value:SetText("throttled")
            rows.packetloss.value:SetTextColor(0.85, 0.75, 0.40)
        elseif probe.status == "unavailable" then
            rows.packetloss.value:SetText("n/a")
            rows.packetloss.value:SetTextColor(0.6, 0.6, 0.6)
        elseif probe.sent == 0 then
            rows.packetloss.value:SetText("probing...")
            rows.packetloss.value:SetTextColor(0.7, 0.75, 0.85)
        else
            local r, g, b = lossColor(probe.lossPct)
            local rttStr = probe.lastRttMs and string.format(" (%dms)", math.floor(probe.lastRttMs + 0.5)) or ""
            rows.packetloss.value:SetText(string.format("%.1f%%%s", probe.lossPct, rttStr))
            rows.packetloss.value:SetTextColor(r, g, b)
        end
    end

    -- Bandwidth + IP type
    if rows.bandwidth:IsShown() then
        local ipTag = cur.worldIpType ~= "?" and (" " .. cur.worldIpType) or ""
        rows.bandwidth.value:SetText(string.format("%.1f↓ %.1f↑%s", cur.bwIn, cur.bwOut, ipTag))
        rows.bandwidth.value:SetTextColor(0.75, 0.88, 1.0)
    end

    -- Freezes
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

    -- CPU (C_AddOnProfiler)
    if rows.cpu:IsShown() then
        if cur.profilerEnabled and cur.overallCpuMs then
            local appPart = cur.appCpuMs and string.format(" / %.1f", cur.appCpuMs) or ""
            rows.cpu.value:SetText(string.format("%.2f%s ms", cur.overallCpuMs, appPart))
            if cur.overallCpuMs >= 8.0 then
                rows.cpu.value:SetTextColor(1.00, 0.32, 0.32)
            elseif cur.overallCpuMs >= 3.0 then
                rows.cpu.value:SetTextColor(1.00, 0.82, 0.25)
            else
                rows.cpu.value:SetTextColor(0.30, 0.90, 0.45)
            end
        else
            rows.cpu.value:SetText("n/a")
            rows.cpu.value:SetTextColor(0.6, 0.6, 0.6)
        end
    end

    -- Live sparklines
    if graphs.fps:IsShown() then
        updateSparkline(graphs.fps, ns.stats.history.fps, 60, fpsColor)
    end
    if graphs.ping:IsShown() then
        updateSparkline(graphs.ping, ns.stats.history.worldPing, 100, pingColor)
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
        mainFrame:SetBackdropColor(0.06, 0.08, 0.12, 0.72)
        mainFrame:SetBackdropBorderColor(0.24, 0.32, 0.44, 0.90)
    end

    titleText = mainFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    titleText:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", PADDING_X, -PADDING_Y)
    titleText:SetTextColor(0.31, 0.76, 0.97)
    titleText:SetText("IPStats")

    recBadge = mainFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    recBadge:SetPoint("TOPRIGHT", mainFrame, "TOPRIGHT", -PADDING_X, -PADDING_Y)
    recBadge:SetText("|cff778899IDLE|r")

    rows.fps = createRow(mainFrame, "FPS")
    rows.ping = createRow(mainFrame, "Ping H/W")
    rows.packetloss = createRow(mainFrame, "Loss")
    rows.bandwidth = createRow(mainFrame, "BW KB/s")
    rows.freezes = createRow(mainFrame, "Freezes")
    rows.memory = createRow(mainFrame, "Memory")
    rows.cpu = createRow(mainFrame, "CPU")

    graphs.fps = createSparkline(mainFrame, "FPS History")
    graphs.ping = createSparkline(mainFrame, "World Ping History")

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
