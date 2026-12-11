local addonName, ns = ...

local Dashboard = {}
ns.dashboard = Dashboard

local WIN_W = 820
local WIN_H = 610
local PAD = 10
local HEADER_H = 28
local TAB_H = 24

local DIAG_COLS = 60
local REPLAY_COLS = 110
local SESSION_LIST_SLOTS = 17

local frame = nil
local activeTab = "diagnostics"
local tabButtons = {}
local tabPanels = {}

-- Tab 1: Health & All-9 Synchronized Diagnostics widgets
local healthCards = {}
local diagRange = "near" -- near (60 ticks) | mid (120 ticks) | full (all longHistorySize ticks)
local diagRangeButtons = {}
local diagCharts = {}
local diagSyncGroup = nil
local diagHintText = nil
local incidentText = nil
local clearIncBtn = nil
local envFooterText = nil
local envFooterFrame = nil

-- Tab 2: Top Addons widgets
local cpuBars = {}
local memBars = {}
local cpuSortButtons = {}
local cpuSortMode = "recent" -- recent | session | peak | spikes

-- Tab 3: Sessions & Replay widgets
local sessionButtons = {}
local sessionScrollOffset = 0
local sessionPrevBtn, sessionNextBtn, sessionPageText = nil, nil, nil
local selectedSessionIdx = nil
local sessionDetailTitle, sessionSummaryText, sessionEventsText = nil, nil, nil
local replayChart = nil
local replayMetric = "fps" -- fps | frametime | ping | cpu | memory
local replayMetricButtons = {}

-- Tab 4: Settings & API widgets
local settingsChecks = {}
local pollButtons = {}
local historyButtons = {}
local historySummaryText = nil
local maxSessionButtons = {}
local scaleValText, alphaValText, alphaSlider, auditText, debugToggleBtn = nil, nil, nil, nil, nil

-- Reusable scratch arrays (zero per-tick table allocations)
local diagVals = {}
for i = 1, 9 do diagVals[i] = {} end
local diagAppCpuVals, diagHomePingVals, diagBwOutVals = {}, {}, {}
local diagEvFlags, diagTimestamps = {}, {}
local diagCombatFlags, diagBgCapFlags = {}, {}
local replayVals, replayBgVals, replayTimeLabels, replayEvFlags = {}, {}, {}, {}
local replayBuckets = {}
local replaySessionRef = nil
local cpuSortScratch = {}

local EVENT_FLAG_BITS = { 1, 2, 4, 8, 16, 32 }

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

local function formatAgo(sec)
    if ns.uiKit and ns.uiKit.FormatAgo then
        return ns.uiKit.FormatAgo(sec)
    end
    sec = math.max(0, sec or 0)
    if sec < 0.5 then
        return "now"
    elseif sec >= 60 then
        local whole = math.floor(sec + 0.5)
        return string.format("%dm %02ds ago", math.floor(whole / 60), whole % 60)
    elseif sec < 10 then
        return string.format("%.1fs ago", sec)
    end
    return string.format("%ds ago", math.floor(sec + 0.5))
end

local function formatCompactSpan(sec)
    sec = math.max(1, math.floor(sec + 0.5))
    if sec >= 3600 then
        if sec % 3600 == 0 then
            return string.format("%dh", sec / 3600)
        end
        return string.format("%.1fh", sec / 3600)
    elseif sec >= 60 then
        if sec % 60 == 0 then
            return string.format("%dm", sec / 60)
        elseif sec % 30 == 0 then
            return string.format("%.1fm", sec / 60)
        end
        local m = math.floor(sec / 60)
        local s = sec % 60
        return string.format("%dm%ds", m, s)
    end
    return string.format("%ds", sec)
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

local function createHealthCard(parent, width, height)
    local Kit = ns.uiKit
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local card = CreateFrame("Frame", nil, parent, template)
    card:SetSize(width, height)
    Kit.ApplyFlatBackdrop(card, Kit.COLORS.card, Kit.COLORS.cardBorder)
    card:EnableMouse(true)

    local accent = card:CreateTexture(nil, "ARTWORK")
    accent:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -1)
    accent:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 1, 1)
    accent:SetWidth(3)
    accent:SetColorTexture(unpack(Kit.COLORS.good))
    card.accent = accent

    local title = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    title:SetPoint("TOPLEFT", card, "TOPLEFT", 8, -5)
    title:SetTextColor(Kit.COLORS.muted[1], Kit.COLORS.muted[2], Kit.COLORS.muted[3])
    Kit.SetFontSize(title, 8.5, "")
    card.title = title

    local badge = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    badge:SetPoint("TOPRIGHT", card, "TOPRIGHT", -6, -5)
    badge:SetJustifyH("RIGHT")
    Kit.SetFontSize(badge, 8.5, "")
    card.badge = badge

    local primary = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    primary:SetPoint("LEFT", card, "LEFT", 8, -1)
    primary:SetWidth(width - 14)
    primary:SetJustifyH("LEFT")
    primary:SetWordWrap(false)
    Kit.SetFontSize(primary, 12, "")
    card.primary = primary

    local secondary = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    secondary:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 8, 5)
    secondary:SetWidth(width - 14)
    secondary:SetJustifyH("LEFT")
    secondary:SetWordWrap(false)
    secondary:SetTextColor(Kit.COLORS.muted[1], Kit.COLORS.muted[2], Kit.COLORS.muted[3])
    Kit.SetFontSize(secondary, 8.5, "")
    card.secondary = secondary

    card:SetScript("OnEnter", function(self)
        local lines = (self.healthKey and ns.stats and ns.stats.GetHealthTooltipLines)
            and ns.stats.GetHealthTooltipLines(self.healthKey, self.statusKey)
            or nil
        if not lines then return end
        local C = ns.uiKit.COLORS
        local function toneRgb(tone)
            if tone == "bad" then return C.bad[1], C.bad[2], C.bad[3]
            elseif tone == "warn" then return C.warn[1], C.warn[2], C.warn[3]
            elseif tone == "good" then return C.good[1], C.good[2], C.good[3]
            elseif tone == "info" then return C.accent[1], C.accent[2], C.accent[3]
            end
            return 1, 1, 1
        end
        local br, bg, bb = toneRgb(self.statusKey)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:ClearLines()
        GameTooltip:AddDoubleLine(self.titleText or "", self.badgeText or "", C.accent[1], C.accent[2], C.accent[3], br, bg, bb)
        for i = 1, #lines do
            local row = lines[i]
            if row.section then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(row.section, 1.0, 0.82, 0.28)
            elseif row.note then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(row.note, 0.56, 0.65, 0.74, true)
            elseif row.label then
                local vr, vg, vb = toneRgb(row.tone)
                GameTooltip:AddDoubleLine(row.label, row.value or "", 0.76, 0.82, 0.88, vr, vg, vb)
            end
        end
        GameTooltip:Show()
    end)
    card:SetScript("OnLeave", function(self)
        if GameTooltip:IsOwned(self) then
            GameTooltip:Hide()
        end
    end)
    card:SetScript("OnHide", function(self)
        if GameTooltip:IsOwned(self) then
            GameTooltip:Hide()
        end
    end)

    return card
end

local function createDetailsBar(parent, width, barColor)
    local Kit = ns.uiKit
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(width, 22)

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
    left:SetWidth(width - 140)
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

-- ============================================================================
-- TAB 1: HEALTH & ALL-9 SYNCHRONIZED DIAGNOSTICS (3x3 GRID ON ONE PAGE)
-- ============================================================================

local function statusColor(status)
    local C = ns.uiKit.COLORS
    if status == "bad" then return C.bad
    elseif status == "warn" then return C.warn
    elseif status == "info" then return C.accent
    else return C.good end
end

