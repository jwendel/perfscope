local addonName, ns = ...

local Dashboard = {}
ns.dashboard = Dashboard

local WIN_W = 590
local WIN_H = 446
local PAD = 10
local HEADER_H = 28
local TAB_H = 24

local frame = nil
local activeTab = "overview"
local tabButtons = {}
local tabPanels = {}
local overviewCharts = {}
local envLines = {}
local cpuBars = {}
local memBars = {}
local cpuSortButtons = {}
local cpuSortMode = "recent" -- recent | session | peak | spikes
local sessionButtons = {}
local selectedSessionIdx = nil
local sessionDetailTitle, sessionSummaryText, sessionEventsText = nil, nil, nil
local settingsChecks = {}
local scaleValText, alphaValText, auditText, debugToggleBtn = nil, nil, nil, nil

local function formatDuration(sec)
    sec = math.max(0, math.floor(sec or 0))
    local h = math.floor(sec / 3600)
    local m = math.floor((sec % 3600) / 60)
    local s = sec % 60
    if h > 0 then
        return string.format("%dh %02dm", h, m)
    elseif m > 0 then
        return string.format("%dm %02ds", m, s)
    end
    return string.format("%ds", s)
end

local function createSectionCard(parent, width, height, title)
    local Kit = ns.uiKit
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local box = CreateFrame("Frame", nil, parent, template)
    box:SetSize(width, height)
    Kit.ApplyFlatBackdrop(box, Kit.COLORS.card, Kit.COLORS.cardBorder)

    if title then
        local hdr = box:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        hdr:SetPoint("TOPLEFT", box, "TOPLEFT", 8, -6)
        hdr:SetTextColor(Kit.COLORS.accent[1], Kit.COLORS.accent[2], Kit.COLORS.accent[3])
        Kit.SetFontSize(hdr, 10, "")
        hdr:SetText(title)
        box.title = hdr
    end
    return box
end

local function createDetailsBar(parent, width, barColor)
    local Kit = ns.uiKit
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(width, 20)

    local bg = row:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(row)
    bg:SetColorTexture(0.04, 0.055, 0.08, 0.90)

    local fill = row:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("TOPLEFT", row, "TOPLEFT", 1, -1)
    fill:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 1, 1)
    fill:SetWidth(2)
    fill:SetColorTexture(barColor[1], barColor[2], barColor[3], 0.42)
    row.fill = fill

    local edge = row:CreateTexture(nil, "ARTWORK", nil, 1)
    edge:SetPoint("TOPLEFT", fill, "TOPRIGHT", -2, 0)
    edge:SetPoint("BOTTOMLEFT", fill, "BOTTOMRIGHT", -2, 0)
    edge:SetWidth(2)
    edge:SetColorTexture(barColor[1], barColor[2], barColor[3], 0.95)
    row.edge = edge

    local left = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    left:SetPoint("LEFT", row, "LEFT", 6, 0)
    left:SetJustifyH("LEFT")
    left:SetWidth(width - 112)
    left:SetWordWrap(false)
    Kit.SetFontSize(left, 10, "")
    row.left = left

    local right = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    right:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    right:SetJustifyH("RIGHT")
    Kit.SetFontSize(right, 9.5, "")
    row.right = right

    row.maxW = width - 2
    return row
end

local function fmtOvFps(lo, nowVal, hi, _, cur)
    return string.format("min %.0f  now %.0f  max %.0f  (1%%L %.0f)", lo, nowVal, hi, cur.fps1Low)
end
local function fmtOvPing(_, nowVal, hi, _, cur)
    return string.format("H:%d  W:%d  max %.0f ms", cur.homePing, nowVal, hi)
end
local function fmtOvFrame(_, _, hi, _, cur)
    return string.format("avg %.1f  p99 %.1f  ±%.1f ms", cur.avgFrameMs, cur.p99FrameMs, cur.frameJitterMs or 0)
end
local function fmtOvCpu(_, nowVal, fgHi, _, cur)
    return string.format("|cff42e080add|r %.2f (pk %.2f)  |cff6bb8ffapp|r %.1f ms", nowVal, fgHi, cur.appCpuMs or 0)
end

local leftSpecBuf = {}
local rightSpecBuf = {}

