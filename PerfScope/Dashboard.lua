local addonName, ns = ...

local Dashboard = {}
ns.dashboard = Dashboard

local WIN_W = 820
local WIN_H = 524
local PAD = 10
local HEADER_H = 28
local TAB_H = 24

local DIAG_COLS = 60
local REPLAY_COLS = 110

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
local incidentText = nil
local envFooterText = nil
local envFooterFrame = nil

-- Tab 2: Top Addons widgets
local cpuBars = {}
local memBars = {}
local cpuSortButtons = {}
local cpuSortMode = "recent" -- recent | session | peak | spikes

-- Tab 3: Sessions & Replay widgets
local sessionButtons = {}
local selectedSessionIdx = nil
local sessionDetailTitle, sessionSummaryText, sessionEventsText = nil, nil, nil
local replayChart = nil
local replayMetric = "fps" -- fps | frametime | ping | cpu | memory
local replayMetricButtons = {}

-- Tab 4: Settings & API widgets
local settingsChecks = {}
local pollButtons = {}
local historyButtons = {}
local maxSessionButtons = {}
local scaleValText, alphaValText, alphaSlider, auditText, debugToggleBtn = nil, nil, nil, nil, nil

-- Reusable scratch arrays (zero per-tick table allocations)
local diagVals = {}
for i = 1, 9 do diagVals[i] = {} end
local diagAppCpuVals = {}
local diagEvFlags, diagTimeLabels = {}, {}
local diagCombatFlags, diagBgCapFlags = {}, {}
local replayVals, replayBgVals, replayTimeLabels = {}, {}, {}
local replayCombatFlags, replayBgCapFlags = {}, {}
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
    sec = math.max(0, sec or 0)
    if sec <= 0 then
        return "now"
    elseif sec >= 60 then
        local whole = math.floor(sec + 0.5)
        return string.format("-%dm %02ds", math.floor(whole / 60), whole % 60)
    elseif sec == math.floor(sec) then
        return string.format("-%ds", sec)
    end
    return string.format("-%.1fs", sec)
end