-- Single fused extraction pass across all 15 lockstep Stats.longHistory rings
-- using direct ring.values[] indexing (avoids 15x ring:Get() method-call passes).
local function extractDiagnosticsWindow(lh, maxCols, bucketSize)
    local evRing = lh.eventFlags
    local total = evRing and evRing.count or 0
    if total == 0 then
        return 0
    end

    local cap = evRing.capacity
    local base = evRing.head - total
    local hasFlag = ns.stats and ns.stats.HasEventFlag

    local evData = evRing.values
    local tsData = lh.timestamps and lh.timestamps.values or nil
    local cbData = lh.inCombat.values
    local bgData = lh.bgCapped.values
    local fpsData = lh.fps.values
    local frmData = lh.frameMs.values
    local jitData = lh.frameJitterMs.values
    local wpData = lh.worldPing.values
    local hpData = lh.homePing.values
    local lsData = lh.lossPct.values
    local biData = lh.bwIn.values
    local boData = lh.bwOut.values
    local acData = lh.addonCpuMs.values
    local apData = lh.appCpuMs.values
    local mmData = lh.memMB.values
    local gcData = lh.gcRateKBs.values

    local d1, d2, d3, d4, d5, d6, d7, d8, d9 =
        diagVals[1], diagVals[2], diagVals[3], diagVals[4], diagVals[5],
        diagVals[6], diagVals[7], diagVals[8], diagVals[9]

    if bucketSize <= 1 then
        local take = math.min(total, maxCols)
        local startIdx = total - take + 1
        for i = 1, take do
            local slot = base + startIdx + i - 1
            if slot <= 0 then slot = slot + cap end
            diagEvFlags[i] = evData[slot] or 0
            diagTimestamps[i] = tsData and tsData[slot] or nil
            diagCombatFlags[i] = cbData[slot] or 0
            diagBgCapFlags[i] = bgData[slot] or 0
            d1[i] = fpsData[slot] or 0
            d2[i] = frmData[slot] or 0
            d3[i] = jitData[slot] or 0
            d4[i] = wpData[slot] or 0
            diagHomePingVals[i] = hpData[slot] or 0
            d5[i] = lsData[slot] or 0
            d6[i] = biData[slot] or 0
            diagBwOutVals[i] = boData[slot] or 0
            d7[i] = acData[slot] or 0
            diagAppCpuVals[i] = apData[slot] or 0
            d8[i] = mmData[slot] or 0
            d9[i] = gcData[slot] or 0
        end
        return take
    end

    local numBuckets = math.min(maxCols, math.ceil(total / bucketSize))
    local startIdx = total - (numBuckets * bucketSize) + 1
    for b = 1, numBuckets do
        local s0 = startIdx + (b - 1) * bucketSize
        local s1 = math.min(total, s0 + bucketSize - 1)
        if s0 < 1 then s0 = 1 end

        local evAcc, cbAcc, bgAcc = 0, 0, 0
        local tsMax = nil
        local fpsMin = nil
        local frmMax, jitMax, wpMax, hpMax, lsMax = 0, 0, 0, 0, 0
        local biMax, boMax, acMax, apMax, mmMax, gcMax = 0, 0, 0, 0, 0, 0

        for k = s0, s1 do
            local slot = base + k
            if slot <= 0 then slot = slot + cap end

            local ev = evData[slot] or 0
            if ev > 0 and hasFlag then
                if evAcc == 0 then
                    evAcc = ev
                elseif ev ~= evAcc then
                    for fi = 1, 6 do
                        local fl = EVENT_FLAG_BITS[fi]
                        if hasFlag(ev, fl) and not hasFlag(evAcc, fl) then
                            evAcc = evAcc + fl
                        end
                    end
                end
            end
            if (cbData[slot] or 0) > cbAcc then cbAcc = 1 end
            if (bgData[slot] or 0) > bgAcc then bgAcc = 1 end
            if tsData then
                local tv = tsData[slot]
                if tv and (tsMax == nil or tv > tsMax) then tsMax = tv end
            end

            local fv = fpsData[slot] or 0
            if fv > 0 and (fpsMin == nil or fv < fpsMin) then fpsMin = fv end
            local v = frmData[slot] or 0; if v > frmMax then frmMax = v end
            v = jitData[slot] or 0; if v > jitMax then jitMax = v end
            v = wpData[slot] or 0; if v > wpMax then wpMax = v end
            v = hpData[slot] or 0; if v > hpMax then hpMax = v end
            v = lsData[slot] or 0; if v > lsMax then lsMax = v end
            v = biData[slot] or 0; if v > biMax then biMax = v end
            v = boData[slot] or 0; if v > boMax then boMax = v end
            v = acData[slot] or 0; if v > acMax then acMax = v end
            v = apData[slot] or 0; if v > apMax then apMax = v end
            v = mmData[slot] or 0; if v > mmMax then mmMax = v end
            v = gcData[slot] or 0; if v > gcMax then gcMax = v end
        end

        diagEvFlags[b] = evAcc
        diagTimestamps[b] = tsMax
        diagCombatFlags[b] = cbAcc
        diagBgCapFlags[b] = bgAcc
        d1[b] = fpsMin or 0
        d2[b] = frmMax
        d3[b] = jitMax
        d4[b] = wpMax
        diagHomePingVals[b] = hpMax
        d5[b] = lsMax
        d6[b] = biMax
        diagBwOutVals[b] = boMax
        d7[b] = acMax
        diagAppCpuVals[b] = apMax
        d8[b] = mmMax
        d9[b] = gcMax
    end
    return numBuckets
end

local function fmtGridFps(lo, nowVal, hi)
    return string.format("min %.0f  now %.0f  max %.0f", lo, nowVal, hi)
end
local function fmtGridFrame(_, nowVal, hi)
    return string.format("now %.1f  pk %.1f ms", nowVal, hi)
end
local function fmtGridJitter(_, nowVal, hi)
    return string.format("now ±%.1f  pk ±%.1f ms", nowVal, hi)
end
local function fmtGridPing(_, nowVal, hi, _, homePing)
    return string.format("H:%d  W:%.0f  pk %.0f ms", homePing or 0, nowVal, hi)
end
local function fmtGridLoss(_, nowVal, hi)
    return string.format("now %.1f%%  pk %.1f%%", nowVal, hi)
end
local function fmtGridBw(_, nowVal, hi)
    return string.format("now %.1f  pk %.1f KB/s", nowVal, hi)
end
local function fmtGridCpu(_, nowVal, _, _, appCpuMs)
    return string.format("|cff42e080add|r %.2f  |cff6bb8ffapp|r %.1f", nowVal, appCpuMs or 0)
end
local function fmtGridMem(_, nowVal, hi)
    return string.format("now %.1f  max %.0f MB", nowVal, hi)
end
local function fmtGridGc(_, nowVal, hi)
    return string.format("now +%.0f  pk +%.0f K/s", nowVal, hi)
end

local function onDiagSyncTooltip(group, colIdx, plot)
    local c1 = diagCharts[1]
    if not (c1 and c1._colHasData[colIdx]) then
        if GameTooltip:IsOwned(plot) then
            GameTooltip:Hide()
        end
        return
    end
    local stepSec = c1._sampleStepSec or 1
    local flags = c1._colFlags[colIdx] or 0
    local sampleCount = c1._lastSeriesCount or 0
    local dataIdx = colIdx - (c1.numCols - sampleCount)
    local tagStr = ""
    local homePingV, bwOutV = 0, 0
    local capturedAt = nil
    local prevCapturedAt = nil
    if dataIdx >= 1 and dataIdx <= sampleCount then
        if diagCombatFlags[dataIdx] == 1 then tagStr = tagStr .. " [Combat]" end
        if diagBgCapFlags[dataIdx] == 1 then tagStr = tagStr .. " [BG Cap]" end
        homePingV = diagHomePingVals[dataIdx] or 0
        bwOutV = diagBwOutVals[dataIdx] or 0
        capturedAt = diagTimestamps[dataIdx]
        if dataIdx > 1 then
            prevCapturedAt = diagTimestamps[dataIdx - 1]
        end
    end
    local agoSec = capturedAt and math.max(0, GetTime() - capturedAt) or ((c1.numCols - colIdx) * stepSec)
    local timeLbl = formatAgo(agoSec)

    local Kit = ns.uiKit
    GameTooltip:SetOwner(plot, "ANCHOR_CURSOR")
    GameTooltip:ClearLines()
    GameTooltip:AddDoubleLine("Synced Timeline Snapshot", timeLbl .. tagStr, 0.30, 0.76, 0.98, 0.72, 0.80, 0.88)

    local fpsV   = diagCharts[1]._colVals[colIdx] or 0
    local frameV = diagCharts[2]._colVals[colIdx] or 0
    local jitV   = diagCharts[3]._colVals[colIdx] or 0
    local pingV  = diagCharts[4]._colVals[colIdx] or 0
    local lossV  = diagCharts[5]._colVals[colIdx] or 0
    local bwV    = diagCharts[6]._colVals[colIdx] or 0
    local cpuV   = diagCharts[7]._colVals[colIdx] or 0
    local appV   = diagCharts[7]._colBgVals[colIdx] or 0
    local memV   = diagCharts[8]._colVals[colIdx] or 0
    local gcV    = diagCharts[9]._colVals[colIdx] or 0

    local fr, fg, fb = Kit.FpsColor(fpsV)
    local tr, tg, tb = Kit.FrameTimeColor(frameV)
    local pr, pg, pb = Kit.PingColor(pingV)
    local lr, lg, lb = Kit.LossColor(lossV)
    local cr, cg, cb = Kit.CpuColor(cpuV)
    local mr, mg, mb = Kit.MemColor(memV)

    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Rendering", 1.0, 0.82, 0.28)
    GameTooltip:AddDoubleLine("FPS", string.format("%.0f fps", fpsV), 0.76, 0.82, 0.88, fr, fg, fb)
    GameTooltip:AddDoubleLine("Frame Peak / Jitter", string.format("%.1f ms  (±%.1f ms)", frameV, jitV), 0.76, 0.82, 0.88, tr, tg, tb)

    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Network", 1.0, 0.82, 0.28)
    GameTooltip:AddDoubleLine("World / Home Ping", string.format("%.0f / %.0f ms", pingV, homePingV), 0.76, 0.82, 0.88, pr, pg, pb)
    GameTooltip:AddDoubleLine("Net Loss / Instability", string.format("%.1f%%", lossV), 0.76, 0.82, 0.88, lr, lg, lb)
    GameTooltip:AddDoubleLine("Bandwidth (In / Out)", string.format("%.1f / %.1f KB/s", bwV, bwOutV), 0.76, 0.82, 0.88, 1, 1, 1)

    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("CPU & UI Lua", 1.0, 0.82, 0.28)
    GameTooltip:AddDoubleLine("Addons / App CPU", string.format("%.2f ms / %.1f ms", cpuV, appV), 0.76, 0.82, 0.88, cr, cg, cb)
    GameTooltip:AddDoubleLine("UI Lua / Alloc Churn", string.format("%.1f MB  (+%.0f KB/s)", memV, gcV), 0.76, 0.82, 0.88, mr, mg, mb)

    local evStr = Kit.FormatEventFlags(flags)
    if evStr then
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine("Incidents", evStr, 1.0, 0.78, 0.22, 1.0, 0.42, 0.42)
        -- Match exact incident descriptions from the live feed around this timestamp
        local incList = ns.stats and ns.stats.incidents or nil
        if incList and #incList > 0 then
            local targetEpoch = time() - agoSec
            local bucketSpan = (capturedAt and prevCapturedAt and capturedAt > prevCapturedAt) and (capturedAt - prevCapturedAt) or stepSec
            local tol = math.max(bucketSpan, 2.5)
            local shown = 0
            for i = #incList, 1, -1 do
                local it = incList[i]
                if it.t and math.abs(it.t - targetEpoch) <= tol then
                    GameTooltip:AddLine("  " .. tostring(it.message or ""), 0.95, 0.78, 0.52, true)
                    shown = shown + 1
                    if shown >= 3 then break end
                end
            end
        end
    end
    GameTooltip:Show()
end

local function formatIncidentKind(kind)
    if kind == "freeze" then return "|cffff5555FREEZE|r"
    elseif kind == "stutter" then return "|cffffc838STUTTER|r"
    elseif kind == "addon_spike" then return "|cffff7844ADDON|r"
    elseif kind == "ping_spike" then return "|cffffc838PING|r"
    elseif kind == "bw_stall" then return "|cffff5555STALL|r"
    elseif kind == "gc_sweep" then return "|cff4fc3f7GC|r"
    elseif kind == "zone_change" then return "|cff8fa2b8ZONE|r"
    end
    return "|cff4fc3f7" .. tostring(kind) .. "|r"
end

local HEALTH_KEYS = { "rendering", "network", "addons", "memory" }
local lastDiagSpanPoll, lastDiagSpanCap = nil, nil
local lastIncCount, lastIncTail = -1, nil
local lastFooterEnv, lastFooterZone = nil, nil