local function refreshOverview()
    local Kit = ns.uiKit
    local cur = ns.stats.current
    if not (ns.stats.environment and ns.stats.environment.realm) then
        ns.stats.CaptureEnvironment()
    end
    local env = ns.stats.environment or {}

    Kit.UpdateAreaChart(overviewCharts.fps, ns.stats.history.fps, Kit.SCALE_STEPS.fps, Kit.FpsColor, fmtOvFps, nil, cur)
    Kit.UpdateAreaChart(overviewCharts.ping, ns.stats.history.worldPing, Kit.SCALE_STEPS.ping, Kit.PingColor, fmtOvPing, nil, cur)
    Kit.UpdateAreaChart(overviewCharts.frametime, ns.stats.history.frameMs, Kit.SCALE_STEPS.frametime, Kit.FrameTimeColor, fmtOvFrame, nil, cur)
    Kit.UpdateAreaChart(overviewCharts.cpu, ns.stats.history.addonCpuMs, Kit.SCALE_STEPS.cpu, Kit.CpuColor, fmtOvCpu, ns.stats.history.appCpuMs, cur)

    local probe = ns.probe and ns.probe.GetState() or nil
    local realmDisplay = (env.realm and env.realm ~= "") and env.realm or nil
    local regionLine = realmDisplay
        and string.format("|cff8fa2b8Region / Realm:|r %s / %s", tostring(env.region or "?"), realmDisplay)
        or string.format("|cff8fa2b8Region:|r %s", tostring(env.region or "?"))

    local rsNum = tonumber(env.renderScale)
    local scaleStr = rsNum and string.format("%d%%", math.floor(rsNum * 100 + 0.5)) or "100%"
    local vsyncStr = env.vsync == "1" and "On" or (env.vsync == "0" and "Off" or "?")
    local zoneStr = (cur.instanceType and cur.instanceType ~= "" and cur.instanceType ~= "none")
        and string.format("%s (%s)", tostring(cur.zone or "?"), tostring(cur.instanceType))
        or tostring(cur.zone or "?")
    local groupStr = (cur.groupSize or 1) > 1 and ("Group " .. cur.groupSize) or "Solo"
    local combatStr = cur.inCombat and "|cffff6b6bIn Combat|r" or "Idle"

    leftSpecBuf[1] = string.format("|cff8fa2b8Client:|r %s (%s)  |cff8fa2b8IF:|r %s", tostring(env.clientVersion or "?"), tostring(env.buildNumber or "?"), tostring(env.interfaceVersion or "?"))
    leftSpecBuf[2] = regionLine
    leftSpecBuf[3] = string.format("|cff8fa2b8Graphics:|r %s  |  %s  |  Scale %s", tostring(env.gxApi or "?"), tostring(env.physicalRes or "?"), scaleStr)
    leftSpecBuf[4] = string.format("|cff8fa2b8GPU:|r %s", tostring(env.gxAdapter or "System Default"))
    leftSpecBuf[5] = string.format("|cff8fa2b8Caps:|r maxFPS=%s  bg=%s  VSync=%s", tostring(env.maxFPS or "0"), tostring(env.maxFPSBk or "0"), vsyncStr)
    leftSpecBuf[6] = string.format("|cff8fa2b8Frame Pacing:|r avg %.1f  p99 %.1f  ±%.1f ms", cur.avgFrameMs, cur.p99FrameMs, cur.frameJitterMs or 0)

    rightSpecBuf[1] = string.format("|cff8fa2b8Zone:|r %s", zoneStr)
    rightSpecBuf[2] = string.format("|cff8fa2b8Context:|r %s  |  %s  |  AddOns %s/%s", combatStr, groupStr, tostring(env.loadedAddOns or "?"), tostring(env.totalAddOns or "?"))
    rightSpecBuf[3] = string.format("|cff8fa2b8Network:|r %s/%s  |  Nagle=%s  |  SQW=%s", cur.homeIpType, cur.worldIpType, env.disableServerNagle == "1" and "Off" or (env.disableServerNagle == "0" and "On" or "?"), tostring(env.spellQueueWindow or "?"))
    rightSpecBuf[4] = string.format("|cff8fa2b8Bandwidth:|r %.2f in / %.2f out KB/s", cur.bwIn, cur.bwOut)
    rightSpecBuf[5] = string.format("|cff8fa2b8Net Health:|r %.1f%% [%s]  |  Frz %d  Stut %d  Spk %d", probe and probe.lossPct or 0, probe and probe.health or "Good", cur.freezeCount, cur.stutterCount, cur.pingSpikeCount)
    rightSpecBuf[6] = string.format("|cff8fa2b8UI Lua Mem:|r %s  (+%.0f KB/s  |  %d GC)", Kit.FormatMemory(cur.luaMemKB), cur.gcRateKBs or 0, cur.gcSweepCount or 0)

    envLines.left:SetText(table.concat(leftSpecBuf, "\n"))
    envLines.right:SetText(table.concat(rightSpecBuf, "\n"))
end

local cpuSortScratch = {}

local function cpuSortVal(item, mode)
    if mode == "session" then
        return item.sessionMs or 0
    elseif mode == "peak" then
        return item.peakMs or 0
    elseif mode == "spikes" then
        return (item.over10 or 0) + (item.over50 or 0) * 0.001
    end
    return item.ms or 0
end