local function formatCompactSpan(sec)
    sec = math.max(1, math.floor(sec + 0.5))
    if sec >= 3600 then
        return string.format("%.1fh", sec / 3600)
    elseif sec >= 60 then
        local m = math.floor(sec / 60)
        local s = sec % 60
        return s == 0 and string.format("%dm", m) or string.format("%dm%ds", m, s)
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
        if not self.detailText then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:ClearLines()
        GameTooltip:AddDoubleLine(self.titleText or "", self.badgeText or "", 0.30, 0.76, 0.98, 1, 1, 1)
        GameTooltip:AddLine(self.detailText, 0.88, 0.92, 0.96, true)
        GameTooltip:Show()
    end)
    card:SetScript("OnLeave", function(self)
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

local function extractRingWindow(ring, outArr, maxCols, bucketSize, aggMode)
    local total = ring and ring.count or 0
    if total == 0 then
        return 0
    end
    if bucketSize <= 1 then
        local take = math.min(total, maxCols)
        local startIdx = total - take + 1
        for i = 1, take do
            outArr[i] = ring:Get(startIdx + i - 1) or 0
        end
        return take
    end

    local numBuckets = math.min(maxCols, math.ceil(total / bucketSize))
    local usedSamples = numBuckets * bucketSize
    local startIdx = total - usedSamples + 1
    for b = 1, numBuckets do
        local s0 = startIdx + (b - 1) * bucketSize
        local s1 = math.min(total, s0 + bucketSize - 1)
        local acc = nil
        for k = s0, s1 do
            if k >= 1 then
                local v = ring:Get(k) or 0
                if aggMode == "min" then
                    if v > 0 and (acc == nil or v < acc) then acc = v end
                elseif aggMode == "orFlags" then
                    acc = acc or 0
                    if v > 0 and ns.stats and ns.stats.HasEventFlag then
                        for fi = 1, 6 do
                            local fl = EVENT_FLAG_BITS[fi]
                            if ns.stats.HasEventFlag(v, fl) and not ns.stats.HasEventFlag(acc, fl) then
                                acc = acc + fl
                            end
                        end
                    end
                else
                    if acc == nil or v > acc then acc = v end
                end
            end
        end
        outArr[b] = acc or 0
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
local function fmtGridPing(_, nowVal, hi, _, cur)
    return string.format("H:%d  W:%.0f  pk %.0f ms", cur.homePing or 0, nowVal, hi)
end
local function fmtGridLoss(_, nowVal, hi)
    return string.format("now %.1f%%  pk %.1f%%", nowVal, hi)
end
local function fmtGridBw(_, nowVal, hi)
    return string.format("now %.1f  pk %.1f KB/s", nowVal, hi)
end
local function fmtGridCpu(_, nowVal, _, _, cur)
    return string.format("|cff42e080add|r %.2f  |cff6bb8ffapp|r %.1f", nowVal, cur.appCpuMs or 0)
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
    local timeLbl = c1._colTimeLabels[colIdx] or formatAgo((c1.numCols - colIdx) * (c1._sampleStepSec or 1))
    local flags = c1._colFlags[colIdx] or 0
    local sampleCount = c1._lastSeriesCount or 0
    local dataIdx = colIdx - (c1.numCols - sampleCount)
    local tagStr = ""
    if dataIdx >= 1 and dataIdx <= sampleCount then
        if diagCombatFlags[dataIdx] == 1 then tagStr = tagStr .. " [Combat]" end
        if diagBgCapFlags[dataIdx] == 1 then tagStr = tagStr .. " [BG Cap]" end
    end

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

    GameTooltip:AddDoubleLine("Rendering", string.format("%.0f fps | pk %.1fms | ±%.1fms", fpsV, frameV, jitV), 0.78, 0.84, 0.90, 1, 1, 1)
    GameTooltip:AddDoubleLine("Network", string.format("%.0fms | %.1f%% loss | %.1f KB/s", pingV, lossV, bwV), 0.78, 0.84, 0.90, 1, 1, 1)
    GameTooltip:AddDoubleLine("CPU (Add / App)", string.format("%.2f ms / %.1f ms", cpuV, appV), 0.78, 0.84, 0.90, 1, 1, 1)
    GameTooltip:AddDoubleLine("UI Lua / Churn", string.format("%.1f MB | +%.0f KB/s", memV, gcV), 0.78, 0.84, 0.90, 1, 1, 1)

    local evStr = ns.uiKit.FormatEventFlags(flags)
    if evStr then
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine("Incident", evStr, 1.0, 0.78, 0.22, 1.0, 0.42, 0.42)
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

local function refreshDiagnostics()
    local Kit = ns.uiKit
    local cur = ns.stats.current
    local lh = ns.stats.longHistory
    if not (ns.stats.environment and ns.stats.environment.realm) then
        ns.stats.CaptureEnvironment()
    end
    local env = ns.stats.environment or {}

    -- 1. Subsystem Health Cards
    local report = ns.stats.GetHealthReport()
    local keys = { "rendering", "network", "addons", "memory" }
    for _, key in ipairs(keys) do
        local card = healthCards[key]
        local info = report[key]
        if card and info then
            local col = statusColor(info.status)
            card.accent:SetColorTexture(col[1], col[2], col[3], 0.95)
            card.title:SetText(info.title)
            card.badge:SetText(info.badge)
            card.badge:SetTextColor(col[1], col[2], col[3])
            card.primary:SetText(info.primary)
            card.primary:SetTextColor(Kit.COLORS.text[1], Kit.COLORS.text[2], Kit.COLORS.text[3])
            card.secondary:SetText(info.secondary)
            card.titleText = info.title
            card.badgeText = info.badge
            card.detailText = info.detail
        end
    end

    -- 2. Timeframe button labels & highlights (adapt automatically to Poll Rate & Live History)
    local sampleInterval = (ns.db and ns.db.sampleInterval) or 1.0
    local longCap = (ns.stats and ns.stats.GetLongHistorySize and ns.stats.GetLongHistorySize()) or 300
    local fullBucket = math.max(1, math.ceil(longCap / DIAG_COLS))

    local nearSpan = DIAG_COLS * sampleInterval
    local midSpan = (DIAG_COLS * 2) * sampleInterval
    local fullSpan = (DIAG_COLS * fullBucket) * sampleInterval

    if diagRangeButtons.near then diagRangeButtons.near.label:SetText(formatCompactSpan(nearSpan)) end
    if diagRangeButtons.mid then diagRangeButtons.mid.label:SetText(formatCompactSpan(midSpan)) end
    if diagRangeButtons.full then diagRangeButtons.full.label:SetText(formatCompactSpan(fullSpan)) end
    for k, btn in pairs(diagRangeButtons) do
        btn:SetActive(k == diagRange)
    end

    -- 3. All 9 synchronized charts
    local bucketSize = (diagRange == "full") and fullBucket or ((diagRange == "mid") and 2 or 1)
    local stepSec = bucketSize * sampleInterval
    local count = extractRingWindow(lh.eventFlags, diagEvFlags, DIAG_COLS, bucketSize, "orFlags")
    extractRingWindow(lh.inCombat, diagCombatFlags, DIAG_COLS, bucketSize, "max")
    extractRingWindow(lh.bgCapped, diagBgCapFlags, DIAG_COLS, bucketSize, "max")

    for i = 1, count do
        diagTimeLabels[i] = formatAgo((count - i) * stepSec)
    end
    diagCharts[1]._lastSeriesCount = count

    extractRingWindow(lh.fps, diagVals[1], DIAG_COLS, bucketSize, "min")
    extractRingWindow(lh.frameMs, diagVals[2], DIAG_COLS, bucketSize, "max")
    extractRingWindow(lh.frameJitterMs, diagVals[3], DIAG_COLS, bucketSize, "max")
    extractRingWindow(lh.worldPing, diagVals[4], DIAG_COLS, bucketSize, "max")
    extractRingWindow(lh.lossPct, diagVals[5], DIAG_COLS, bucketSize, "max")
    extractRingWindow(lh.bwIn, diagVals[6], DIAG_COLS, bucketSize, "max")
    extractRingWindow(lh.addonCpuMs, diagVals[7], DIAG_COLS, bucketSize, "max")
    extractRingWindow(lh.appCpuMs, diagAppCpuVals, DIAG_COLS, bucketSize, "max")
    extractRingWindow(lh.memMB, diagVals[8], DIAG_COLS, bucketSize, "max")
    extractRingWindow(lh.gcRateKBs, diagVals[9], DIAG_COLS, bucketSize, "max")

    Kit.UpdateAreaChartFromArrays(diagCharts[1], diagVals[1], count, Kit.SCALE_STEPS.fps, Kit.FpsColor, fmtGridFps, nil, diagEvFlags, diagTimeLabels, cur, stepSec)
    Kit.UpdateAreaChartFromArrays(diagCharts[2], diagVals[2], count, Kit.SCALE_STEPS.frametime, Kit.FrameTimeColor, fmtGridFrame, nil, diagEvFlags, diagTimeLabels, cur, stepSec)
    Kit.UpdateAreaChartFromArrays(diagCharts[3], diagVals[3], count, Kit.SCALE_STEPS.jitter, Kit.JitterColor, fmtGridJitter, nil, diagEvFlags, diagTimeLabels, nil, stepSec)
    Kit.UpdateAreaChartFromArrays(diagCharts[4], diagVals[4], count, Kit.SCALE_STEPS.ping, Kit.PingColor, fmtGridPing, nil, diagEvFlags, diagTimeLabels, cur, stepSec)
    Kit.UpdateAreaChartFromArrays(diagCharts[5], diagVals[5], count, Kit.SCALE_STEPS.loss, Kit.LossColor, fmtGridLoss, nil, diagEvFlags, diagTimeLabels, nil, stepSec)
    Kit.UpdateAreaChartFromArrays(diagCharts[6], diagVals[6], count, Kit.SCALE_STEPS.bandwidth, Kit.BwColor, fmtGridBw, nil, diagEvFlags, diagTimeLabels, cur, stepSec)
    Kit.UpdateAreaChartFromArrays(diagCharts[7], diagVals[7], count, Kit.SCALE_STEPS.cpu, Kit.CpuColor, fmtGridCpu, diagAppCpuVals, diagEvFlags, diagTimeLabels, cur, stepSec)
    Kit.UpdateAreaChartFromArrays(diagCharts[8], diagVals[8], count, Kit.SCALE_STEPS.memory, Kit.MemColor, fmtGridMem, nil, diagEvFlags, diagTimeLabels, nil, stepSec)
    Kit.UpdateAreaChartFromArrays(diagCharts[9], diagVals[9], count, Kit.SCALE_STEPS.gcRate, Kit.GcRateColor, fmtGridGc, nil, diagEvFlags, diagTimeLabels, cur, stepSec)

    -- 4. Live Incident Feed (newest 3 problems/events)
    local inc = ns.stats.incidents or {}
    if #inc == 0 then
        incidentText:SetText("|cff42e080No freezes, stutters, ping spikes, socket stalls, or >50ms addon spikes detected this session.|r")
    else
        local lines = {}
        local startIdx = math.max(1, #inc - 2)
        for i = #inc, startIdx, -1 do
            local it = inc[i]
            table.insert(lines, string.format("|cff6b7d94[+%s]|r  %s  %s", formatDuration(it.offsetSec), formatIncidentKind(it.kind), tostring(it.message or "")))
        end
        incidentText:SetText(table.concat(lines, "\n"))
    end

    -- 5. Compact System Footer
    local rsNum = tonumber(env.renderScale)
    local scaleStr = rsNum and string.format("%d%%", math.floor(rsNum * 100 + 0.5)) or "100%"
    local vsyncStr = env.vsync == "1" and "On" or (env.vsync == "0" and "Off" or "?")
    local nagleStr = env.disableServerNagle == "1" and "Off" or (env.disableServerNagle == "0" and "On" or "?")
    envFooterText:SetText(string.format(
        "|cff8fa2b8%s (%s)|r  |  %s  |  %s %s %s  |  FPS %s (bg %s) VSync %s  |  Nagle %s SQW %s  |  Zone %s  |  AddOns %s/%s",
        tostring(env.clientVersion or "?"), tostring(env.interfaceVersion or "?"),
        tostring(env.region or "?"),
        tostring(env.gxApi or "?"), tostring(env.physicalRes or "?"), scaleStr,
        tostring(env.maxFPS or "0"), tostring(env.maxFPSBk or "0"), vsyncStr,
        nagleStr, tostring(env.spellQueueWindow or "?"),
        tostring(cur.zone or "?"),
        tostring(env.loadedAddOns or "?"), tostring(env.totalAddOns or "?")
    ))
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

local function onReplayTooltip(chart, colIdx, timeLbl, val, bgVal)
    local sampleCount = chart._lastSeriesCount or 0
    local dataIdx = colIdx - (chart.numCols - sampleCount)
    local tagStr = ""
    if dataIdx >= 1 and dataIdx <= sampleCount then
        if replayCombatFlags[dataIdx] == 1 then tagStr = tagStr .. " [Combat]" end
        if replayBgCapFlags[dataIdx] == 1 then tagStr = tagStr .. " [BG Cap]" end
    end

    GameTooltip:AddDoubleLine(chart.header:GetText() or "Session Replay", timeLbl .. tagStr, 0.30, 0.76, 0.98, 0.72, 0.80, 0.88)
    if replayMetric == "fps" then
        GameTooltip:AddDoubleLine("FPS", string.format("%.1f fps", val), 0.78, 0.84, 0.90, 1, 1, 1)
    elseif replayMetric == "frametime" then
        GameTooltip:AddDoubleLine("Frame Time Peak", string.format("%.1f ms", val), 0.78, 0.84, 0.90, 1, 1, 1)
    elseif replayMetric == "ping" then
        GameTooltip:AddDoubleLine("World Ping", string.format("%.0f ms", val), 0.78, 0.84, 0.90, 1, 1, 1)
    elseif replayMetric == "cpu" then
        GameTooltip:AddDoubleLine("Addons CPU", string.format("%.2f ms", val), 0.26, 0.88, 0.50, 1, 1, 1)
        if bgVal ~= nil then
            GameTooltip:AddDoubleLine("App CPU", string.format("%.2f ms", bgVal), 0.42, 0.72, 1.00, 1, 1, 1)
        end
    else
        GameTooltip:AddDoubleLine("UI Lua Heap", string.format("%.1f MB", val), 0.78, 0.84, 0.90, 1, 1, 1)
    end
end

local function refreshSessionReplay(sess)
    local Kit = ns.uiKit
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
    elseif replayMetric == "ping" then
        colIndex, steps, colorFn, title, unit, aggMode = 6, Kit.SCALE_STEPS.ping, Kit.PingColor, "Session World Ping", "ms", "max"
    elseif replayMetric == "cpu" then
        colIndex, bgColIndex, steps, colorFn, title, unit, aggMode = 11, 12, Kit.SCALE_STEPS.cpu, Kit.CpuColor, "Session CPU Addons / App", "ms", "max"
    else
        colIndex, steps, colorFn, title, unit, aggMode = 13, Kit.SCALE_STEPS.memory, Kit.MemColor, "Session UI Lua Memory", "MB", "max"
    end

    local outCount = math.min(total, REPLAY_COLS)
    local useBg = bgColIndex ~= nil
    for b = 1, outCount do
        local s0 = math.floor(((b - 1) * total) / outCount) + 1
        local s1 = math.max(s0, math.floor((b * total) / outCount))
        local acc, bgAcc = nil, nil
        local combatFlag, bgCapFlag = 0, 0
        local lastT = 0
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
                if row[14] == 1 then combatFlag = 1 end
                if row[18] == 1 then bgCapFlag = 1 end
                lastT = row[1] or lastT
            end
        end
        replayVals[b] = acc or 0
        if useBg then replayBgVals[b] = bgAcc or 0 end
        replayCombatFlags[b] = combatFlag
        replayBgCapFlags[b] = bgCapFlag
        replayTimeLabels[b] = "+" .. formatDuration(lastT)
    end

    replayChart._lastSeriesCount = outCount
    replayChart.ignoreZeroMin = (replayMetric == "fps" or replayMetric == "ping" or replayMetric == "memory")
    replayChart.header:SetText(title)
    Kit.UpdateAreaChartFromArrays(
        replayChart, replayVals, outCount, steps, colorFn, fmtReplaySummary,
        useBg and replayBgVals or nil, nil, replayTimeLabels, unit
    )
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
    local n = math.max(1, s.sampleCount or 0)
    local wn = math.max(1, s.worldPingCount or n)
    local avgFps = (s.fpsSum or 0) / n
    local avgWorld = (s.worldPingSum or 0) / wn

    local topOffender = (sess.topSpikeAddons and sess.topSpikeAddons[1]) or nil
    local offenderStr = topOffender
        and string.format("%s (%dx>10, pk %.0fms)", topOffender.name:sub(1, 18), topOffender.over10 or 0, topOffender.peakMs or 0)
        or "None"

    local fgMinStr = s.fgFpsMin and string.format(" (FG %s)", tostring(s.fgFpsMin)) or ""
    local lines = {
        string.format("|cff8fa2b8FPS:|r min %s%s / avg %.1f / max %s   |cff8fa2b81%%L:|r %s", tostring(s.fpsMin or "-"), fgMinStr, avgFps, tostring(s.fpsMax or "-"), tostring(s.fps1LowMin or "-")),
        string.format("|cff8fa2b8Frame:|r pk %s ms / jit ±%s ms   |cff8fa2b8Frz/Stut:|r %d / %d", tostring(s.frameMsMax or 0), tostring(s.frameJitterMaxMs or 0), s.freezeCount or 0, s.stutterCount or 0),
        string.format("|cff8fa2b8Net:|r ping %s/%.0f/%s ms  |cff8fa2b8Loss:|r %s%%  |cff8fa2b8Spk/Stall:|r %d/%d", tostring(s.worldPingMin or "-"), avgWorld, tostring(s.worldPingMax or "-"), tostring(s.lossMaxPct or 0), s.pingSpikeCount or 0, s.bwStallTicks or 0),
        string.format("|cff8fa2b8CPU/Lua:|r add %s / app %s ms   |cff8fa2b8Lua:|r %s (+%sK/s, %d GC)", tostring(s.addonCpuMaxMs or 0), tostring(s.appCpuMaxMs or 0), Kit.FormatMemory(s.memMaxKB or 0), tostring(s.gcRateMaxKBs or 0), s.gcSweepCount or 0),
        string.format("|cff8fa2b8Top Stutter Addon:|r %s   |cff8fa2b8Samples:|r %d", offenderStr, sess.samples and #sess.samples or 0),
    }
    sessionSummaryText:SetText(table.concat(lines, "\n"))

    refreshSessionReplay(sess)

    local evs = sess.events or {}
    if #evs == 0 then
        sessionEventsText:SetText("|cff6c7a8cNo freezes, stutters, ping spikes, GC sweeps, or addon spikes recorded.|r")
    else
        local evLines = {}
        local startIdx = math.max(1, #evs - 8)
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

    for slot = 1, 14 do
        local btn = sessionButtons[slot]
        local idx = count - (slot - 1)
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
        local hintFs = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        hintFs:SetPoint("TOPLEFT", p, "TOPLEFT", 2, barY - 3)
        hintFs:SetTextColor(Kit.COLORS.muted[1], Kit.COLORS.muted[2], Kit.COLORS.muted[3])
        Kit.SetFontSize(hintFs, 9.5, "")
        hintFs:SetText("All 9 Synchronized Timelines  |cff607286(hover any chart to scrub all 9 simultaneously)|r")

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

        -- 3x3 Synchronized Interactive Chart Grid
        diagSyncGroup = Kit.CreateCrosshairGroup(onDiagSyncTooltip)
        local colGap = 10
        local rowGap = 9
        local chartW = math.floor((innerW - colGap * 2) / 3)
        local chartPlotH = 66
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
            local rowIdx = math.floor((i - 1) / 3)
            local colIdx = (i - 1) % 3
            local chart = Kit.CreateAreaChart(p, chartW, chartPlotH, spec.title, DIAG_COLS, spec.dual, { axisW = 30 })
            chart.ignoreZeroMin = spec.ignoreZero
            chart:SetPoint("TOPLEFT", p, "TOPLEFT", colIdx * (chartW + colGap), -84 - rowIdx * (chartTotalH + rowGap))
            diagSyncGroup:Add(chart)
            diagCharts[i] = chart
        end

        -- Live Incident Feed card (3 most recent events)
        local incBox = createSectionCard(p, innerW, 66, "Recent Problems & Events (Current Session)")
        incBox:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -356)

        incidentText = incBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        incidentText:SetPoint("TOPLEFT", incBox, "TOPLEFT", 10, -21)
        incidentText:SetWidth(innerW - 20)
        incidentText:SetJustifyH("LEFT")
        incidentText:SetSpacing(3)
        Kit.SetFontSize(incidentText, 9.5, "")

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
    end

    -- ------------------------------------------------------------------------
    -- TAB 2: TOP ADDONS
    -- ------------------------------------------------------------------------
    do
        local p = tabPanels.addons
        local colW = math.floor((innerW - 10) / 2)

        local cpuCard = createSectionCard(p, colW, 414, "Top 10 Addons by CPU (Hover for Spikes)")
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

        local memCard = createSectionCard(p, colW, 414, "Top 10 Addons by Memory")
        memCard:SetPoint("TOPLEFT", cpuCard, "TOPRIGHT", 10, 0)

        for i = 1, 10 do
            local cb = createDetailsBar(cpuCard, colW - 14, Kit.COLORS.good)
            cb:SetPoint("TOPLEFT", cpuCard, "TOPLEFT", 7, -50 - (i - 1) * 35)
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
            mb:SetPoint("TOPLEFT", memCard, "TOPLEFT", 7, -30 - (i - 1) * 37)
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

        local listBox = createSectionCard(p, listW, 414, "Saved Sessions (Newest First)")
        listBox:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)

        for i = 1, 14 do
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

        local detailBox = createSectionCard(p, detailW, 414, nil)
        detailBox:SetPoint("TOPLEFT", listBox, "TOPRIGHT", 10, 0)

        sessionDetailTitle = detailBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        sessionDetailTitle:SetPoint("TOPLEFT", detailBox, "TOPLEFT", 10, -8)
        sessionDetailTitle:SetWidth(detailW - 20)
        sessionDetailTitle:SetWordWrap(false)
        sessionDetailTitle:SetJustifyH("LEFT")
        Kit.SetFontSize(sessionDetailTitle, 10.5, "")

        sessionSummaryText = detailBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        sessionSummaryText:SetPoint("TOPLEFT", sessionDetailTitle, "BOTTOMLEFT", 0, -6)
        sessionSummaryText:SetWidth(detailW - 20)
        sessionSummaryText:SetJustifyH("LEFT")
        sessionSummaryText:SetSpacing(3.5)
        Kit.SetFontSize(sessionSummaryText, 9.5, "")

        -- Replay metric pills
        local rSpecs = {
            { key = "fps",       label = "FPS" },
            { key = "frametime", label = "Frame" },
            { key = "ping",      label = "Ping" },
            { key = "cpu",       label = "CPU" },
            { key = "memory",    label = "Lua" },
        }
        local rGap = 4
        local rBtnW = math.floor((detailW - 20 - rGap * (#rSpecs - 1)) / #rSpecs)
        for idx, rs in ipairs(rSpecs) do
            local rk = rs.key
            local btn = Kit.CreateButton(detailBox, rBtnW, 18, rs.label, function()
                replayMetric = rk
                refreshSessionDetail()
            end)
            btn:SetPoint("TOPLEFT", detailBox, "TOPLEFT", 10 + (idx - 1) * (rBtnW + rGap), -106)
            Kit.SetFontSize(btn.label, 9, "")
            replayMetricButtons[rk] = btn
        end

        replayChart = Kit.CreateAreaChart(detailBox, detailW - 20, 88, "Session FPS Replay", REPLAY_COLS, true, {
            axisW = 30,
            customTooltipFn = onReplayTooltip,
        })
        replayChart:SetPoint("TOPLEFT", detailBox, "TOPLEFT", 10, -128)

        local evTitle = detailBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        evTitle:SetPoint("TOPLEFT", detailBox, "TOPLEFT", 10, -240)
        evTitle:SetTextColor(Kit.COLORS.accent[1], Kit.COLORS.accent[2], Kit.COLORS.accent[3])
        Kit.SetFontSize(evTitle, 9.5, "")
        evTitle:SetText("Recorded Incidents & Events")

        sessionEventsText = detailBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        sessionEventsText:SetPoint("TOPLEFT", evTitle, "BOTTOMLEFT", 0, -5)
        sessionEventsText:SetWidth(detailW - 20)
        sessionEventsText:SetJustifyH("LEFT")
        sessionEventsText:SetSpacing(3)
        Kit.SetFontSize(sessionEventsText, 9.5, "")

        local startBtn = Kit.CreateButton(p, 130, 22, "Start New Session", function()
            ns.recorder.StartSession()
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

        local cfgBox = createSectionCard(p, leftW, 442, "HUD & Recording Settings")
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
            { val = 0.5, label = "0.5s", w = 38, tip = "Sample every 0.5 seconds (higher resolution)" },
            { val = 1.0, label = "1s",   w = 34, tip = "Sample every 1 second (default)" },
            { val = 2.0, label = "2s",   w = 34, tip = "Sample every 2 seconds (lower overhead)" },
            { val = 5.0, label = "5s",   w = 34, tip = "Sample every 5 seconds (minimal overhead)" },
        }, pollButtons, function(val)
            ns.db.sampleInterval = val
            ns.ui.ApplyLayout()
            ns.ui.Refresh(ns.stats.current)
        end)

        addPillRow(-285, "Live History", {
            { val = 300,  label = "300",  w = 36, tip = "Keep 300 ticks (5m at 1s polling)" },
            { val = 600,  label = "600",  w = 36, tip = "Keep 600 ticks (10m at 1s polling)" },
            { val = 900,  label = "900",  w = 36, tip = "Keep 900 ticks (15m at 1s polling)" },
            { val = 1800, label = "1800", w = 40, tip = "Keep 1800 ticks (30m at 1s polling)" },
        }, historyButtons, function(val)
            ns.stats.SetLongHistorySize(val)
        end)

        addPillRow(-308, "Saved Sessions", {
            { val = 5,  label = "5",  w = 34, tip = "Keep up to 5 recorded sessions in SavedVariables" },
            { val = 10, label = "10", w = 34, tip = "Keep up to 10 recorded sessions in SavedVariables" },
            { val = 20, label = "20", w = 34, tip = "Keep up to 20 recorded sessions (default)" },
            { val = 50, label = "50", w = 34, tip = "Keep up to 50 recorded sessions in SavedVariables" },
        }, maxSessionButtons, function(val)
            ns.db.recorder.maxSessions = val
        end)

        -- Scale stepper
        local scaleLbl = cfgBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        scaleLbl:SetPoint("TOPLEFT", cfgBox, "TOPLEFT", 12, -335)
        Kit.SetFontSize(scaleLbl, 9.5, "")
        scaleLbl:SetText("HUD Scale")

        local scalePlus = Kit.CreateButton(cfgBox, 22, 17, "+", function()
            ns.db.scale = math.min(2.0, math.floor((ns.db.scale + 0.05) * 100 + 0.5) / 100)
            ns.ui.ApplyLayout()
            refreshSettingsAndAudit()
        end)
        scalePlus:SetPoint("TOPRIGHT", cfgBox, "TOPRIGHT", -12, -332)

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
        alphaLbl:SetPoint("TOPLEFT", cfgBox, "TOPLEFT", 12, -358)
        Kit.SetFontSize(alphaLbl, 9.5, "")
        alphaLbl:SetText("HUD Opacity")

        alphaValText = cfgBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        alphaValText:SetPoint("TOPRIGHT", cfgBox, "TOPRIGHT", -12, -358)
        alphaValText:SetJustifyH("RIGHT")
        alphaValText:SetTextColor(Kit.COLORS.accent[1], Kit.COLORS.accent[2], Kit.COLORS.accent[3])
        Kit.SetFontSize(alphaValText, 9.5, "")

        alphaSlider = Kit.CreateSlider(cfgBox, leftW - 24, 0.0, 1.0, 0.01, function(val)
            local rounded = math.floor(val * 100 + 0.5) / 100
            ns.db.bgAlpha = rounded
            alphaValText:SetText(string.format("%d%%", math.floor(rounded * 100 + 0.5)))
            ns.ui.ApplyLayout()
        end)
        alphaSlider:SetPoint("TOPLEFT", cfgBox, "TOPLEFT", 12, -374)

        local resetBtn = Kit.CreateButton(cfgBox, leftW - 24, 22, "Reset HUD Position & Defaults", function()
            ns.stats.ResetCounters()
            ns.probe.Reset()
            ns.ResetConfig()
            refreshSettingsAndAudit()
        end)
        resetBtn:SetPoint("BOTTOMLEFT", cfgBox, "BOTTOMLEFT", 12, 10)

        -- Right column: Live API Audit & Self-Diagnostics
        local apiBox = createSectionCard(p, rightW, 442, "API Audit & Self-Diagnostics")
        apiBox:SetPoint("TOPLEFT", cfgBox, "TOPRIGHT", 10, 0)

        auditText = apiBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        auditText:SetPoint("TOPLEFT", apiBox, "TOPLEFT", 12, -26)
        auditText:SetWidth(rightW - 24)
        auditText:SetHeight(344)
        auditText:SetJustifyH("LEFT")
        auditText:SetJustifyV("TOP")
        auditText:SetSpacing(5)
        Kit.SetFontSize(auditText, 9.5, "")

        debugToggleBtn = Kit.CreateButton(apiBox, rightW - 24, 22, "Debug Timing: OFF", function()
            ns.db.debug = not ns.db.debug
            if ns.db.debug and not ns.db.debugStats then
                ns.DebugClear()
            end
            refreshSettingsAndAudit()
            ns.Print(ns.db.debug and "Internal debug timing enabled (saved to PerfScopeDB.debugStats)." or "Internal debug timing disabled.")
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

ns.RegisterCallback("STATS_UPDATED", function()
    if frame and frame:IsShown() then
        if activeTab == "diagnostics" or (activeTab == "settings" and ns.db and ns.db.debug) then
            Dashboard.Refresh()
        elseif activeTab == "sessions" then
            local sessions = ns.db and ns.db.sessions
            local active = ns.recorder and ns.recorder.GetActiveSession()
            if active and sessions and selectedSessionIdx and sessions[selectedSessionIdx] == active then
                Dashboard.Refresh()
            end
        end
    end
end)