local function refreshDiagnostics()
    local Kit = ns.uiKit
    local cur = ns.stats.current
    local lh = ns.stats.longHistory
    if not (ns.stats.environment and ns.stats.environment.clientVersion) then
        ns.stats.CaptureEnvironment()
    end
    local env = ns.stats.environment or {}

    -- 1. Subsystem Health Cards
    local report = ns.stats.GetHealthReport()
    for idx = 1, 4 do
        local key = HEALTH_KEYS[idx]
        local card = healthCards[key]
        local info = report[key]
        if card and info then
            if card.statusKey ~= info.status then
                local col = statusColor(info.status)
                card.accent:SetColorTexture(col[1], col[2], col[3], 0.95)
                card.badge:SetTextColor(col[1], col[2], col[3])
                card.statusKey = info.status
            end
            if card.titleText ~= info.title then
                card.title:SetText(info.title)
                card.titleText = info.title
            end
            if card.badgeText ~= info.badge then
                card.badge:SetText(info.badge)
                card.badgeText = info.badge
            end
            if card._lastPrimary ~= info.primary then
                card.primary:SetText(info.primary)
                card.primary:SetTextColor(Kit.COLORS.text[1], Kit.COLORS.text[2], Kit.COLORS.text[3])
                card._lastPrimary = info.primary
            end
            if card._lastSecondary ~= info.secondary then
                card.secondary:SetText(info.secondary)
                card._lastSecondary = info.secondary
            end
            card.healthKey = key
        end
    end

    -- 2. Timeframe button labels & highlights (reformatted only when Poll Rate or Diag History changes)
    local sampleInterval = (ns.db and ns.db.sampleInterval) or 1.0
    local longCap = (ns.stats and ns.stats.GetLongHistorySize and ns.stats.GetLongHistorySize()) or 300
    local fullBucket = math.max(1, math.ceil(longCap / DIAG_COLS))
    local midBucket = math.min(fullBucket, math.max(1, math.floor(fullBucket / 2)))

    if lastDiagSpanPoll ~= sampleInterval or lastDiagSpanCap ~= longCap then
        lastDiagSpanPoll = sampleInterval
        lastDiagSpanCap = longCap
        local nearSpan = DIAG_COLS * sampleInterval
        local midSpan = (DIAG_COLS * midBucket) * sampleInterval
        local fullSpan = (DIAG_COLS * fullBucket) * sampleInterval

        if diagHintText then
            local pollLbl = sampleInterval == math.floor(sampleInterval) and string.format("%ds", sampleInterval) or string.format("%.1fs", sampleInterval)
            diagHintText:SetText(string.format("All 9 Timelines @ %s  |cff607286(hover any chart to scrub synced; zoom right ->)|r", pollLbl))
        end
        if diagRangeButtons.near then diagRangeButtons.near.label:SetText(formatCompactSpan(nearSpan)) end
        if diagRangeButtons.mid then diagRangeButtons.mid.label:SetText(formatCompactSpan(midSpan)) end
        if diagRangeButtons.full then diagRangeButtons.full.label:SetText(formatCompactSpan(fullSpan)) end
    end
    for k, btn in pairs(diagRangeButtons) do
        btn:SetActive(k == diagRange)
    end

    -- 3. All 9 synchronized charts (single fused pass across all 16 lockstep rings, scalar ctx for zero-alloc summaries)
    local bucketSize = (diagRange == "full") and fullBucket or ((diagRange == "mid") and midBucket or 1)
    local stepSec = bucketSize * sampleInterval
    local count = extractDiagnosticsWindow(lh, DIAG_COLS, bucketSize)
    diagCharts[1]._lastSeriesCount = count

    Kit.UpdateAreaChartFromArrays(diagCharts[1], diagVals[1], count, Kit.SCALE_STEPS.fps, Kit.FpsColor, fmtGridFps, nil, diagEvFlags, nil, nil, stepSec)
    Kit.UpdateAreaChartFromArrays(diagCharts[2], diagVals[2], count, Kit.SCALE_STEPS.frametime, Kit.FrameTimeColor, fmtGridFrame, nil, diagEvFlags, nil, nil, stepSec)
    Kit.UpdateAreaChartFromArrays(diagCharts[3], diagVals[3], count, Kit.SCALE_STEPS.jitter, Kit.JitterColor, fmtGridJitter, nil, diagEvFlags, nil, nil, stepSec)
    Kit.UpdateAreaChartFromArrays(diagCharts[4], diagVals[4], count, Kit.SCALE_STEPS.ping, Kit.PingColor, fmtGridPing, nil, diagEvFlags, nil, cur.homePing or 0, stepSec)
    Kit.UpdateAreaChartFromArrays(diagCharts[5], diagVals[5], count, Kit.SCALE_STEPS.loss, Kit.LossColor, fmtGridLoss, nil, diagEvFlags, nil, nil, stepSec)
    Kit.UpdateAreaChartFromArrays(diagCharts[6], diagVals[6], count, Kit.SCALE_STEPS.bandwidth, Kit.BwColor, fmtGridBw, nil, diagEvFlags, nil, nil, stepSec)
    Kit.UpdateAreaChartFromArrays(diagCharts[7], diagVals[7], count, Kit.SCALE_STEPS.cpu, Kit.CpuColor, fmtGridCpu, diagAppCpuVals, diagEvFlags, nil, cur.appCpuMs or 0, stepSec)
    Kit.UpdateAreaChartFromArrays(diagCharts[8], diagVals[8], count, Kit.SCALE_STEPS.memory, Kit.MemColor, fmtGridMem, nil, diagEvFlags, nil, nil, stepSec)
    Kit.UpdateAreaChartFromArrays(diagCharts[9], diagVals[9], count, Kit.SCALE_STEPS.gcRate, Kit.GcRateColor, fmtGridGc, nil, diagEvFlags, nil, nil, stepSec)

    -- 4. Live Incident Feed (rebuilt only when an incident is added or cleared)
    local inc = ns.stats.incidents or {}
    local incCount = #inc
    local incTail = incCount > 0 and inc[incCount] or nil
    local probe = ns.probe and ns.probe.GetState() or nil
    local hasClearable = (incCount > 0) or (probe and (probe.lossPct or 0) > 0)
    if clearIncBtn then
        clearIncBtn:SetShown(hasClearable)
    end
    if lastIncCount ~= incCount or lastIncTail ~= incTail then
        lastIncCount = incCount
        lastIncTail = incTail
        if incCount == 0 then
            incidentText:SetText("|cff42e080No freezes, stutters, ping spikes, socket stalls, or >50ms addon spikes detected.|r")
        else
            local lines = {}
            local startIdx = math.max(1, incCount - 3)
            for i = incCount, startIdx, -1 do
                local it = inc[i]
                local msg = tostring(it.message or "")
                if #msg > 44 then
                    msg = msg:sub(1, 41) .. "..."
                end
                table.insert(lines, string.format("|cff6b7d94[+%s]|r %s %s", formatDuration(it.offsetSec), formatIncidentKind(it.kind), msg))
            end
            incidentText:SetText(table.concat(lines, "\n"))
        end
    end

    -- 5. Compact System Footer (reformatted only when environment or zone changes)
    local zoneStr = cur.zone or "?"
    if lastFooterEnv ~= env or lastFooterZone ~= zoneStr then
        lastFooterEnv = env
        lastFooterZone = zoneStr
        local rsNum = tonumber(env.renderScale)
        local scaleStr = rsNum and string.format("%d%%", math.floor(rsNum * 100 + 0.5)) or "100%"
        local vsyncStr = env.vsync == "1" and "On" or (env.vsync == "0" and "Off" or "?")
        local nagleStr = env.disableServerNagle == "1" and "Off" or (env.disableServerNagle == "0" and "On" or "?")
        local footerStr = string.format(
            "|cff8fa2b8%s (%s)|r  |  %s  |  %s %s %s  |  FPS %s (bg %s) VSync %s  |  Nagle %s SQW %s  |  Zone %s  |  AddOns %s/%s",
            tostring(env.clientVersion or "?"), tostring(env.interfaceVersion or "?"),
            tostring(env.region or "?"),
            tostring(env.gxApi or "?"), tostring(env.physicalRes or "?"), scaleStr,
            tostring(env.maxFPS or "0"), tostring(env.maxFPSBk or "0"), vsyncStr,
            nagleStr, tostring(env.spellQueueWindow or "?"),
            tostring(zoneStr),
            tostring(env.loadedAddOns or "?"), tostring(env.totalAddOns or "?")
        )
        envFooterText:SetText(footerStr)
    end
end

-- ============================================================================
-- TAB 2: TOP ADDONS
-- ============================================================================

local function cpuSortVal(item, mode)
    if mode == "session" then
        return item.sessionMs or 0
    elseif mode == "peak" then
        return item.peakMs or 0
    elseif mode == "spikes" then
        return (item.over10 or 0) + (item.over50 or 0) * 0.001 + (item.over100 or 0) * 0.01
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
                if (item.over100 or 0) > 0 or (item.over50 or 0) > 0 then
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
                local o100 = item.over100 or 0
                if o100 > 0 then
                    row.right:SetText(string.format("%dx >10ms (%d >100)", o10, o100))
                elseif o50 > 0 then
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

-- ============================================================================
-- TAB 3: RECORDED SESSIONS & INTERACTIVE REPLAY
-- ============================================================================

local function fmtReplaySummary(lo, nowVal, hi, _, unit)
    return string.format("min %.1f  end %.1f  max %.1f %s", lo, nowVal, hi, unit or "")
end

local function formatSessionEventDetail(ev)
    if type(ev.detail) ~= "table" then
        return ""
    end
    local d = ev.detail
    if ev.kind == "addon_spike" then
        return string.format("%s +%dx >%dms (pk %.1fms)", tostring(d.addon or "?"), d.count or 1, d.thresholdMs or 50, d.peakMs or 0)
    elseif ev.kind == "gc_sweep" then
        return string.format("-%.1f MB (frame %.1fms)", d.dropMB or 0, d.frameMs or 0)
    elseif ev.kind == "bw_stall" then
        return string.format("Zero bandwidth (ping %dms)", d.worldPing or 0)
    elseif d.ms then
        return string.format("%.0f ms%s", d.ms, d.inCombat == 1 and " (Combat)" or "")
    elseif d.worldPing then
        return string.format("%d -> %d ms", d.prevPing or 0, d.worldPing)
    elseif d.zone then
        return tostring(d.zone)
    end
    return ""