local function refreshAddons()
    local Kit = ns.uiKit
    local cur = ns.stats.current

    for key, btn in pairs(cpuSortButtons) do
        btn:SetActive(key == cpuSortMode)
    end

    local sourceList = (cur.cpuAddonsAll and #cur.cpuAddonsAll > 0) and cur.cpuAddonsAll or (cur.topCpuAddons or {})
    local n = #sourceList
    for i = 1, n do
        cpuSortScratch[i] = sourceList[i]
    end
    for i = n + 1, #cpuSortScratch do
        cpuSortScratch[i] = nil
    end

    local mode = cpuSortMode
    table.sort(cpuSortScratch, function(a, b)
        local va = cpuSortVal(a, mode)
        local vb = cpuSortVal(b, mode)
        if va ~= vb then
            return va > vb
        end
        return (a.ms or 0) > (b.ms or 0)
    end)

    local maxVal = (cpuSortScratch[1] and cpuSortVal(cpuSortScratch[1], mode)) or 1
    if maxVal <= 0 then maxVal = 1 end

    for i = 1, 10 do
        local row = cpuBars[i]
        local item = cpuSortScratch[i]
        if item then
            local val = cpuSortVal(item, mode)
            local ratio = val > 0 and math.min(1, math.max(0.03, val / maxVal)) or 0.03
            row.fill:SetWidth(math.max(2, math.floor(ratio * row.maxW)))
            row.item = item

            local col = Kit.COLORS.good
            if mode == "spikes" then
                if (item.over50 or 0) > 0 then
                    col = Kit.COLORS.bad
                elseif (item.over10 or 0) > 0 then
                    col = Kit.COLORS.warn
                end
            elseif mode == "peak" then
                col = (item.peakMs or 0) >= 50 and Kit.COLORS.bad or ((item.peakMs or 0) >= 15 and Kit.COLORS.warn or Kit.COLORS.good)
            end
            row.fill:SetColorTexture(col[1], col[2], col[3], 0.42)
            row.edge:SetColorTexture(col[1], col[2], col[3], 0.95)

            row.left:SetText(string.format("%d. %s", i, item.name))
            if mode == "session" then
                row.right:SetText(string.format("%.3f ms (enc %.2f)", item.sessionMs or 0, item.encounterMs or 0))
            elseif mode == "peak" then
                row.right:SetText(string.format("%.1f ms (avg %.3f)", item.peakMs or 0, item.sessionMs or item.ms or 0))
            elseif mode == "spikes" then
                local o10 = item.over10 or 0
                local o50 = item.over50 or 0
                if o50 > 0 then
                    row.right:SetText(string.format("%dx >10ms (%d >50)", o10, o50))
                else
                    row.right:SetText(string.format("%dx >10ms", o10))
                end
            else
                row.right:SetText(string.format("%.2f ms (pk %s)", item.ms or 0, item.peakMs and string.format("%.1f", item.peakMs) or "-"))
            end
            row:Show()
        else
            row.item = nil
            row:Hide()
        end
    end

    local topMem = cur.topMemAddons or {}
    local maxMem = (topMem[1] and topMem[1].kb) or 1
    if maxMem <= 0 then maxMem = 1 end

    for i = 1, 10 do
        local row = memBars[i]
        local item = topMem[i]
        if item then
            local ratio = math.min(1, math.max(0.03, item.kb / maxMem))
            row.fill:SetWidth(math.max(2, math.floor(ratio * row.maxW)))
            row.left:SetText(string.format("%d. %s", i, item.name))
            row.right:SetText(Kit.FormatMemory(item.kb))
            row:Show()
        else
            row:Hide()
        end
    end
end

local function refreshSessionDetail()
    local Kit = ns.uiKit
    local sessions = (ns.db and ns.db.sessions) or {}
    local sess = selectedSessionIdx and sessions[selectedSessionIdx] or nil
    if not sess then
        sessionDetailTitle:SetText("No session selected")
        sessionSummaryText:SetText("Start playing with recording enabled to capture session stats.")
        sessionEventsText:SetText("")
        return
    end

    local active = ns.recorder and ns.recorder.GetActiveSession()
    local isLive = (sess == active)
    local dur = (sess.endedAt or sess.startedAt or 0) - (sess.startedAt or 0)
    local ts = sess.startedAt and date("%Y-%m-%d %H:%M", sess.startedAt) or "?"
    sessionDetailTitle:SetText(string.format(
        "%s%s - %s (%s)  [%s]",
        isLive and "|cff42e080[LIVE]|r " or "",
        tostring(sess.character or "?"),
        tostring(sess.startZone or "?"),
        formatDuration(dur),
        ts
    ))

    local s = sess.summary or {}
    local n = math.max(1, s.sampleCount or 0)
    local wn = math.max(1, s.worldPingCount or n)
    local avgFps = (s.fpsSum or 0) / n
    local avgWorld = (s.worldPingSum or 0) / wn
    local avgHome = (s.homePingSum or 0) / n

    local lines = {
        string.format("|cff8fa2b8FPS (min / avg / max):|r  %s / %.1f / %s   |cff8fa2b81%%L min:|r %s", tostring(s.fpsMin or "-"), avgFps, tostring(s.fpsMax or "-"), tostring(s.fps1LowMin or "-")),
        string.format("|cff8fa2b8Frame Peak / Jitter / Frz / Stut:|r  %s ms  /  ±%s ms  /  %d  /  %d", tostring(s.frameMsMax or 0), tostring(s.frameJitterMaxMs or 0), s.freezeCount or 0, s.stutterCount or 0),
        string.format("|cff8fa2b8World Ping (min / avg / max):|r  %s / %.0f / %s ms  (Home avg %.0f)", tostring(s.worldPingMin or "-"), avgWorld, tostring(s.worldPingMax or "-"), avgHome),
        string.format("|cff8fa2b8Max Jitter / Ping Spikes / Max Loss:|r  %s ms  /  %d  /  %s%%", tostring(s.jitterMax or 0), s.pingSpikeCount or 0, tostring(s.lossMaxPct or 0)),
        string.format("|cff8fa2b8Max BW In / Out:|r  %s / %s KB/s   |cff8fa2b8Stalls:|r %d", tostring(s.bwInMax or 0), tostring(s.bwOutMax or 0), s.bwStallTicks or 0),
        string.format("|cff8fa2b8Peak CPU Add / App:|r  %s / %s ms   |cff8fa2b8Peak Lua:|r %s (+%s KB/s, %d GC)", tostring(s.addonCpuMaxMs or 0), tostring(s.appCpuMaxMs or 0), Kit.FormatMemory(s.memMaxKB or 0), tostring(s.gcRateMaxKBs or 0), s.gcSweepCount or 0),
        string.format("|cff8fa2b8Samples / Events:|r  %d samples, %d anomaly events", sess.samples and #sess.samples or 0, sess.events and #sess.events or 0),
    }
    sessionSummaryText:SetText(table.concat(lines, "\n"))

    local evs = sess.events or {}
    if #evs == 0 then
        sessionEventsText:SetText("|cff6c7a8cNo freezes, ping spikes, or zone transitions recorded in this session.|r")
    else
        local evLines = {}
        local startIdx = math.max(1, #evs - 9)
        for i = #evs, startIdx, -1 do
            local ev = evs[i]
            local detailStr = ""
            if type(ev.detail) == "table" then
                if ev.detail.ms then detailStr = string.format("%.0f ms", ev.detail.ms)
                elseif ev.detail.worldPing then detailStr = string.format("%d ms (from %d)", ev.detail.worldPing, ev.detail.prevPing or 0)
                elseif ev.detail.zone then detailStr = tostring(ev.detail.zone) end
            end
            table.insert(evLines, string.format("|cff6b7d94[+%s]|r |cff4fc3f7%s|r  %s", formatDuration(ev.t), tostring(ev.kind), detailStr))
        end
        sessionEventsText:SetText(table.concat(evLines, "\n"))
    end
end

local function refreshSessions()
    local sessions = (ns.db and ns.db.sessions) or {}
    local active = ns.recorder and ns.recorder.GetActiveSession()
    local count = #sessions

    if not selectedSessionIdx or not sessions[selectedSessionIdx] then
        selectedSessionIdx = count > 0 and count or nil
    end

    for slot = 1, 11 do
        local btn = sessionButtons[slot]
        local idx = count - (slot - 1)
        local sess = idx >= 1 and sessions[idx] or nil
        if sess then
            local dur = (sess.endedAt or sess.startedAt or 0) - (sess.startedAt or 0)
            local ts = sess.startedAt and date("%m/%d %H:%M", sess.startedAt) or "?"
            local liveTag = (sess == active) and "|cff42e080*|r " or ""
            btn.label:SetText(string.format("%s%s  %s (%s)", liveTag, ts, tostring(sess.startZone or "?"):sub(1, 13), formatDuration(dur)))
            btn.sessionIdx = idx
            btn:SetActive(idx == selectedSessionIdx)
            btn:Show()
        else
            btn:Hide()
        end
    end

    refreshSessionDetail()
end

local function refreshSettingsAndAudit()
    if not ns.db then return end
    for _, item in ipairs(settingsChecks) do
        item.btn:SetActive(item.getter())
        item.btn.label:SetText(item.getter() and "ON" or "OFF")
    end
    scaleValText:SetText(string.format("%.2fx", ns.db.scale or 1.0))
    alphaValText:SetText(string.format("%d%%", math.floor((ns.db.bgAlpha or 0.84) * 100 + 0.5)))

    local audit = (ns.stats and ns.stats.apiAudit) or (ns.db and ns.db.apiAudit) or {}
    local metrics = {}
    for k in pairs(audit.addOnProfilerMetrics or {}) do
        table.insert(metrics, k)
    end
    table.sort(metrics)

    if debugToggleBtn then
        debugToggleBtn:SetActive(ns.db.debug)
        debugToggleBtn.label:SetText(ns.db.debug and "Debug Timing: ON" or "Debug Timing: OFF")
    end

    local lines = {
        string.format("|cff8fa2b8GetNetStats() returns:|r %s values", tostring(audit.getNetStatsCount or "?")),
        string.format("|cff8fa2b8GetNetIpTypes():|r %s", tostring(audit.hasGetNetIpTypes)),
        string.format("|cff8fa2b8Streaming APIs:|r AvailBW=%s  DlPct=%s  BgLoad=%s", tostring(audit.hasGetAvailableBandwidth), tostring(audit.hasGetDownloadedPercentage), tostring(audit.hasGetBackgroundLoadingStatus)),
        string.format("|cff8fa2b8C_AddOnProfiler:|r present=%s  enabled=%s", tostring(audit.hasAddOnProfiler), tostring(audit.addOnProfilerEnabled)),
        string.format("|cff8fa2b8Profiler Metrics (%d):|r", #metrics),
        #metrics > 0 and table.concat(metrics, ", ") or "(none)",
    }

    local ds = ns.db.debugStats
    if ns.db.debug and ds and ds.phases then
        table.insert(lines, "")
        table.insert(lines, "|cff4fc3f7Self-Diagnostics (Saved to PerfScopeDB.debugStats):|r")
        local cb = ds.chartBars or {}
        local totalBars = (cb.updated or 0) + (cb.skipped or 0)
        if totalBars > 0 then
            table.insert(lines, string.format("|cff8fa2b8Bar Cache Hit:|r %.1f%% (%d skipped / %d updated)", ((cb.skipped or 0) / totalBars) * 100, cb.skipped or 0, cb.updated or 0))
        end
        local phaseNames = { "takeSample", "uiRefresh", "updateAreaChart", "dashboardRefresh" }
        for _, name in ipairs(phaseNames) do
            local p = ds.phases[name]
            if p and p.count > 0 then
                table.insert(lines, string.format("|cff8fa2b8%s:|r avg %.3f ms  max %.3f ms  (>1ms: %d)", name, p.sumMs / p.count, p.maxMs, p.over1Ms))
            end
        end
    end

    auditText:SetText(table.concat(lines, "\n"))
end

local function selectTab(name)
    activeTab = name
    for key, btn in pairs(tabButtons) do
        btn:SetActive(key == name)
    end
    for key, panel in pairs(tabPanels) do
        if key == name then
            panel:Show()
        else
            panel:Hide()
        end
    end
    if name == "addons" and ns.stats then
        ns.stats.RefreshAddonCpu()
        ns.stats.RefreshAddonMemory(false)
    end
    Dashboard.Refresh()
end

function Dashboard.Refresh()
    if not frame or not frame:IsShown() then
        return
    end
    local dbg = ns.db and ns.db.debug
    local t0 = dbg and ns.DebugNowMs() or nil
    if activeTab == "overview" then
        refreshOverview()
    elseif activeTab == "addons" then
        refreshAddons()
    elseif activeTab == "sessions" then
        refreshSessions()
    elseif activeTab == "settings" then
        refreshSettingsAndAudit()
    end
    if dbg then
        ns.DebugRecord("dashboardRefresh", ns.DebugNowMs() - t0)
    end
end

local function buildDashboard()
    if frame then
        return
    end
    local Kit = ns.uiKit
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil

    frame = CreateFrame("Frame", "PerfScopeDashboardFrame", UIParent, template)
    frame:SetSize(WIN_W, WIN_H)
    frame:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    frame:SetFrameStrata("DIALOG")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    if frame.SetDontSavePosition then
        frame:SetDontSavePosition(true)
    end
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    Kit.ApplyFlatBackdrop(frame, Kit.COLORS.bg, Kit.COLORS.border, 0.94)
    frame:Hide()

    if UISpecialFrames then
        table.insert(UISpecialFrames, "PerfScopeDashboardFrame")
    end

    -- Header bar
    local hdr = CreateFrame("Frame", nil, frame)
    hdr:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
    hdr:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -1, -1)
    hdr:SetHeight(HEADER_H)
    local hBg = hdr:CreateTexture(nil, "BACKGROUND")
    hBg:SetAllPoints(hdr)
    hBg:SetColorTexture(unpack(Kit.COLORS.header))
    local hLine = hdr:CreateTexture(nil, "ARTWORK")
    hLine:SetPoint("BOTTOMLEFT", hdr, "BOTTOMLEFT", 0, 0)
    hLine:SetPoint("BOTTOMRIGHT", hdr, "BOTTOMRIGHT", 0, 0)
    hLine:SetHeight(1)
    hLine:SetColorTexture(unpack(Kit.COLORS.hairline))

    local brandIcon = hdr:CreateTexture(nil, "ARTWORK")
    brandIcon:SetPoint("LEFT", hdr, "LEFT", 8, 0)
    brandIcon:SetSize(18, 18)
    brandIcon:SetTexture(ns.iconPath)

    local title = hdr:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("LEFT", brandIcon, "RIGHT", 7, 0)
    title:SetTextColor(Kit.COLORS.text[1], Kit.COLORS.text[2], Kit.COLORS.text[3])
    title:SetText("PerfScope Analytics Dashboard")

    local ver = hdr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ver:SetPoint("LEFT", title, "RIGHT", 8, 0)
    ver:SetTextColor(Kit.COLORS.muted[1], Kit.COLORS.muted[2], Kit.COLORS.muted[3])
    ver:SetText("v" .. ns.version)

    local close = Kit.CreateButton(hdr, 22, 18, "X", function() frame:Hide() end, "Close Dashboard")
    close:SetPoint("RIGHT", hdr, "RIGHT", -6, 0)

    -- Tab bar
    local tabs = {
        { key = "overview", label = "Overview" },
        { key = "addons",   label = "Top Addons" },
        { key = "sessions", label = "Sessions" },
        { key = "settings", label = "Settings & API" },
    }
    local innerW = WIN_W - (PAD * 2)
    local tabW = math.floor((innerW - (6 * (#tabs - 1))) / #tabs)
    for i, t in ipairs(tabs) do
        local key = t.key
        local btn = Kit.CreateButton(frame, tabW, TAB_H, t.label, function() selectTab(key) end)
        btn:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD + (i - 1) * (tabW + 6), -(HEADER_H + 8))
        tabButtons[key] = btn

        local panel = CreateFrame("Frame", nil, frame)
        panel:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -(HEADER_H + TAB_H + 16))
        panel:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -PAD, PAD)
        panel:Hide()
        tabPanels[key] = panel
    end

    -- ------------------------------------------------------------------------
    -- TAB 1: OVERVIEW
    -- ------------------------------------------------------------------------
    do
        local p = tabPanels.overview
        local chartW = math.floor((innerW - 10) / 2)
        local chartH = 88

        overviewCharts.fps = Kit.CreateAreaChart(p, chartW, chartH, "FPS (60s)", 60, false)
        overviewCharts.fps:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)

        overviewCharts.ping = Kit.CreateAreaChart(p, chartW, chartH, "World Ping (ms)", 60, false)
        overviewCharts.ping:SetPoint("TOPLEFT", overviewCharts.fps, "TOPRIGHT", 10, 0)

        overviewCharts.frametime = Kit.CreateAreaChart(p, chartW, chartH, "Frame Time (ms)", 60, false)
        overviewCharts.frametime:SetPoint("TOPLEFT", overviewCharts.fps, "BOTTOMLEFT", 0, -10)

        overviewCharts.cpu = Kit.CreateAreaChart(p, chartW, chartH, "CPU (ms)", 60, true)
        overviewCharts.cpu:SetPoint("TOPLEFT", overviewCharts.frametime, "TOPRIGHT", 10, 0)

        local specBox = createSectionCard(p, innerW, 138, "Client, Hardware & Network Context")
        specBox:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 0, 0)

        local halfW = math.floor((innerW - 28) / 2)
        local leftFs = specBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        leftFs:SetPoint("TOPLEFT", specBox, "TOPLEFT", 10, -24)
        leftFs:SetWidth(halfW)
        leftFs:SetJustifyH("LEFT")
        leftFs:SetSpacing(4.5)
        Kit.SetFontSize(leftFs, 9.5, "")

        local rightFs = specBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        rightFs:SetPoint("TOPLEFT", leftFs, "TOPRIGHT", 12, 0)
        rightFs:SetWidth(halfW)
        rightFs:SetJustifyH("LEFT")
        rightFs:SetSpacing(4.5)
        Kit.SetFontSize(rightFs, 9.5, "")

        envLines.left = leftFs
        envLines.right = rightFs
    end

    -- ------------------------------------------------------------------------
    -- TAB 2: TOP ADDONS
    -- ------------------------------------------------------------------------
    do
        local p = tabPanels.addons
        local colW = math.floor((innerW - 10) / 2)

        local cpuCard = createSectionCard(p, colW, 334, "Top 10 Addons by CPU (Hover for Spikes)")
        cpuCard:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)

        local sortSpecs = {
            { key = "recent",  label = "Recent",  tip = "Sort by Recent Average CPU (ms)" },
            { key = "session", label = "Session", tip = "Sort by Session Average CPU (ms)" },
            { key = "peak",    label = "Peak",    tip = "Sort by All-Time Peak Frame CPU (ms)" },
            { key = "spikes",  label = ">10ms",   tip = "Sort by Count of Frames Over 10ms" },
        }
        local sortGap = 3
        local sortW = math.floor((colW - 14 - (sortGap * (#sortSpecs - 1))) / #sortSpecs)
        for idx, s in ipairs(sortSpecs) do
            local modeKey = s.key
            local btn = Kit.CreateButton(cpuCard, sortW, 16, s.label, function()
                cpuSortMode = modeKey
                refreshAddons()
            end, s.tip)
            btn:SetPoint("TOPLEFT", cpuCard, "TOPLEFT", 7 + (idx - 1) * (sortW + sortGap), -22)
            Kit.SetFontSize(btn.label, 9, "")
            cpuSortButtons[modeKey] = btn
        end

        local memCard = createSectionCard(p, colW, 334, "Top 10 Addons by Memory")
        memCard:SetPoint("TOPLEFT", cpuCard, "TOPRIGHT", 10, 0)

        for i = 1, 10 do
            local cb = createDetailsBar(cpuCard, colW - 14, Kit.COLORS.good)
            cb:SetPoint("TOPLEFT", cpuCard, "TOPLEFT", 7, -44 - (i - 1) * 28)
            cb:EnableMouse(true)
            cb:SetScript("OnEnter", function(self)
                local it = self.item
                if not it then return end
                GameTooltip:SetOwner(self, "ANCHOR_NONE")
                GameTooltip:ClearAllPoints()
                GameTooltip:SetPoint("TOPLEFT", self, "TOPRIGHT", 8, 0)
                GameTooltip:ClearLines()
                GameTooltip:AddLine(it.name, 0.30, 0.76, 0.98)
                GameTooltip:AddDoubleLine("Recent Avg CPU", string.format("%.3f ms", it.ms or 0), 0.78, 0.84, 0.90, 1, 1, 1)
                GameTooltip:AddDoubleLine("Session Avg CPU", string.format("%.3f ms", it.sessionMs or 0), 0.78, 0.84, 0.90, 1, 1, 1)
                GameTooltip:AddDoubleLine("Encounter Avg CPU", string.format("%.3f ms", it.encounterMs or 0), 0.78, 0.84, 0.90, 1, 1, 1)
                GameTooltip:AddDoubleLine("All-Time Peak", string.format("%.2f ms", it.peakMs or 0), 0.78, 0.84, 0.90, 1, 1, 1)
                GameTooltip:AddLine(" ")
                GameTooltip:AddDoubleLine("Spikes > 10 ms", tostring(it.over10 or 0), 0.78, 0.84, 0.90, 1, 0.82, 0.25)
                GameTooltip:AddDoubleLine("Spikes > 50 ms", tostring(it.over50 or 0), 0.78, 0.84, 0.90, 1, 0.55, 0.25)
                GameTooltip:AddDoubleLine("Spikes > 100 ms", tostring(it.over100 or 0), 0.78, 0.84, 0.90, 1, 0.33, 0.36)
                GameTooltip:Show()
            end)
            cb:SetScript("OnLeave", function(self)
                if GameTooltip:IsOwned(self) then
                    GameTooltip:Hide()
                end
            end)
            cpuBars[i] = cb

            local mb = createDetailsBar(memCard, colW - 14, Kit.COLORS.accent)
            mb:SetPoint("TOPLEFT", memCard, "TOPLEFT", 7, -26 - (i - 1) * 30)
            memBars[i] = mb
        end

        local refreshBtn = Kit.CreateButton(p, 110, 22, "Refresh Now", function()
            ns.stats.RefreshAddonBreakdown(true)
            refreshAddons()
        end)
        refreshBtn:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)
    end

    -- ------------------------------------------------------------------------
    -- TAB 3: RECORDED SESSIONS
    -- ------------------------------------------------------------------------
    do
        local p = tabPanels.sessions
        local listW = 208
        local detailW = innerW - listW - 10

        local listBox = createSectionCard(p, listW, 334, "Saved Sessions (Newest First)")
        listBox:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)

        for i = 1, 11 do
            local btn = Kit.CreateButton(listBox, listW - 12, 22, "", function(self)
                selectedSessionIdx = self.sessionIdx
                refreshSessions()
            end)
            btn:SetPoint("TOPLEFT", listBox, "TOPLEFT", 6, -24 - (i - 1) * 27)
            btn.label:ClearAllPoints()
            btn.label:SetPoint("LEFT", btn, "LEFT", 6, 0)
            btn.label:SetWidth(listW - 24)
            btn.label:SetWordWrap(false)
            btn.label:SetJustifyH("LEFT")
            Kit.SetFontSize(btn.label, 9.5, "")
            btn:Hide()
            sessionButtons[i] = btn
        end

        local detailBox = createSectionCard(p, detailW, 334, nil)
        detailBox:SetPoint("TOPLEFT", listBox, "TOPRIGHT", 10, 0)

        sessionDetailTitle = detailBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        sessionDetailTitle:SetPoint("TOPLEFT", detailBox, "TOPLEFT", 10, -8)
        sessionDetailTitle:SetWidth(detailW - 20)
        sessionDetailTitle:SetJustifyH("LEFT")
        Kit.SetFontSize(sessionDetailTitle, 10.5, "")

        sessionSummaryText = detailBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        sessionSummaryText:SetPoint("TOPLEFT", sessionDetailTitle, "BOTTOMLEFT", 0, -8)
        sessionSummaryText:SetWidth(detailW - 20)
        sessionSummaryText:SetJustifyH("LEFT")
        sessionSummaryText:SetSpacing(4)
        Kit.SetFontSize(sessionSummaryText, 10, "")

        local evTitle = detailBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        evTitle:SetPoint("TOPLEFT", detailBox, "TOPLEFT", 10, -162)
        evTitle:SetTextColor(Kit.COLORS.accent[1], Kit.COLORS.accent[2], Kit.COLORS.accent[3])
        Kit.SetFontSize(evTitle, 10, "")
        evTitle:SetText("Recent Events (Freezes / Ping Spikes / Zones)")

        sessionEventsText = detailBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        sessionEventsText:SetPoint("TOPLEFT", evTitle, "BOTTOMLEFT", 0, -6)
        sessionEventsText:SetWidth(detailW - 20)
        sessionEventsText:SetJustifyH("LEFT")
        sessionEventsText:SetSpacing(3)
        Kit.SetFontSize(sessionEventsText, 9.5, "")

        local startBtn = Kit.CreateButton(p, 120, 22, "Start New Session", function()
            ns.recorder.StartSession()
            selectedSessionIdx = #ns.db.sessions
            ns.ui.Refresh(ns.stats.current)
            refreshSessions()
        end)
        startBtn:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 0, 0)

        local stopBtn = Kit.CreateButton(p, 110, 22, "Stop Recording", function()
            ns.recorder.StopSession()
            ns.ui.Refresh(ns.stats.current)
            refreshSessions()
        end)
        stopBtn:SetPoint("LEFT", startBtn, "RIGHT", 6, 0)

        local clearBtn = Kit.CreateButton(p, 115, 22, "Clear All Sessions", function()
            ns.recorder.ClearSessions()
            selectedSessionIdx = nil
            refreshSessions()
            ns.Print("Cleared all saved sessions.")
        end)
        clearBtn:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)
    end

    -- ------------------------------------------------------------------------
    -- TAB 4: SETTINGS & API AUDIT
    -- ------------------------------------------------------------------------
    do
        local p = tabPanels.settings
        local leftW = 260
        local rightW = innerW - leftW - 10

        local cfgBox = createSectionCard(p, leftW, 364, "HUD & Recording Settings")
        cfgBox:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)

        local function addToggleRow(idx, label, getter, setter)
            local y = -24 - (idx - 1) * 22
            local fs = cfgBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            fs:SetPoint("TOPLEFT", cfgBox, "TOPLEFT", 10, y - 3)
            fs:SetTextColor(Kit.COLORS.text[1], Kit.COLORS.text[2], Kit.COLORS.text[3])
            Kit.SetFontSize(fs, 10, "")
            fs:SetText(label)

            local btn = Kit.CreateButton(cfgBox, 46, 18, "ON", function()
                setter(not getter())
                ns.ui.ApplyLayout()
                ns.ui.Refresh(ns.stats.current)
                refreshSettingsAndAudit()
            end)
            btn:SetPoint("TOPRIGHT", cfgBox, "TOPRIGHT", -10, y)
            table.insert(settingsChecks, { btn = btn, getter = getter })
        end

        addToggleRow(1, "Show HUD Overlay", function() return ns.db.visible end, function(v) ns.db.visible = v end)
        addToggleRow(2, "Compact Strip Mode", function() return ns.db.compact end, function(v) ns.db.compact = v end)
        addToggleRow(3, "Lock HUD Position", function() return ns.db.locked end, function(v) ns.db.locked = v end)
        addToggleRow(4, "Record Sessions", function() return ns.db.recorder.enabled end, function(v)
            if v then ns.recorder.StartSession() else ns.recorder.StopSession() end
        end)
        addToggleRow(5, "Graph: FPS", function() return ns.db.graphs.fps end, function(v) ns.db.graphs.fps = v end)
        addToggleRow(6, "Graph: World Ping", function() return ns.db.graphs.ping end, function(v) ns.db.graphs.ping = v end)
        addToggleRow(7, "Graph: Net Loss", function() return ns.db.graphs.loss end, function(v) ns.db.graphs.loss = v end)
        addToggleRow(8, "Graph: Frame Time", function() return ns.db.graphs.frametime end, function(v) ns.db.graphs.frametime = v end)
        addToggleRow(9, "Graph: Bandwidth In", function() return ns.db.graphs.bandwidth end, function(v) ns.db.graphs.bandwidth = v end)
        addToggleRow(10, "Graph: CPU Add/App", function() return ns.db.graphs.cpu end, function(v) ns.db.graphs.cpu = v end)
        addToggleRow(11, "Graph: UI Lua Memory", function() return ns.db.graphs.memory end, function(v) ns.db.graphs.memory = v end)

        -- Scale stepper
        local scaleLbl = cfgBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        scaleLbl:SetPoint("TOPLEFT", cfgBox, "TOPLEFT", 10, -274)
        Kit.SetFontSize(scaleLbl, 10, "")
        scaleLbl:SetText("HUD Scale")

        local scalePlus = Kit.CreateButton(cfgBox, 22, 18, "+", function()
            ns.db.scale = math.min(2.0, math.floor((ns.db.scale + 0.05) * 100 + 0.5) / 100)
            ns.ui.ApplyLayout()
            refreshSettingsAndAudit()
        end)
        scalePlus:SetPoint("TOPRIGHT", cfgBox, "TOPRIGHT", -10, -271)

        scaleValText = cfgBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        scaleValText:SetPoint("RIGHT", scalePlus, "LEFT", -6, 0)
        Kit.SetFontSize(scaleValText, 10, "")

        local scaleMinus = Kit.CreateButton(cfgBox, 22, 18, "-", function()
            ns.db.scale = math.max(0.6, math.floor((ns.db.scale - 0.05) * 100 + 0.5) / 100)
            ns.ui.ApplyLayout()
            refreshSettingsAndAudit()
        end)
        scaleMinus:SetPoint("RIGHT", scaleValText, "LEFT", -6, 0)

        -- Background opacity stepper
        local alphaLbl = cfgBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        alphaLbl:SetPoint("TOPLEFT", cfgBox, "TOPLEFT", 10, -298)
        Kit.SetFontSize(alphaLbl, 10, "")
        alphaLbl:SetText("HUD Opacity")

        local alphaPlus = Kit.CreateButton(cfgBox, 22, 18, "+", function()
            ns.db.bgAlpha = math.min(1.0, math.floor((ns.db.bgAlpha + 0.05) * 100 + 0.5) / 100)
            ns.ui.ApplyLayout()
            refreshSettingsAndAudit()
        end)
        alphaPlus:SetPoint("TOPRIGHT", cfgBox, "TOPRIGHT", -10, -295)

        alphaValText = cfgBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        alphaValText:SetPoint("RIGHT", alphaPlus, "LEFT", -6, 0)
        Kit.SetFontSize(alphaValText, 10, "")

        local alphaMinus = Kit.CreateButton(cfgBox, 22, 18, "-", function()
            ns.db.bgAlpha = math.max(0.25, math.floor((ns.db.bgAlpha - 0.05) * 100 + 0.5) / 100)
            ns.ui.ApplyLayout()
            refreshSettingsAndAudit()
        end)
        alphaMinus:SetPoint("RIGHT", alphaValText, "LEFT", -6, 0)

        local resetBtn = Kit.CreateButton(cfgBox, leftW - 20, 20, "Reset HUD Position & Defaults", function()
            ns.ResetConfig()
            ns.stats.ResetCounters()
            ns.probe.Reset()
            refreshSettingsAndAudit()
        end)
        resetBtn:SetPoint("BOTTOMLEFT", cfgBox, "BOTTOMLEFT", 10, 8)

        -- Right column: Live API Audit & Self-Diagnostics
        local apiBox = createSectionCard(p, rightW, 364, "API Audit & Self-Diagnostics")
        apiBox:SetPoint("TOPLEFT", cfgBox, "TOPRIGHT", 10, 0)

        auditText = apiBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        auditText:SetPoint("TOPLEFT", apiBox, "TOPLEFT", 10, -26)
        auditText:SetWidth(rightW - 20)
        auditText:SetJustifyH("LEFT")
        auditText:SetSpacing(4)
        Kit.SetFontSize(auditText, 9.5, "")

        debugToggleBtn = Kit.CreateButton(apiBox, rightW - 20, 22, "Debug Timing: OFF", function()
            ns.db.debug = not ns.db.debug
            if ns.db.debug and not ns.db.debugStats then
                ns.DebugClear()
            end
            refreshSettingsAndAudit()
            ns.Print(ns.db.debug and "Internal debug timing enabled (saved to PerfScopeDB.debugStats)." or "Internal debug timing disabled.")
        end, "Log internal microsecond phase timings & bar cache stats to PerfScopeDB.debugStats")
        debugToggleBtn:SetPoint("BOTTOMLEFT", apiBox, "BOTTOMLEFT", 10, 38)

        local refreshAuditBtn = Kit.CreateButton(apiBox, 128, 22, "Run API Audit", function()
            ns.stats.RunApiAudit()
            refreshSettingsAndAudit()
            ns.Print("Live API audit refreshed and saved to PerfScopeDB.apiAudit.")
        end)
        refreshAuditBtn:SetPoint("BOTTOMLEFT", apiBox, "BOTTOMLEFT", 10, 10)

        local resetNetBtn = Kit.CreateButton(apiBox, 138, 22, "Reset Net Counters", function()
            ns.probe.Reset()
            ns.stats.ResetCounters()
            ns.ui.Refresh(ns.stats.current)
            refreshSettingsAndAudit()
            ns.Print("Network health & live counters reset.")
        end, "Reset passive loss window, spike/freeze counts, and live graph buffers")
        resetNetBtn:SetPoint("BOTTOMRIGHT", apiBox, "BOTTOMRIGHT", -10, 10)
    end

    selectTab("overview")
end

function Dashboard.Show()
    buildDashboard()
    frame:Show()
    frame:Raise()
    Dashboard.Refresh()
end

function Dashboard.Hide()
    if frame then
        frame:Hide()
    end
end

function Dashboard.Toggle()
    buildDashboard()
    if frame:IsShown() then
        frame:Hide()
    else
        frame:Show()
        frame:Raise()
        Dashboard.Refresh()
    end
end

ns.RegisterCallback("STATS_UPDATED", function()
    if frame and frame:IsShown() then
        if activeTab == "overview" or activeTab == "sessions" or (activeTab == "settings" and ns.db and ns.db.debug) then
            Dashboard.Refresh()
        end
    end
end)