end

local function eventKindToFlag(kind)
    local S = ns.stats
    if not S then return 0 end
    if kind == "freeze" then return S.EVENT_FREEZE
    elseif kind == "stutter" then return S.EVENT_STUTTER
    elseif kind == "ping_spike" then return S.EVENT_PING_SPIKE
    elseif kind == "gc_sweep" then return S.EVENT_GC_SWEEP
    elseif kind == "addon_spike" then return S.EVENT_ADDON_SPIKE
    elseif kind == "bw_stall" then return S.EVENT_BW_STALL
    end
    return 0
end

local function onReplayTooltip(chart, colIdx, timeLbl, val, bgVal, flags)
    local sampleCount = chart._lastSeriesCount or 0
    local dataIdx = colIdx - (chart.numCols - sampleCount)
    local bkt = (dataIdx >= 1 and dataIdx <= sampleCount) and replayBuckets[dataIdx] or nil
    local tagStr = ""
    if bkt then
        if bkt.inCombat == 1 then tagStr = tagStr .. " [Combat]" end
        if bkt.bgCapped == 1 then tagStr = tagStr .. " [BG Cap]" end
        if (bkt.groupSize or 1) > 1 then tagStr = tagStr .. string.format(" [Grp %d]", bkt.groupSize) end
    end

    local Kit = ns.uiKit
    GameTooltip:AddDoubleLine("Session Replay Snapshot", timeLbl .. tagStr, 0.30, 0.76, 0.98, 0.72, 0.80, 0.88)
    if not bkt then
        GameTooltip:AddDoubleLine(chart.header:GetText() or "Value", string.format("%.1f", val or 0), 0.78, 0.84, 0.90, 1, 1, 1)
        return
    end

    local fr, fg, fb = Kit.FpsColor(bkt.fps)
    local tr, tg, tb = Kit.FrameTimeColor(bkt.frameMs)
    local pr, pg, pb = Kit.PingColor(bkt.worldPing)
    local lr, lg, lb = Kit.LossColor(bkt.lossPct)
    local cr, cg, cb = Kit.CpuColor(bkt.addonCpuMs)
    local mr, mg, mb = Kit.MemColor(bkt.memMB)

    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Rendering", 1.0, 0.82, 0.28)
    GameTooltip:AddDoubleLine("FPS / 1% Low", string.format("%.1f / %.1f fps", bkt.fps, bkt.fps1Low), 0.76, 0.82, 0.88, fr, fg, fb)
    GameTooltip:AddDoubleLine("Frame Peak / Jitter", string.format("%.1f ms  (±%.2f ms)", bkt.frameMs, bkt.frameJitterMs), 0.76, 0.82, 0.88, tr, tg, tb)

    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Network", 1.0, 0.82, 0.28)
    GameTooltip:AddDoubleLine("World / Home Ping", string.format("%.0f / %.0f ms  (±%.1f)", bkt.worldPing, bkt.homePing, bkt.worldJitter), 0.76, 0.82, 0.88, pr, pg, pb)
    GameTooltip:AddDoubleLine("Net Loss / Instability", string.format("%.1f%%", bkt.lossPct), 0.76, 0.82, 0.88, lr, lg, lb)
    GameTooltip:AddDoubleLine("Bandwidth (In / Out)", string.format("%.1f / %.1f KB/s", bkt.bwIn, bkt.bwOut), 0.76, 0.82, 0.88, 1, 1, 1)

    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("CPU & UI Lua", 1.0, 0.82, 0.28)
    GameTooltip:AddDoubleLine("Addons / App CPU", string.format("%.2f ms / %.1f ms", bkt.addonCpuMs, bkt.appCpuMs), 0.76, 0.82, 0.88, cr, cg, cb)
    GameTooltip:AddDoubleLine("UI Lua / Alloc Churn", string.format("%.1f MB  (+%.0f KB/s)", bkt.memMB, bkt.gcRateKBs), 0.76, 0.82, 0.88, mr, mg, mb)

    local evStr = Kit.FormatEventFlags(flags or 0)
    if evStr then
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine("Incidents", evStr, 1.0, 0.78, 0.22, 1.0, 0.42, 0.42)
        local evs = replaySessionRef and replaySessionRef.events or nil
        if evs and #evs > 0 then
            local shown = 0
            for i = #evs, 1, -1 do
                local ev = evs[i]
                local et = ev.t or 0
                local inBucket = (bkt.isFirst and et >= 0 or et > bkt.tStart) and et <= bkt.tEnd
                if inBucket then
                    GameTooltip:AddLine(string.format("  [+%s] %s  %s", formatDuration(et), formatIncidentKind(ev.kind), formatSessionEventDetail(ev)), 0.95, 0.78, 0.52, true)
                    shown = shown + 1
                    if shown >= 3 then break end
                end
            end
        end
    end
end

local function refreshSessionReplay(sess)
    local Kit = ns.uiKit
    replaySessionRef = sess
    for k, btn in pairs(replayMetricButtons) do
        btn:SetActive(k == replayMetric)
    end

    local samples = sess and sess.samples or nil
    local total = samples and #samples or 0
    if total == 0 then
        replayChart._lastSeriesCount = 0
        replayChart.header:SetText("Session Replay (no samples yet)")
        Kit.UpdateAreaChartFromArrays(replayChart, replayVals, 0, Kit.SCALE_STEPS.fps, Kit.FpsColor, fmtReplaySummary, nil, nil, replayTimeLabels, "")
        return
    end

    local colIndex, bgColIndex, steps, colorFn, title, unit, aggMode
    if replayMetric == "fps" then
        colIndex, steps, colorFn, title, unit, aggMode = 2, Kit.SCALE_STEPS.fps, Kit.FpsColor, "Session FPS Replay", "fps", "min"
    elseif replayMetric == "frametime" then
        colIndex, steps, colorFn, title, unit, aggMode = 4, Kit.SCALE_STEPS.frametime, Kit.FrameTimeColor, "Session Frame Time Peak", "ms", "max"
    elseif replayMetric == "jitter" then
        colIndex, steps, colorFn, title, unit, aggMode = 16, Kit.SCALE_STEPS.jitter, Kit.JitterColor, "Session Frame Jitter", "ms", "max"
    elseif replayMetric == "ping" then
        colIndex, steps, colorFn, title, unit, aggMode = 6, Kit.SCALE_STEPS.ping, Kit.PingColor, "Session World Ping", "ms", "max"
    elseif replayMetric == "loss" then
        colIndex, steps, colorFn, title, unit, aggMode = 10, Kit.SCALE_STEPS.loss, Kit.LossColor, "Session Net Loss", "%", "max"
    elseif replayMetric == "bandwidth" then
        colIndex, steps, colorFn, title, unit, aggMode = 8, Kit.SCALE_STEPS.bandwidth, Kit.BwColor, "Session Bandwidth In", "KB/s", "max"
    elseif replayMetric == "cpu" then
        colIndex, bgColIndex, steps, colorFn, title, unit, aggMode = 11, 12, Kit.SCALE_STEPS.cpu, Kit.CpuColor, "Session CPU Addons / App", "ms", "max"
    elseif replayMetric == "churn" then
        colIndex, steps, colorFn, title, unit, aggMode = 17, Kit.SCALE_STEPS.gcRate, Kit.GcRateColor, "Session Lua Alloc Churn", "KB/s", "max"
    else
        colIndex, steps, colorFn, title, unit, aggMode = 13, Kit.SCALE_STEPS.memory, Kit.MemColor, "Session UI Lua Memory", "MB", "max"
    end

    local outCount = math.min(total, REPLAY_COLS)
    local useBg = bgColIndex ~= nil
    local prevTEnd = 0
    for b = 1, outCount do
        local s0 = math.floor(((b - 1) * total) / outCount) + 1
        local s1 = math.max(s0, math.floor((b * total) / outCount))
        local acc, bgAcc = nil, nil
        local bkt = replayBuckets[b]
        if not bkt then
            bkt = {}
            replayBuckets[b] = bkt
        end
        local fpsMin, fps1Min, frameMax, jitMax = nil, nil, 0, 0
        local wPingMax, hPingMax, wJitMax, lossMax = 0, 0, 0, 0
        local bwInMax, bwOutMax, cpuMax, appMax, memMax, gcMax = 0, 0, 0, 0, 0, 0
        local combatFlag, bgCapFlag, grpMax = 0, 0, 1
        local lastT = prevTEnd

        for k = s0, s1 do
            local row = samples[k]
            if row then
                local v = row[colIndex] or 0
                if aggMode == "min" then
                    if v > 0 and (acc == nil or v < acc) then acc = v end
                else
                    if acc == nil or v > acc then acc = v end
                end
                if useBg then
                    local bv = row[bgColIndex] or 0
                    if bgAcc == nil or bv > bgAcc then bgAcc = bv end
                end

                local rFps = row[2] or 0
                if rFps > 0 and (fpsMin == nil or rFps < fpsMin) then fpsMin = rFps end
                local r1L = row[3] or 0
                if r1L > 0 and (fps1Min == nil or r1L < fps1Min) then fps1Min = r1L end
                if (row[4] or 0) > frameMax then frameMax = row[4] or 0 end
                if (row[5] or 0) > hPingMax then hPingMax = row[5] or 0 end
                if (row[6] or 0) > wPingMax then wPingMax = row[6] or 0 end
                if (row[7] or 0) > wJitMax then wJitMax = row[7] or 0 end
                if (row[8] or 0) > bwInMax then bwInMax = row[8] or 0 end
                if (row[9] or 0) > bwOutMax then bwOutMax = row[9] or 0 end
                if (row[10] or 0) > lossMax then lossMax = row[10] or 0 end
                if (row[11] or 0) > cpuMax then cpuMax = row[11] or 0 end
                if (row[12] or 0) > appMax then appMax = row[12] or 0 end
                if (row[13] or 0) > memMax then memMax = row[13] or 0 end
                if row[14] == 1 then combatFlag = 1 end
                if (row[15] or 1) > grpMax then grpMax = row[15] or 1 end
                if (row[16] or 0) > jitMax then jitMax = row[16] or 0 end
                if (row[17] or 0) > gcMax then gcMax = row[17] or 0 end
                if row[18] == 1 then bgCapFlag = 1 end
                lastT = row[1] or lastT
            end
        end

        bkt.fps = fpsMin or 0
        bkt.fps1Low = fps1Min or 0
        bkt.frameMs = frameMax
        bkt.frameJitterMs = jitMax
        bkt.homePing = hPingMax
        bkt.worldPing = wPingMax
        bkt.worldJitter = wJitMax
        bkt.bwIn = bwInMax
        bkt.bwOut = bwOutMax
        bkt.lossPct = lossMax
        bkt.addonCpuMs = cpuMax
        bkt.appCpuMs = appMax
        bkt.memMB = memMax
        bkt.gcRateKBs = gcMax
        bkt.inCombat = combatFlag
        bkt.bgCapped = bgCapFlag
        bkt.groupSize = grpMax
        bkt.isFirst = (b == 1)
        bkt.tStart = (b == 1) and 0 or prevTEnd
        bkt.tEnd = lastT
        prevTEnd = lastT

        replayVals[b] = acc or 0
        if useBg then replayBgVals[b] = bgAcc or 0 end
        replayEvFlags[b] = 0
        replayTimeLabels[b] = "+" .. formatDuration(lastT)
    end

    -- Extend final bucket end to session duration so late recorded events map cleanly
    local dur = math.max(prevTEnd, (sess.endedAt or sess.startedAt or 0) - (sess.startedAt or 0))
    if outCount > 0 and replayBuckets[outCount] then
        replayBuckets[outCount].tEnd = dur
    end

    -- Map recorded session events onto replay bucket event markers (guard against non-monotonic clocks)
    local evs = sess.events
    if evs and #evs > 0 and ns.stats and ns.stats.HasEventFlag then
        local bIdx = 1
        local prevEt = -1
        for i = 1, #evs do
            local ev = evs[i]
            local flag = eventKindToFlag(ev.kind)
            if flag > 0 then
                local et = ev.t or 0
                if et < prevEt then
                    bIdx = 1
                end
                prevEt = et
                while bIdx < outCount and replayBuckets[bIdx].tEnd < et do
                    bIdx = bIdx + 1
                end
                if bIdx <= outCount and not ns.stats.HasEventFlag(replayEvFlags[bIdx], flag) then
                    replayEvFlags[bIdx] = replayEvFlags[bIdx] + flag
                end
            end
        end
    end

    replayChart._lastSeriesCount = outCount
    replayChart.ignoreZeroMin = (replayMetric == "fps" or replayMetric == "ping" or replayMetric == "memory")
    replayChart.header:SetText(title)
    Kit.UpdateAreaChartFromArrays(
        replayChart, replayVals, outCount, steps, colorFn, fmtReplaySummary,
        useBg and replayBgVals or nil, replayEvFlags, replayTimeLabels, unit
    )
end

local function refreshSessionDetail()
    local Kit = ns.uiKit
    local sessions = (ns.db and ns.db.sessions) or {}
    local sess = selectedSessionIdx and sessions[selectedSessionIdx] or nil
    if not sess then
        sessionDetailTitle:SetText("No session selected")
        sessionSummaryText:SetText("Start playing with recording enabled to capture session stats.")
        sessionEventsText:SetText("")
        refreshSessionReplay(nil)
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
    local env = sess.environment or {}
    local n = math.max(1, s.sampleCount or 0)
    local wn = math.max(1, s.worldPingCount or n)
    local avgFps = (s.fpsSum or 0) / n
    local avgWorld = (s.worldPingSum or 0) / wn
    local avgHome = (s.homePingSum or 0) / n

    local topOffender = (sess.topSpikeAddons and sess.topSpikeAddons[1]) or nil
    local topSessCpu = (sess.topSessionCpuAddons and sess.topSessionCpuAddons[1]) or (sess.topCpuAddons and sess.topCpuAddons[1]) or nil
    local topMem = (sess.topMemAddons and sess.topMemAddons[1]) or nil

    local topParts = {}
    if topOffender then
        table.insert(topParts, string.format("Stut %s (%dx>10, %.0fms)", topOffender.name:sub(1, 12), topOffender.over10 or 0, topOffender.peakMs or 0))
    else
        table.insert(topParts, "Stut None")
    end
    if topSessCpu then
        table.insert(topParts, string.format("CPU %s (%.2fms)", topSessCpu.name:sub(1, 12), topSessCpu.sessionMs or topSessCpu.ms or 0))
    end
    if topMem and (topMem.kb or 0) > 0 then
        table.insert(topParts, string.format("Mem %s (%.0fMB)", topMem.name:sub(1, 11), (topMem.kb or 0) / 1024))
    end

    local fgMinStr = s.fgFpsMin and string.format(" (FG %s)", tostring(s.fgFpsMin)) or ""
    local ipStr = string.format("%s/%s", tostring(s.ipHome or "?"), tostring(s.ipWorld or "?"))
    local nagleStr = env.disableServerNagle == "1" and "Off" or (env.disableServerNagle == "0" and "On" or "?")
    local lines = {
        string.format("|cff8fa2b8FPS:|r min %s%s / avg %.1f / max %s   |cff8fa2b81%%L:|r %s   |cff8fa2b8Samples:|r %d", tostring(s.fpsMin or "-"), fgMinStr, avgFps, tostring(s.fpsMax or "-"), tostring(s.fps1LowMin or "-"), sess.samples and #sess.samples or 0),
        string.format("|cff8fa2b8Frame:|r pk %s ms / jit ±%s ms   |cff8fa2b8Frz/Stut:|r %d / %d   |cff8fa2b8Addon Spk:|r %d", tostring(s.frameMsMax or 0), tostring(s.frameJitterMaxMs or 0), s.freezeCount or 0, s.stutterCount or 0, s.addonSpikeCount or 0),
        string.format("|cff8fa2b8Ping:|r W %s/%.0f/%s ms (H %.0f, ±%s)   |cff8fa2b8Loss:|r %s%%   |cff8fa2b8Spk/Stall:|r %d/%d", tostring(s.worldPingMin or "-"), avgWorld, tostring(s.worldPingMax or "-"), avgHome, tostring(s.jitterMax or 0), tostring(s.lossMaxPct or 0), s.pingSpikeCount or 0, s.bwStallTicks or 0),
        string.format("|cff8fa2b8BW/Net:|r pk %.1f in / %.1f out KB/s [%s]   |cff8fa2b8Env:|r %s %s  Nagle %s SQW %s", s.bwInMax or 0, s.bwOutMax or 0, ipStr, tostring(env.gxApi or "?"), tostring(env.physicalRes or "?"), nagleStr, tostring(env.spellQueueWindow or "?")),
        string.format("|cff8fa2b8CPU/Lua:|r add %s / app %s ms   |cff8fa2b8Lua:|r %s (+%sK/s, %d GC)", tostring(s.addonCpuMaxMs or 0), tostring(s.appCpuMaxMs or 0), Kit.FormatMemory(s.memMaxKB or 0), tostring(s.gcRateMaxKBs or 0), s.gcSweepCount or 0),
        "|cff8fa2b8Top:|r " .. table.concat(topParts, "  |  "),
    }
    sessionSummaryText:SetText(table.concat(lines, "\n"))

    refreshSessionReplay(sess)

    local evs = sess.events or {}
    if #evs == 0 then
        sessionEventsText:SetText("|cff6c7a8cNo freezes, stutters, ping spikes, GC sweeps, or addon spikes recorded.|r")
    else
        local evLines = {}
        local startIdx = math.max(1, #evs - 11)
        for i = #evs, startIdx, -1 do
            local ev = evs[i]
            table.insert(evLines, string.format("|cff6b7d94[+%s]|r %s  %s", formatDuration(ev.t), formatIncidentKind(ev.kind), formatSessionEventDetail(ev)))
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

    local maxOffset = math.max(0, count - SESSION_LIST_SLOTS)
    if sessionScrollOffset > maxOffset then
        sessionScrollOffset = maxOffset
    elseif sessionScrollOffset < 0 then
        sessionScrollOffset = 0
    end

    for slot = 1, SESSION_LIST_SLOTS do
        local btn = sessionButtons[slot]
        local idx = count - sessionScrollOffset - (slot - 1)
        local sess = idx >= 1 and sessions[idx] or nil
        if sess then
            local dur = (sess.endedAt or sess.startedAt or 0) - (sess.startedAt or 0)
            local ts = sess.startedAt and date("%m/%d %H:%M", sess.startedAt) or "?"
            local liveTag = (sess == active) and "|cff42e080*|r " or ""
            btn.label:SetText(string.format("%s%s  %s (%s)", liveTag, ts, tostring(sess.startZone or "?"):sub(1, 15), formatDuration(dur)))
            btn.sessionIdx = idx
            btn:SetActive(idx == selectedSessionIdx)
            btn:Show()
        else
            btn:Hide()
        end
    end

    local showPaging = count > SESSION_LIST_SLOTS
    if sessionPrevBtn then sessionPrevBtn:SetShown(showPaging) end
    if sessionNextBtn then sessionNextBtn:SetShown(showPaging) end
    if sessionPageText then
        if showPaging then
            local firstVis = sessionScrollOffset + 1
            local lastVis = math.min(count, sessionScrollOffset + SESSION_LIST_SLOTS)
            sessionPageText:SetText(string.format("%d-%d/%d", firstVis, lastVis, count))
            sessionPageText:Show()
        else
            sessionPageText:Hide()
        end
    end

    refreshSessionDetail()
end

-- ============================================================================
-- TAB 4: SETTINGS & API AUDIT
-- ============================================================================

local function refreshSettingsAndAudit()
    if not ns.db then return end
    for _, item in ipairs(settingsChecks) do
        item.btn:SetActive(item.getter())
        item.btn.label:SetText(item.getter() and "ON" or "OFF")
    end
    local curPoll = ns.db.sampleInterval or 1.0
    for val, btn in pairs(pollButtons) do
        btn:SetActive(math.abs(curPoll - val) < 0.01)
    end
    local curHist = ns.db.longHistorySize or 300
    for val, btn in pairs(historyButtons) do
        btn:SetActive(curHist == val)
        local spanLbl = formatCompactSpan(val * curPoll)
        btn.label:SetText(spanLbl)
        btn.tooltipText = string.format("Keep %d Diagnostics samples (%s at %.2gs polling)", val, spanLbl, curPoll)
        btn.tooltipSubText = "View this history using the Full zoom button on the Dashboard Diagnostics tab."
    end
    if historySummaryText then
        local fullBucket = math.max(1, math.ceil(curHist / DIAG_COLS))
        local midBucket = math.min(fullBucket, math.max(1, math.floor(fullBucket / 2)))
        local hudSpan = formatCompactSpan(60 * curPoll)
        local nearS = formatCompactSpan(DIAG_COLS * curPoll)
        local midS = formatCompactSpan(DIAG_COLS * midBucket * curPoll)
        local fullS = formatCompactSpan(DIAG_COLS * fullBucket * curPoll)
        historySummaryText:SetText(string.format("HUD: %s  |  Dashboard Full view: %s (%s / %s / %s)", hudSpan, fullS, nearS, midS, fullS))
    end
    local curMaxSess = (ns.db.recorder and ns.db.recorder.maxSessions) or 20
    for val, btn in pairs(maxSessionButtons) do
        btn:SetActive(curMaxSess == val)
    end
    scaleValText:SetText(string.format("%.2fx", ns.db.scale or 1.0))
    local bgAlpha = ns.db.bgAlpha
    if bgAlpha == nil then bgAlpha = 0.84 end
    alphaValText:SetText(string.format("%d%%", math.floor(bgAlpha * 100 + 0.5)))
    if alphaSlider then
        alphaSlider:SetSliderValue(bgAlpha)
    end

    local liveAudit = ns.stats and ns.stats.apiAudit
    local audit = (liveAudit and next(liveAudit)) and liveAudit or (ns.db and ns.db.apiAudit) or {}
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

-- ============================================================================
-- TAB SWITCHING & BUILD
-- ============================================================================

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
    if diagSyncGroup then
        diagSyncGroup:Clear()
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
    local memBefore = dbg and collectgarbage("count") or nil
    if activeTab == "diagnostics" then
        refreshDiagnostics()
    elseif activeTab == "addons" then
        refreshAddons()
    elseif activeTab == "sessions" then
        refreshSessions()
    elseif activeTab == "settings" then
        refreshSettingsAndAudit()
    end
    if dbg then
        local memAfter = collectgarbage("count") or memBefore
        ns.DebugRecord("dashboardRefresh", ns.DebugNowMs() - t0, math.max(0, memAfter - memBefore))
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
    frame:SetScript("OnHide", function()
        if diagSyncGroup then
            diagSyncGroup:Clear()
        end
        if GameTooltip and GameTooltip:IsShown() then
            local owner = GameTooltip:GetOwner()
            while owner do
                if owner == frame then
                    GameTooltip:Hide()
                    break
                end
                owner = owner.GetParent and owner:GetParent() or nil
            end
        end
    end)
    Kit.ApplyFlatBackdrop(frame, Kit.COLORS.bg, Kit.COLORS.border, 0.95)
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
    title:SetText("PerfScope Diagnostics Dashboard")

    local ver = hdr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ver:SetPoint("LEFT", title, "RIGHT", 8, 0)
    ver:SetTextColor(Kit.COLORS.muted[1], Kit.COLORS.muted[2], Kit.COLORS.muted[3])
    ver:SetText("v" .. ns.version)

    local close = Kit.CreateButton(hdr, 22, 18, "X", function() frame:Hide() end, "Close Dashboard")
    close:SetPoint("RIGHT", hdr, "RIGHT", -6, 0)

    -- Tab bar
    local tabs = {
        { key = "diagnostics", label = "Diagnostics" },
        { key = "addons",      label = "Top Addons" },
        { key = "sessions",    label = "Sessions" },
        { key = "settings",    label = "Settings & API" },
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
    -- TAB 1: HEALTH & ALL-9 SYNCHRONIZED DIAGNOSTICS (3x3 GRID)
    -- ------------------------------------------------------------------------
    do
        local p = tabPanels.diagnostics
        local hGap = 6
        local hCardW = math.floor((innerW - hGap * 3) / 4)
        local hKeys = { "rendering", "network", "addons", "memory" }
        for idx, k in ipairs(hKeys) do
            local card = createHealthCard(p, hCardW, 54)
            card:SetPoint("TOPLEFT", p, "TOPLEFT", (idx - 1) * (hCardW + hGap), 0)
            healthCards[k] = card
        end

        -- Toolbar row (hint left + timeframe pills right)
        local barY = -60
        diagHintText = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        diagHintText:SetPoint("TOPLEFT", p, "TOPLEFT", 2, barY - 3)
        diagHintText:SetTextColor(Kit.COLORS.muted[1], Kit.COLORS.muted[2], Kit.COLORS.muted[3])
        Kit.SetFontSize(diagHintText, 9.5, "")
        diagHintText:SetText("All 9 Synchronized Timelines  |cff607286(hover any chart to scrub synced)|r")

        local rangeSpecs = {
            { key = "near", label = "1m",  w = 54 },
            { key = "mid",  label = "2m",  w = 54 },
            { key = "full", label = "5m",  w = 58 },
        }
        local rx = 0
        for idx = #rangeSpecs, 1, -1 do
            local rs = rangeSpecs[idx]
            local rk = rs.key
            local btn = Kit.CreateButton(p, rs.w, 18, rs.label, function()
                diagRange = rk
                if diagSyncGroup then diagSyncGroup:Clear() end
                refreshDiagnostics()
            end)
            btn:SetPoint("TOPRIGHT", p, "TOPRIGHT", -rx, barY)
            diagRangeButtons[rk] = btn
            rx = rx + rs.w + 4
        end

        -- 2-Column Synchronized Interactive Chart Grid (9 wider charts + Incident Feed in slot 10)
        diagSyncGroup = Kit.CreateCrosshairGroup(onDiagSyncTooltip)
        local colGap = 12
        local rowGap = 6
        local chartW = math.floor((innerW - colGap) / 2)
        local chartPlotH = 64
        local chartTotalH = 14 + chartPlotH + 2
        local gridSpecs = {
            { title = "FPS",          dual = false, ignoreZero = true  },
            { title = "Frame Time",   dual = false, ignoreZero = false },
            { title = "Frame Jitter", dual = false, ignoreZero = false },
            { title = "World Ping",   dual = false, ignoreZero = true  },
            { title = "Net Loss",     dual = false, ignoreZero = false },
            { title = "Bandwidth In", dual = false, ignoreZero = false },
            { title = "CPU (ms)",     dual = true,  ignoreZero = false },
            { title = "UI Lua Mem",   dual = false, ignoreZero = true  },
            { title = "Lua Churn",    dual = false, ignoreZero = false },
        }
        for i, spec in ipairs(gridSpecs) do
            local rowIdx = math.floor((i - 1) / 2)
            local colIdx = (i - 1) % 2
            local chart = Kit.CreateAreaChart(p, chartW, chartPlotH, spec.title, DIAG_COLS, spec.dual, { axisW = 30 })
            chart.ignoreZeroMin = spec.ignoreZero
            chart:SetPoint("TOPLEFT", p, "TOPLEFT", colIdx * (chartW + colGap), -84 - rowIdx * (chartTotalH + rowGap))
            diagSyncGroup:Add(chart)
            diagCharts[i] = chart
        end

        -- Live Incident Feed card in Row 5 Right (balances the 2x5 grid beside Lua Churn) + Clear Alerts button
        local incBox = createSectionCard(p, chartW, chartTotalH, "Recent Problems & Events (5m Auto-Clear)")
        incBox:SetPoint("TOPLEFT", p, "TOPLEFT", chartW + colGap, -84 - 4 * (chartTotalH + rowGap))

        clearIncBtn = Kit.CreateButton(incBox, 46, 15, "Clear", function()
            if ns.stats and ns.stats.ClearAlerts then
                ns.stats.ClearAlerts()
            end
            refreshDiagnostics()
            if ns.ui and ns.ui.Refresh then
                ns.ui.Refresh(ns.stats.current)
            end
        end, "Clear recent incidents and dismiss active health alerts (keeps live charts & saved sessions)")
        clearIncBtn:SetPoint("TOPRIGHT", incBox, "TOPRIGHT", -6, -4)
        Kit.SetFontSize(clearIncBtn.label, 8.5, "")
        clearIncBtn:Hide()

        incidentText = incBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        incidentText:SetPoint("TOPLEFT", incBox, "TOPLEFT", 8, -21)
        incidentText:SetWidth(chartW - 16)
        incidentText:SetHeight(chartTotalH - 25)
        incidentText:SetJustifyH("LEFT")
        incidentText:SetJustifyV("TOP")
        incidentText:SetSpacing(2.5)
        Kit.SetFontSize(incidentText, 8.8, "")

        -- Compact System Footer strip
        envFooterFrame = CreateFrame("Frame", nil, p, template)
        envFooterFrame:SetSize(innerW, 20)
        envFooterFrame:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 0, 0)
        Kit.ApplyFlatBackdrop(envFooterFrame, Kit.COLORS.plotBg, Kit.COLORS.cardBorder)
        envFooterFrame:EnableMouse(true)

        envFooterText = envFooterFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        envFooterText:SetPoint("LEFT", envFooterFrame, "LEFT", 8, 0)
        envFooterText:SetPoint("RIGHT", envFooterFrame, "RIGHT", -8, 0)
        envFooterText:SetJustifyH("LEFT")
        envFooterText:SetWordWrap(false)
        Kit.SetFontSize(envFooterText, 8.5, "")

        envFooterFrame:SetScript("OnEnter", function(self)
            local env = ns.stats and ns.stats.environment or {}
            local cur = ns.stats and ns.stats.current or {}
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:ClearLines()
            GameTooltip:AddLine("System, Hardware & Network Context", 0.30, 0.76, 0.98)
            GameTooltip:AddDoubleLine("Client / Build", string.format("%s (%s) IF:%s", tostring(env.clientVersion or "?"), tostring(env.buildNumber or "?"), tostring(env.interfaceVersion or "?")), 0.78, 0.84, 0.90, 1, 1, 1)
            GameTooltip:AddDoubleLine("GPU / API / Res", string.format("%s | %s | %s", tostring(env.gxAdapter or "System Default"), tostring(env.gxApi or "?"), tostring(env.physicalRes or "?")), 0.78, 0.84, 0.90, 1, 1, 1)
            GameTooltip:AddDoubleLine("Zone / Context", string.format("%s | %s | Group %d", tostring(cur.zone or "?"), cur.inCombat and "In Combat" or "Idle", cur.groupSize or 1), 0.78, 0.84, 0.90, 1, 1, 1)
            GameTooltip:AddDoubleLine("Network CVars", string.format("%s/%s | Nagle=%s | SQW=%s", tostring(cur.homeIpType or "?"), tostring(cur.worldIpType or "?"), env.disableServerNagle == "1" and "Off" or "On", tostring(env.spellQueueWindow or "?")), 0.78, 0.84, 0.90, 1, 1, 1)
            GameTooltip:Show()
        end)
        envFooterFrame:SetScript("OnLeave", function(self)
            if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
        end)
        envFooterFrame:SetScript("OnHide", function(self)
            if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
        end)
    end

    -- ------------------------------------------------------------------------
    -- TAB 2: TOP ADDONS
    -- ------------------------------------------------------------------------
    do
        local p = tabPanels.addons
        local colW = math.floor((innerW - 10) / 2)

        local cpuCard = createSectionCard(p, colW, 500, "Top 10 Addons by CPU (Hover for Spikes)")
        cpuCard:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)

        local sortSpecs = {
            { key = "recent",  label = "Recent",  tip = "Sort by Recent Average CPU (ms)" },
            { key = "session", label = "Session", tip = "Sort by Session Average CPU (ms)" },
            { key = "peak",    label = "Peak",    tip = "Sort by All-Time Peak Frame CPU (ms)" },
            { key = "spikes",  label = ">10ms",   tip = "Sort by Count of Frames Over 10ms" },
        }
        local sortGap = 4
        local sortW = math.floor((colW - 14 - (sortGap * (#sortSpecs - 1))) / #sortSpecs)
        for idx, s in ipairs(sortSpecs) do
            local modeKey = s.key
            local btn = Kit.CreateButton(cpuCard, sortW, 18, s.label, function()
                cpuSortMode = modeKey
                refreshAddons()
            end, s.tip)
            btn:SetPoint("TOPLEFT", cpuCard, "TOPLEFT", 7 + (idx - 1) * (sortW + sortGap), -24)
            Kit.SetFontSize(btn.label, 9, "")
            cpuSortButtons[modeKey] = btn
        end

        local memCard = createSectionCard(p, colW, 500, "Top 10 Addons by Memory")
        memCard:SetPoint("TOPLEFT", cpuCard, "TOPRIGHT", 10, 0)

        for i = 1, 10 do
            local cb = createDetailsBar(cpuCard, colW - 14, Kit.COLORS.good)
            cb:SetPoint("TOPLEFT", cpuCard, "TOPLEFT", 7, -50 - (i - 1) * 43)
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
            cb:SetScript("OnHide", function(self)
                if GameTooltip:IsOwned(self) then
                    GameTooltip:Hide()
                end
            end)
            cpuBars[i] = cb

            local mb = createDetailsBar(memCard, colW - 14, Kit.COLORS.accent)
            mb:SetPoint("TOPLEFT", memCard, "TOPLEFT", 7, -30 - (i - 1) * 45)
            memBars[i] = mb
        end

        local refreshBtn = Kit.CreateButton(p, 110, 22, "Refresh Now", function()
            ns.stats.RefreshAddonBreakdown(true)
            refreshAddons()
        end)
        refreshBtn:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)
    end

    -- ------------------------------------------------------------------------
    -- TAB 3: RECORDED SESSIONS & INTERACTIVE REPLAY
    -- ------------------------------------------------------------------------
    do
        local p = tabPanels.sessions
        local listW = 240
        local detailW = innerW - listW - 10

        local listBox = createSectionCard(p, listW, 500, "Saved Sessions")
        listBox:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)
        listBox:EnableMouseWheel(true)
        listBox:SetScript("OnMouseWheel", function(_, delta)
            local sessions = (ns.db and ns.db.sessions) or {}
            local maxOffset = math.max(0, #sessions - SESSION_LIST_SLOTS)
            local nextOff = math.max(0, math.min(maxOffset, sessionScrollOffset - (delta * 3)))
            if nextOff ~= sessionScrollOffset then
                sessionScrollOffset = nextOff
                refreshSessions()
            end
        end)

        sessionNextBtn = Kit.CreateButton(listBox, 16, 15, ">", function()
            local sessions = (ns.db and ns.db.sessions) or {}
            local maxOffset = math.max(0, #sessions - SESSION_LIST_SLOTS)
            sessionScrollOffset = math.min(maxOffset, sessionScrollOffset + SESSION_LIST_SLOTS)
            refreshSessions()
        end, "Older sessions")
        sessionNextBtn:SetPoint("TOPRIGHT", listBox, "TOPRIGHT", -6, -4)
        Kit.SetFontSize(sessionNextBtn.label, 8.5, "")
        sessionNextBtn:Hide()

        sessionPrevBtn = Kit.CreateButton(listBox, 16, 15, "<", function()
            sessionScrollOffset = math.max(0, sessionScrollOffset - SESSION_LIST_SLOTS)
            refreshSessions()
        end, "Newer sessions")
        sessionPrevBtn:SetPoint("RIGHT", sessionNextBtn, "LEFT", -2, 0)
        Kit.SetFontSize(sessionPrevBtn.label, 8.5, "")
        sessionPrevBtn:Hide()

        sessionPageText = listBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        sessionPageText:SetPoint("RIGHT", sessionPrevBtn, "LEFT", -5, 0)
        sessionPageText:SetTextColor(Kit.COLORS.muted[1], Kit.COLORS.muted[2], Kit.COLORS.muted[3])
        Kit.SetFontSize(sessionPageText, 8.5, "")
        sessionPageText:Hide()

        for i = 1, SESSION_LIST_SLOTS do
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

        local detailBox = createSectionCard(p, detailW, 500, nil)
        detailBox:SetPoint("TOPLEFT", listBox, "TOPRIGHT", 10, 0)

        sessionDetailTitle = detailBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        sessionDetailTitle:SetPoint("TOPLEFT", detailBox, "TOPLEFT", 10, -8)
        sessionDetailTitle:SetWidth(detailW - 20)
        sessionDetailTitle:SetWordWrap(false)
        sessionDetailTitle:SetJustifyH("LEFT")
        Kit.SetFontSize(sessionDetailTitle, 10.5, "")

        sessionSummaryText = detailBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        sessionSummaryText:SetPoint("TOPLEFT", sessionDetailTitle, "BOTTOMLEFT", 0, -5)
        sessionSummaryText:SetWidth(detailW - 20)
        sessionSummaryText:SetJustifyH("LEFT")
        sessionSummaryText:SetSpacing(2.8)
        Kit.SetFontSize(sessionSummaryText, 9.0, "")

        -- All 9 replay metric pills (matching the 9 Diagnostics timelines)
        local rSpecs = {
            { key = "fps",       label = "FPS" },
            { key = "frametime", label = "Frame" },
            { key = "jitter",    label = "Jitter" },
            { key = "ping",      label = "Ping" },
            { key = "loss",      label = "Loss" },
            { key = "bandwidth", label = "BW" },
            { key = "cpu",       label = "CPU" },
            { key = "memory",    label = "Lua" },
            { key = "churn",     label = "Churn" },
        }
        local rGap = 3
        local rBtnW = math.floor((detailW - 20 - rGap * (#rSpecs - 1)) / #rSpecs)
        for idx, rs in ipairs(rSpecs) do
            local rk = rs.key
            local btn = Kit.CreateButton(detailBox, rBtnW, 18, rs.label, function()
                replayMetric = rk
                refreshSessionDetail()
            end)
            btn:SetPoint("TOPLEFT", detailBox, "TOPLEFT", 10 + (idx - 1) * (rBtnW + rGap), -114)
            Kit.SetFontSize(btn.label, 8.8, "")
            replayMetricButtons[rk] = btn
        end

        replayChart = Kit.CreateAreaChart(detailBox, detailW - 20, 114, "Session FPS Replay", REPLAY_COLS, true, {
            axisW = 30,
            customTooltipFn = onReplayTooltip,
        })
        replayChart:SetPoint("TOPLEFT", detailBox, "TOPLEFT", 10, -136)

        local evTitle = detailBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        evTitle:SetPoint("TOPLEFT", detailBox, "TOPLEFT", 10, -274)
        evTitle:SetTextColor(Kit.COLORS.accent[1], Kit.COLORS.accent[2], Kit.COLORS.accent[3])
        Kit.SetFontSize(evTitle, 9.5, "")
        evTitle:SetText("Recorded Incidents & Events  |cff607286(hover chart for full snapshot)|r")

        sessionEventsText = detailBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        sessionEventsText:SetPoint("TOPLEFT", evTitle, "BOTTOMLEFT", 0, -5)
        sessionEventsText:SetWidth(detailW - 20)
        sessionEventsText:SetJustifyH("LEFT")
        sessionEventsText:SetSpacing(3)
        Kit.SetFontSize(sessionEventsText, 9.5, "")

        local startBtn = Kit.CreateButton(p, 130, 22, "Start New Session", function()
            ns.recorder.StartSession()
            sessionScrollOffset = 0
            selectedSessionIdx = #ns.db.sessions
            ns.ui.Refresh(ns.stats.current)
            refreshSessions()
            ns.Print("Started a new recorded session (2s snapshots).")
        end, "Save current session (if active) and start a fresh 2s recorded session")
        startBtn:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 0, 0)

        local stopBtn = Kit.CreateButton(p, 118, 22, "Stop & Save", function()
            local saved, samples, dur = ns.recorder.StopSession()
            ns.ui.Refresh(ns.stats.current)
            refreshSessions()
            if saved then
                ns.Print(string.format("Saved session (%s, %d samples).", formatDuration(dur), samples))
            else
                ns.Print("Stopped session recording.")
            end
        end, "Stop recording and finalize the current session")
        stopBtn:SetPoint("LEFT", startBtn, "RIGHT", 6, 0)

        local clearBtn = Kit.CreateButton(p, 115, 22, "Clear All Sessions", function()
            ns.recorder.ClearSessions()
            sessionScrollOffset = 0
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
        local leftW = 340
        local rightW = innerW - leftW - 10

        local cfgBox = createSectionCard(p, leftW, 528, "HUD & Recording Settings")
        cfgBox:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)

        local function addToggleRow(idx, label, getter, setter)
            local y = -24 - (idx - 1) * 21
            local fs = cfgBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            fs:SetPoint("TOPLEFT", cfgBox, "TOPLEFT", 12, y - 3)
            fs:SetTextColor(Kit.COLORS.text[1], Kit.COLORS.text[2], Kit.COLORS.text[3])
            Kit.SetFontSize(fs, 9.5, "")
            fs:SetText(label)

            local btn = Kit.CreateButton(cfgBox, 46, 17, "ON", function()
                setter(not getter())
                ns.ui.ApplyLayout()
                ns.ui.Refresh(ns.stats.current)
                refreshSettingsAndAudit()
            end)
            btn:SetPoint("TOPRIGHT", cfgBox, "TOPRIGHT", -12, y)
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

        local function addPillRow(y, label, options, storeMap, onSelect)
            local lbl = cfgBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            lbl:SetPoint("TOPLEFT", cfgBox, "TOPLEFT", 12, y - 3)
            lbl:SetTextColor(Kit.COLORS.text[1], Kit.COLORS.text[2], Kit.COLORS.text[3])
            Kit.SetFontSize(lbl, 9.5, "")
            lbl:SetText(label)

            local rx = 12
            for idx = #options, 1, -1 do
                local opt = options[idx]
                local val = opt.val
                local btn = Kit.CreateButton(cfgBox, opt.w or 40, 17, opt.label, function()
                    onSelect(val)
                    refreshSettingsAndAudit()
                end, opt.tip)
                btn:SetPoint("TOPRIGHT", cfgBox, "TOPRIGHT", -rx, y)
                Kit.SetFontSize(btn.label, 9, "")
                storeMap[val] = btn
                rx = rx + (opt.w or 40) + 3
            end
        end

        addPillRow(-262, "Poll Rate", {
            { val = 0.1, label = "0.1s", w = 34, tip = "Sample every 0.1 seconds (10 Hz ultra-high resolution)" },
            { val = 0.5, label = "0.5s", w = 34, tip = "Sample every 0.5 seconds (higher resolution)" },
            { val = 1.0, label = "1s",   w = 28, tip = "Sample every 1 second (default)" },
            { val = 2.0, label = "2s",   w = 28, tip = "Sample every 2 seconds (lower overhead)" },
            { val = 5.0, label = "5s",   w = 28, tip = "Sample every 5 seconds (minimal overhead)" },
        }, pollButtons, function(val)
            ns.db.sampleInterval = val
            ns.ui.ApplyLayout()
            ns.ui.Refresh(ns.stats.current)
        end)

        addPillRow(-285, "Diag History", {
            { val = 300,  label = "5m",  w = 38, tip = "Keep 300 Diagnostics ticks" },
            { val = 600,  label = "10m", w = 38, tip = "Keep 600 Diagnostics ticks" },
            { val = 900,  label = "15m", w = 38, tip = "Keep 900 Diagnostics ticks" },
            { val = 1800, label = "30m", w = 40, tip = "Keep 1800 Diagnostics ticks" },
        }, historyButtons, function(val)
            ns.stats.SetLongHistorySize(val)
        end)

        historySummaryText = cfgBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        historySummaryText:SetPoint("TOPLEFT", cfgBox, "TOPLEFT", 12, -306)
        historySummaryText:SetWidth(leftW - 24)
        historySummaryText:SetJustifyH("LEFT")
        historySummaryText:SetWordWrap(false)
        historySummaryText:SetTextColor(Kit.COLORS.muted[1], Kit.COLORS.muted[2], Kit.COLORS.muted[3])
        Kit.SetFontSize(historySummaryText, 8.5, "")

        addPillRow(-326, "Saved Sessions", {
            { val = 5,  label = "5",  w = 34, tip = "Keep up to 5 recorded sessions in SavedVariables" },
            { val = 10, label = "10", w = 34, tip = "Keep up to 10 recorded sessions in SavedVariables" },
            { val = 20, label = "20", w = 34, tip = "Keep up to 20 recorded sessions (default)" },
            { val = 50, label = "50", w = 34, tip = "Keep up to 50 recorded sessions in SavedVariables" },
        }, maxSessionButtons, function(val)
            ns.db.recorder.maxSessions = val
            if ns.recorder and ns.recorder.PruneSessions then
                ns.recorder.PruneSessions()
            end
        end)

        -- Scale stepper
        local scaleLbl = cfgBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        scaleLbl:SetPoint("TOPLEFT", cfgBox, "TOPLEFT", 12, -353)
        Kit.SetFontSize(scaleLbl, 9.5, "")
        scaleLbl:SetText("HUD Scale")

        local scalePlus = Kit.CreateButton(cfgBox, 22, 17, "+", function()
            ns.db.scale = math.min(2.0, math.floor((ns.db.scale + 0.05) * 100 + 0.5) / 100)
            ns.ui.ApplyLayout()
            refreshSettingsAndAudit()
        end)
        scalePlus:SetPoint("TOPRIGHT", cfgBox, "TOPRIGHT", -12, -350)

        scaleValText = cfgBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        scaleValText:SetPoint("RIGHT", scalePlus, "LEFT", -6, 0)
        Kit.SetFontSize(scaleValText, 9.5, "")

        local scaleMinus = Kit.CreateButton(cfgBox, 22, 17, "-", function()
            ns.db.scale = math.max(0.6, math.floor((ns.db.scale - 0.05) * 100 + 0.5) / 100)
            ns.ui.ApplyLayout()
            refreshSettingsAndAudit()
        end)
        scaleMinus:SetPoint("RIGHT", scaleValText, "LEFT", -6, 0)

        -- Background opacity slider (0% - 100%, live drag + mouse wheel)
        local alphaLbl = cfgBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        alphaLbl:SetPoint("TOPLEFT", cfgBox, "TOPLEFT", 12, -376)
        Kit.SetFontSize(alphaLbl, 9.5, "")
        alphaLbl:SetText("HUD Opacity")

        alphaValText = cfgBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        alphaValText:SetPoint("TOPRIGHT", cfgBox, "TOPRIGHT", -12, -376)
        alphaValText:SetJustifyH("RIGHT")
        alphaValText:SetTextColor(Kit.COLORS.accent[1], Kit.COLORS.accent[2], Kit.COLORS.accent[3])
        Kit.SetFontSize(alphaValText, 9.5, "")

        alphaSlider = Kit.CreateSlider(cfgBox, leftW - 24, 0.0, 1.0, 0.01, function(val)
            local rounded = math.floor(val * 100 + 0.5) / 100
            ns.db.bgAlpha = rounded
            alphaValText:SetText(string.format("%d%%", math.floor(rounded * 100 + 0.5)))
            ns.ui.ApplyLayout()
        end)
        alphaSlider:SetPoint("TOPLEFT", cfgBox, "TOPLEFT", 12, -392)

        local resetBtn = Kit.CreateButton(cfgBox, leftW - 24, 22, "Reset HUD Position & Defaults", function()
            ns.stats.ResetCounters()
            ns.probe.Reset()
            ns.ResetConfig()
            refreshSettingsAndAudit()
        end)
        resetBtn:SetPoint("BOTTOMLEFT", cfgBox, "BOTTOMLEFT", 12, 10)

        -- Right column: Live API Audit & Self-Diagnostics
        local apiBox = createSectionCard(p, rightW, 528, "API Audit & Self-Diagnostics")
        apiBox:SetPoint("TOPLEFT", cfgBox, "TOPRIGHT", 10, 0)

        auditText = apiBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        auditText:SetPoint("TOPLEFT", apiBox, "TOPLEFT", 12, -26)
        auditText:SetWidth(rightW - 24)
        auditText:SetHeight(430)
        auditText:SetJustifyH("LEFT")
        auditText:SetJustifyV("TOP")
        auditText:SetSpacing(5)
        Kit.SetFontSize(auditText, 9.5, "")

        debugToggleBtn = Kit.CreateButton(apiBox, rightW - 24, 22, "Debug Timing: OFF", function()
            ns.db.debug = not ns.db.debug
            if ns.db.debug then
                ns.DebugClear()
            end
            refreshSettingsAndAudit()
            ns.Print(ns.db.debug and "Internal debug timing enabled (fresh log started in PerfScopeDB.debugStats)." or "Internal debug timing disabled.")
        end, "Log internal microsecond phase timings & bar cache stats to PerfScopeDB.debugStats")
        debugToggleBtn:SetPoint("BOTTOMLEFT", apiBox, "BOTTOMLEFT", 12, 40)

        local halfBtnW = math.floor((rightW - 34) / 2)
        local refreshAuditBtn = Kit.CreateButton(apiBox, halfBtnW, 22, "Run API Audit", function()
            ns.stats.RunApiAudit()
            refreshSettingsAndAudit()
            ns.Print("Live API audit refreshed and saved to PerfScopeDB.apiAudit.")
        end)
        refreshAuditBtn:SetPoint("BOTTOMLEFT", apiBox, "BOTTOMLEFT", 12, 10)

        local resetNetBtn = Kit.CreateButton(apiBox, halfBtnW, 22, "Reset Net Counters", function()
            ns.probe.Reset()
            ns.stats.ResetCounters()
            ns.ui.Refresh(ns.stats.current)
            refreshSettingsAndAudit()
            ns.Print("Network health & live counters reset.")
        end, "Reset passive loss window, spike/freeze counts, and live graph buffers")
        resetNetBtn:SetPoint("BOTTOMRIGHT", apiBox, "BOTTOMRIGHT", -12, 10)
    end

    selectTab("diagnostics")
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

local lastSettingsDebugRefreshAt = 0

ns.RegisterCallback("STATS_UPDATED", function()
    if frame and frame:IsShown() then
        if activeTab == "diagnostics" then
            Dashboard.Refresh()
        elseif activeTab == "settings" and ns.db and ns.db.debug then
            local now = GetTime()
            if (now - lastSettingsDebugRefreshAt) >= 1.0 then
                lastSettingsDebugRefreshAt = now
                Dashboard.Refresh()
            end
        elseif activeTab == "sessions" then
            local sessions = ns.db and ns.db.sessions
            local active = ns.recorder and ns.recorder.GetActiveSession()
            if active and sessions and selectedSessionIdx and sessions[selectedSessionIdx] == active then
                Dashboard.Refresh()
            end
        end
    end
end)

ns.RegisterCallback("CONFIG_RESET", function()
    if frame and frame:IsShown() then
        Dashboard.Refresh()
    end
end)
