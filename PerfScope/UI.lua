local addonName, ns = ...

local UI = {}
ns.ui = UI

-- Shared UI palette & reusable widget builders used by both UI.lua and Dashboard.lua.
local Kit = {}
ns.uiKit = Kit

Kit.COLORS = {
    bg         = { 0.055, 0.070, 0.100 },
    border     = { 0.19,  0.25,  0.34, 0.92 },
    header     = { 0.085, 0.112, 0.158, 0.96 },
    hairline   = { 0.28,  0.70,  0.94, 0.42 },
    card       = { 0.082, 0.104, 0.145, 0.90 },
    cardBorder = { 0.16,  0.22,  0.30, 0.85 },
    plotBg     = { 0.036, 0.048, 0.070, 0.96 },
    plotBorder = { 0.17,  0.23,  0.32, 0.85 },
    btnBg      = { 0.11,  0.145, 0.20, 0.90 },
    btnHover   = { 0.18,  0.26,  0.37, 0.96 },
    btnActive  = { 0.14,  0.32,  0.46, 0.96 },
    accent     = { 0.30,  0.76,  0.98 },
    good       = { 0.26,  0.88,  0.50 },
    warn       = { 1.00,  0.78,  0.22 },
    bad        = { 1.00,  0.33,  0.36 },
    muted      = { 0.56,  0.64,  0.74 },
    dim        = { 0.42,  0.49,  0.58 },
    text       = { 0.90,  0.94,  0.98 },
}

Kit.SCALE_STEPS = {
    fps       = { 60, 120, 144, 165, 240, 360, 500 },
    ping      = { 50, 100, 150, 200, 300, 500, 1000, 2000 },
    loss      = { 5, 10, 25, 50, 100 },
    frametime = { 20, 40, 60, 100, 250, 500, 1000 },
    jitter    = { 2, 5, 10, 20, 50, 100 },
    bandwidth = { 10, 25, 50, 100, 250, 500, 1000 },
    cpu       = { 5, 10, 20, 40, 80, 160 },
    memory    = { 50, 100, 200, 300, 500, 750, 1000, 2000 },
    gcRate    = { 100, 250, 500, 1000, 2500, 5000 },
}

function Kit.SetFontSize(fs, size, flags)
    local fontPath = fs:GetFont()
    if fontPath then
        fs:SetFont(fontPath, size, flags or "")
    end
end

local FLAT_BACKDROP = {
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Buttons\\WHITE8X8",
    tile = false,
    edgeSize = 1,
    insets = { left = 1, right = 1, top = 1, bottom = 1 },
}

function Kit.ApplyFlatBackdrop(frame, bgColor, borderColor, alphaOverride)
    if not frame.SetBackdrop then
        return
    end
    if not frame._flatBackdropApplied then
        frame:SetBackdrop(FLAT_BACKDROP)
        frame._flatBackdropApplied = true
    end
    local bg = bgColor or Kit.COLORS.bg
    local bd = borderColor or Kit.COLORS.border
    local bgA = alphaOverride or bg[4] or 0.85
    local bdA = bd[4] or 0.90
    if frame._bgR ~= bg[1] or frame._bgG ~= bg[2] or frame._bgB ~= bg[3] or frame._bgA ~= bgA then
        frame:SetBackdropColor(bg[1], bg[2], bg[3], bgA)
        frame._bgR, frame._bgG, frame._bgB, frame._bgA = bg[1], bg[2], bg[3], bgA
    end
    if frame._bdR ~= bd[1] or frame._bdG ~= bd[2] or frame._bdB ~= bd[3] or frame._bdA ~= bdA then
        frame:SetBackdropBorderColor(bd[1], bd[2], bd[3], bdA)
        frame._bdR, frame._bdG, frame._bdB, frame._bdA = bd[1], bd[2], bd[3], bdA
    end
end

function Kit.CreateButton(parent, width, height, label, onClick, tooltipText)
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local btn = CreateFrame("Button", nil, parent, template)
    btn:SetSize(width, height)
    Kit.ApplyFlatBackdrop(btn, Kit.COLORS.btnBg, Kit.COLORS.cardBorder)

    local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("CENTER", btn, "CENTER", 0, 0)
    fs:SetText(label)
    fs:SetTextColor(Kit.COLORS.text[1], Kit.COLORS.text[2], Kit.COLORS.text[3])
    Kit.SetFontSize(fs, 10, "")
    btn.label = fs

    btn:SetScript("OnEnter", function(self)
        if not self.isActive then
            Kit.ApplyFlatBackdrop(self, Kit.COLORS.btnHover, Kit.COLORS.accent)
        end
        if self.tooltipText then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:ClearLines()
            GameTooltip:AddLine(self.tooltipText, 0.9, 0.95, 1.0)
            if self.tooltipSubText then
                GameTooltip:AddLine(self.tooltipSubText, 0.65, 0.74, 0.84, true)
            end
            GameTooltip:Show()
        end
    end)
    btn:SetScript("OnLeave", function(self)
        if self.isActive then
            Kit.ApplyFlatBackdrop(self, Kit.COLORS.btnActive, Kit.COLORS.accent)
        else
            Kit.ApplyFlatBackdrop(self, Kit.COLORS.btnBg, Kit.COLORS.cardBorder)
        end
        if GameTooltip:IsOwned(self) then
            GameTooltip:Hide()
        end
    end)
    btn:SetScript("OnHide", function(self)
        if GameTooltip:IsOwned(self) then
            GameTooltip:Hide()
        end
    end)
    btn.tooltipText = tooltipText

    if onClick then
        btn:SetScript("OnClick", onClick)
    end

    function btn:SetActive(active, keepTextBright)
        local nextActive = active and true or false
        local keepBright = keepTextBright and true or false
        if self._activeInit and self.isActive == nextActive and self._keepBright == keepBright then
            return
        end
        self._activeInit = true
        self.isActive = nextActive
        self._keepBright = keepBright
        if self.isActive then
            Kit.ApplyFlatBackdrop(self, Kit.COLORS.btnActive, Kit.COLORS.accent)
            self.label:SetTextColor(1.0, 1.0, 1.0)
        else
            Kit.ApplyFlatBackdrop(self, Kit.COLORS.btnBg, Kit.COLORS.cardBorder)
            local c = keepBright and Kit.COLORS.text or Kit.COLORS.muted
            self.label:SetTextColor(c[1], c[2], c[3])
        end
    end

    return btn
end

function Kit.CreateSlider(parent, width, minVal, maxVal, step, onChanged)
    local slider = CreateFrame("Slider", nil, parent)
    slider:SetSize(width, 16)
    slider:SetOrientation("HORIZONTAL")
    slider:SetMinMaxValues(minVal, maxVal)
    slider:SetValueStep(step or 0.01)
    if slider.SetObeyStepOnDrag then
        slider:SetObeyStepOnDrag(true)
    end
    slider:EnableMouse(true)
    slider:EnableMouseWheel(true)

    local trackBg = slider:CreateTexture(nil, "BACKGROUND")
    trackBg:SetPoint("LEFT", slider, "LEFT", 0, 0)
    trackBg:SetPoint("RIGHT", slider, "RIGHT", 0, 0)
    trackBg:SetHeight(6)
    trackBg:SetColorTexture(Kit.COLORS.plotBorder[1], Kit.COLORS.plotBorder[2], Kit.COLORS.plotBorder[3], 0.90)

    local trackInner = slider:CreateTexture(nil, "BORDER")
    trackInner:SetPoint("TOPLEFT", trackBg, "TOPLEFT", 1, -1)
    trackInner:SetPoint("BOTTOMRIGHT", trackBg, "BOTTOMRIGHT", -1, 1)
    trackInner:SetColorTexture(Kit.COLORS.plotBg[1], Kit.COLORS.plotBg[2], Kit.COLORS.plotBg[3], 0.96)

    local fill = slider:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("LEFT", trackInner, "LEFT", 0, 0)
    fill:SetHeight(4)
    fill:SetWidth(1)
    fill:SetColorTexture(Kit.COLORS.accent[1], Kit.COLORS.accent[2], Kit.COLORS.accent[3], 0.85)
    slider.fill = fill

    local thumb = slider:CreateTexture(nil, "OVERLAY")
    thumb:SetSize(10, 14)
    thumb:SetColorTexture(0.92, 0.96, 1.0, 0.98)
    slider:SetThumbTexture(thumb)
    slider.thumb = thumb

    local function updateFill(self, val)
        local lo, hi = self:GetMinMaxValues()
        local span = hi - lo
        local pct = span > 0 and math.max(0, math.min(1, (val - lo) / span)) or 0
        local innerW = math.max(1, (self:GetWidth() or width) - 2)
        self.fill:SetWidth(math.max(1, math.floor(pct * innerW + 0.5)))
    end

    function slider:SetSliderValue(val)
        self._programmatic = true
        self:SetValue(val)
        updateFill(self, val)
        self._programmatic = false
    end

    slider:SetScript("OnValueChanged", function(self, value)
        updateFill(self, value)
        if self._programmatic then
            return
        end
        if onChanged then
            onChanged(value)
        end
    end)

    slider:SetScript("OnMouseWheel", function(self, delta)
        local cur = self:GetValue()
        local lo, hi = self:GetMinMaxValues()
        local wheelStep = math.max(step or 0.01, 0.05)
        local nextVal = math.max(lo, math.min(hi, cur + delta * wheelStep))
        self:SetValue(nextVal)
    end)

    slider:SetScript("OnEnter", function(self)
        self.thumb:SetColorTexture(Kit.COLORS.accent[1], Kit.COLORS.accent[2], Kit.COLORS.accent[3], 1.0)
    end)
    slider:SetScript("OnLeave", function(self)
        self.thumb:SetColorTexture(0.92, 0.96, 1.0, 0.98)
    end)

    return slider
end

function Kit.SnapCeiling(maxObserved, steps)
    for i = 1, #steps do
        if maxObserved <= steps[i] then
            return steps[i]
        end
    end
    local top = steps[#steps] or 100
    return math.ceil(maxObserved / top) * top
end

function Kit.FormatAxisTick(val)
    if val >= 1000 then
        return string.format("%.1fk", val / 1000)
    elseif val == math.floor(val) then
        return string.format("%d", val)
    end
    return string.format("%.1f", val)
end

function Kit.FormatMemory(kb)
    if not kb or kb <= 0 then
        return "0 KB"
    end
    if kb >= 1024 then
        return string.format("%.1f MB", kb / 1024)
    end
    return string.format("%.0f KB", kb)
end

local GOOD_R, GOOD_G, GOOD_B = Kit.COLORS.good[1], Kit.COLORS.good[2], Kit.COLORS.good[3]
local WARN_R, WARN_G, WARN_B = Kit.COLORS.warn[1], Kit.COLORS.warn[2], Kit.COLORS.warn[3]
local BAD_R, BAD_G, BAD_B = Kit.COLORS.bad[1], Kit.COLORS.bad[2], Kit.COLORS.bad[3]
local ACCENT_R, ACCENT_G, ACCENT_B = Kit.COLORS.accent[1], Kit.COLORS.accent[2], Kit.COLORS.accent[3]

function Kit.FpsColor(fps)
    if fps >= 60 then return GOOD_R, GOOD_G, GOOD_B
    elseif fps >= 30 then return WARN_R, WARN_G, WARN_B
    else return BAD_R, BAD_G, BAD_B end
end

function Kit.PingColor(ms)
    if ms <= 60 then return GOOD_R, GOOD_G, GOOD_B
    elseif ms <= 140 then return WARN_R, WARN_G, WARN_B
    else return BAD_R, BAD_G, BAD_B end
end

function Kit.FrameTimeColor(ms)
    if ms <= 18 then return GOOD_R, GOOD_G, GOOD_B
    elseif ms <= 40 then return WARN_R, WARN_G, WARN_B
    else return BAD_R, BAD_G, BAD_B end
end

function Kit.BwColor(kbps)
    if kbps <= 0.01 then return 0.55, 0.62, 0.72
    else return ACCENT_R, ACCENT_G, ACCENT_B end
end

function Kit.CpuColor(ms)
    if ms < 3.0 then return GOOD_R, GOOD_G, GOOD_B
    elseif ms < 8.0 then return WARN_R, WARN_G, WARN_B
    else return BAD_R, BAD_G, BAD_B end
end

function Kit.MemColor(mb)
    if mb < 400 then return 0.45, 0.76, 0.98
    elseif mb < 750 then return WARN_R, WARN_G, WARN_B
    else return BAD_R, BAD_G, BAD_B end
end

function Kit.LossColor(pct)
    if pct < 1.0 then return GOOD_R, GOOD_G, GOOD_B
    elseif pct < 5.0 then return WARN_R, WARN_G, WARN_B
    else return BAD_R, BAD_G, BAD_B end
end

function Kit.JitterColor(ms)
    if ms < 1.5 then return GOOD_R, GOOD_G, GOOD_B
    elseif ms < 4.0 then return WARN_R, WARN_G, WARN_B
    else return BAD_R, BAD_G, BAD_B end
end

function Kit.GcRateColor(kbs)
    if kbs < 400 then return 0.45, 0.76, 0.98
    elseif kbs < 1200 then return WARN_R, WARN_G, WARN_B
    else return BAD_R, BAD_G, BAD_B end
end

function Kit.FormatEventFlags(flags)
    if not flags or flags == 0 or not ns.stats or not ns.stats.HasEventFlag then
        return nil
    end
    local tags = {}
    if ns.stats.HasEventFlag(flags, ns.stats.EVENT_FREEZE) then table.insert(tags, "Freeze") end
    if ns.stats.HasEventFlag(flags, ns.stats.EVENT_STUTTER) then table.insert(tags, "Stutter") end
    if ns.stats.HasEventFlag(flags, ns.stats.EVENT_ADDON_SPIKE) then table.insert(tags, "Addon Spike") end
    if ns.stats.HasEventFlag(flags, ns.stats.EVENT_PING_SPIKE) then table.insert(tags, "Ping Spike") end
    if ns.stats.HasEventFlag(flags, ns.stats.EVENT_BW_STALL) then table.insert(tags, "BW Stall") end
    if ns.stats.HasEventFlag(flags, ns.stats.EVENT_GC_SWEEP) then table.insert(tags, "GC Sweep") end
    if #tags == 0 then
        return nil
    end
    return table.concat(tags, ", ")
end

function Kit.FormatAgo(secsAgo)
    secsAgo = math.max(0, secsAgo or 0)
    if secsAgo < 0.5 then
        return "now"
    elseif secsAgo >= 60 then
        local whole = math.floor(secsAgo + 0.5)
        return string.format("%dm %02ds ago", math.floor(whole / 60), whole % 60)
    elseif secsAgo < 10 then
        return string.format("%.1fs ago", secsAgo)
    end
    return string.format("%ds ago", math.floor(secsAgo + 0.5))
end

local function showSingleChartTooltip(chart, colIdx, plot)
    if not chart._colHasData[colIdx] then
        if GameTooltip:IsOwned(plot) then
            GameTooltip:Hide()
        end
        return
    end
    local val = chart._colVals[colIdx] or 0
    local bgVal = chart._colBgVals[colIdx]
    local flags = chart._colFlags[colIdx] or 0
    local timeLbl = chart._colTimeLabels[colIdx]
    if not timeLbl then
        local capturedAt = chart._colTimestamps and chart._colTimestamps[colIdx] or nil
        if capturedAt and capturedAt > 0 then
            timeLbl = Kit.FormatAgo(GetTime() - capturedAt)
        else
            timeLbl = Kit.FormatAgo((chart.numCols - colIdx) * (chart._sampleStepSec or 1))
        end
    end

    GameTooltip:SetOwner(plot, "ANCHOR_CURSOR")
    GameTooltip:ClearLines()
    if chart.customTooltipFn then
        chart.customTooltipFn(chart, colIdx, timeLbl, val, bgVal, flags)
    else
        GameTooltip:AddDoubleLine(chart.titleText or "Metric", timeLbl, 0.30, 0.76, 0.98, 0.65, 0.72, 0.80)
        local fmt = chart.valFmt or "%.1f"
        local fgName = chart.fgLabel or "Value"
        GameTooltip:AddDoubleLine(fgName, string.format(fmt, val), 0.78, 0.84, 0.90, 1, 1, 1)
        if bgVal ~= nil and chart.bgLabel then
            local bgFmt = chart.bgFmt or fmt
            GameTooltip:AddDoubleLine(chart.bgLabel, string.format(bgFmt, bgVal), 0.56, 0.76, 0.96, 1, 1, 1)
        end
        local evStr = Kit.FormatEventFlags(flags)
        if evStr then
            GameTooltip:AddDoubleLine("Event", evStr, 1.0, 0.78, 0.22, 1.0, 0.45, 0.45)
        end
    end
    GameTooltip:Show()
end

local function onPlotHoverUpdate(plot)
    local chart = plot._chart
    if not chart or not plot:IsMouseOver() then
        return
    end
    local scale = plot:GetEffectiveScale() or 1
    if scale <= 0 then scale = 1 end
    local cx = GetCursorPosition() / scale
    local left = plot:GetLeft() or 0
    local innerW = math.max(1, (plot:GetWidth() or 1) - 2)
    local rel = (cx - left - 1) / innerW
    local colIdx = math.max(1, math.min(chart.numCols, math.floor(rel * chart.numCols) + 1))

    if colIdx ~= chart._lastCursorCol or chart._needsHoverRefresh then
        chart._lastCursorCol = colIdx
        chart._needsHoverRefresh = false
        if chart.syncGroup then
            chart.syncGroup:Hover(colIdx, plot)
        else
            chart:SetHoverCol(colIdx)
            showSingleChartTooltip(chart, colIdx, plot)
        end
    end
end

function Kit.CreateCrosshairGroup(onTooltipFn)
    local group = {
        charts = {},
        activeCol = nil,
        activePlot = nil,
        onTooltipFn = onTooltipFn,
    }
    function group:Add(chart)
        table.insert(self.charts, chart)
        chart.syncGroup = self
    end
    function group:Hover(colIdx, plot)
        self.activeCol = colIdx
        self.activePlot = plot
        for i = 1, #self.charts do
            local c = self.charts[i]
            if c:IsShown() then
                c:SetHoverCol(colIdx)
            end
        end
        if self.onTooltipFn and plot then
            self.onTooltipFn(self, colIdx, plot)
        end
    end
    function group:Clear()
        self.activeCol = nil
        local oldPlot = self.activePlot
        self.activePlot = nil
        for i = 1, #self.charts do
            self.charts[i]:SetHoverCol(nil)
            self.charts[i]._lastCursorCol = nil
        end
        if oldPlot and GameTooltip:IsOwned(oldPlot) then
            GameTooltip:Hide()
        end
    end
    return group
end

-- High-resolution continuous filled-area + bright top-cap sparkline chart with
-- ChartJS-style hover crosshair, event markers, and optional synced scrubbing.
function Kit.CreateAreaChart(parent, totalW, plotH, title, numCols, dualLayer, opts)
    opts = opts or {}
    local axisW = opts.axisW or 30
    local headerH = 14
    local cols = numCols or 60

    local container = CreateFrame("Frame", nil, parent)
    container:SetSize(totalW, headerH + plotH + 2)
    container.titleText = title
    container.valFmt = opts.valFmt
    container.bgFmt = opts.bgFmt
    container.fgLabel = opts.fgLabel
    container.bgLabel = opts.bgLabel
    container.customTooltipFn = opts.customTooltipFn

    local header = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    header:SetPoint("TOPLEFT", container, "TOPLEFT", 0, 0)
    header:SetTextColor(Kit.COLORS.text[1], Kit.COLORS.text[2], Kit.COLORS.text[3])
    Kit.SetFontSize(header, 10, "")
    header:SetText(title)
    container.header = header

    local summary = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    summary:SetPoint("TOPRIGHT", container, "TOPRIGHT", 0, 0)
    summary:SetJustifyH("RIGHT")
    summary:SetTextColor(Kit.COLORS.muted[1], Kit.COLORS.muted[2], Kit.COLORS.muted[3])
    Kit.SetFontSize(summary, 9, "")
    summary:SetText("--")
    container.summary = summary

    local plotW = totalW - axisW - 2
    local plot = CreateFrame("Frame", nil, container)
    plot:SetPoint("TOPLEFT", container, "TOPLEFT", axisW + 2, -headerH)
    plot:SetSize(plotW, plotH)
    plot._chart = container
    container.plot = plot

    local border = plot:CreateTexture(nil, "BACKGROUND")
    border:SetAllPoints(plot)
    border:SetColorTexture(unpack(Kit.COLORS.plotBorder))

    local bg = plot:CreateTexture(nil, "BORDER")
    bg:SetPoint("TOPLEFT", plot, "TOPLEFT", 1, -1)
    bg:SetPoint("BOTTOMRIGHT", plot, "BOTTOMRIGHT", -1, 1)
    bg:SetColorTexture(unpack(Kit.COLORS.plotBg))
    container.plotBg = bg

    -- Horizontal reference grid lines at 25%, 50%, 75%
    local gridRatios = { 0.25, 0.50, 0.75 }
    for idx, r in ipairs(gridRatios) do
        local line = plot:CreateTexture(nil, "ARTWORK", nil, -1)
        line:SetPoint("BOTTOMLEFT", bg, "BOTTOMLEFT", 0, math.floor((plotH - 2) * r))
        line:SetPoint("BOTTOMRIGHT", bg, "BOTTOMRIGHT", 0, math.floor((plotH - 2) * r))
        line:SetHeight(1)
        line:SetColorTexture(0.55, 0.68, 0.82, idx == 2 and 0.16 or 0.08)
    end

    -- Y-axis tick labels (max, mid, 0)
    local maxLbl = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    maxLbl:SetPoint("TOPRIGHT", plot, "TOPLEFT", -4, 1)
    maxLbl:SetJustifyH("RIGHT")
    maxLbl:SetTextColor(Kit.COLORS.muted[1], Kit.COLORS.muted[2], Kit.COLORS.muted[3])
    Kit.SetFontSize(maxLbl, 8.5, "")
    maxLbl:SetText("--")

    local midLbl = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    midLbl:SetPoint("RIGHT", plot, "LEFT", -4, 0)
    midLbl:SetJustifyH("RIGHT")
    midLbl:SetTextColor(Kit.COLORS.dim[1], Kit.COLORS.dim[2], Kit.COLORS.dim[3])
    Kit.SetFontSize(midLbl, 8.5, "")
    midLbl:SetText("--")

    local minLbl = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    minLbl:SetPoint("BOTTOMRIGHT", plot, "BOTTOMLEFT", -4, -1)
    minLbl:SetJustifyH("RIGHT")
    minLbl:SetTextColor(Kit.COLORS.dim[1], Kit.COLORS.dim[2], Kit.COLORS.dim[3])
    Kit.SetFontSize(minLbl, 8.5, "")
    minLbl:SetText("0")

    container.maxLbl = maxLbl
    container.midLbl = midLbl
    container.minLbl = minLbl
    container.plotH = plotH
    container.numCols = cols

    local innerW = plotW - 2

    container.fills = {}
    container.caps = {}
    container.bgFills = dualLayer and {} or nil
    container.bgCaps = dualLayer and {} or nil
    container.eventTicks = {}
    container.colX = {}
    container.colW = {}
    container._colHasData = {}
    container._colVals = {}
    container._colBgVals = {}
    container._colFlags = {}
    container._colTimeLabels = {}
    container._colTimestamps = {}
    container._sampleStepSec = 1

    for i = 1, cols do
        local x0 = math.floor(((i - 1) * innerW) / cols)
        local x1 = math.floor((i * innerW) / cols)
        local xPos = 1 + x0
        local colW = math.max(1, x1 - x0)
        container.colX[i] = xPos
        container.colW[i] = colW

        if dualLayer then
            local bgFill = plot:CreateTexture(nil, "ARTWORK", nil, 0)
            bgFill:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", xPos, 1)
            bgFill:SetSize(colW, 1)
            bgFill:SetColorTexture(0.26, 0.48, 0.74, 0.28)
            bgFill:Hide()
            container.bgFills[i] = bgFill

            local bgCap = plot:CreateTexture(nil, "ARTWORK", nil, 1)
            bgCap:SetPoint("TOPLEFT", bgFill, "TOPLEFT", 0, 0)
            bgCap:SetSize(colW, 1)
            bgCap:SetColorTexture(0.42, 0.72, 1.00, 0.85)
            bgCap:Hide()
            container.bgCaps[i] = bgCap
        end

        local fill = plot:CreateTexture(nil, "ARTWORK", nil, 2)
        fill:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", xPos, 1)
        fill:SetSize(colW, 1)
        fill:SetColorTexture(0.26, 0.88, 0.50, 0.34)
        fill:Hide()
        container.fills[i] = fill

        local cap = plot:CreateTexture(nil, "ARTWORK", nil, 3)
        cap:SetPoint("TOPLEFT", fill, "TOPLEFT", 0, 0)
        cap:SetSize(colW, 2)
        cap:SetColorTexture(0.26, 0.88, 0.50, 0.98)
        cap:Hide()
        container.caps[i] = cap

        local evTick = plot:CreateTexture(nil, "OVERLAY", nil, 2)
        evTick:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", xPos, 1)
        evTick:SetSize(colW, 3)
        evTick:SetColorTexture(1.0, 0.30, 0.35, 0.95)
        evTick:Hide()
        container.eventTicks[i] = evTick
    end

    -- Hover crosshair & column highlight (0 CPU cost when mouse is outside plot)
    local hoverHighlight = plot:CreateTexture(nil, "OVERLAY", nil, 3)
    hoverHighlight:SetColorTexture(1.0, 1.0, 1.0, 0.14)
    hoverHighlight:Hide()
    container.hoverHighlight = hoverHighlight

    local hoverLine = plot:CreateTexture(nil, "OVERLAY", nil, 4)
    hoverLine:SetColorTexture(0.85, 0.95, 1.0, 0.78)
    hoverLine:Hide()
    container.hoverLine = hoverLine

    function container:SetHoverCol(colIdx)
        if colIdx and colIdx >= 1 and colIdx <= self.numCols and self._colHasData[colIdx] then
            local x = self.colX[colIdx]
            local w = self.colW[colIdx]
            self.hoverHighlight:ClearAllPoints()
            self.hoverHighlight:SetPoint("BOTTOMLEFT", self.plot, "BOTTOMLEFT", x, 1)
            self.hoverHighlight:SetSize(w, self.plotH - 2)
            self.hoverHighlight:Show()

            self.hoverLine:ClearAllPoints()
            self.hoverLine:SetPoint("BOTTOMLEFT", self.plot, "BOTTOMLEFT", x + math.floor(w / 2), 1)
            self.hoverLine:SetSize(1, self.plotH - 2)
            self.hoverLine:Show()
            self._hoveredCol = colIdx
        else
            self.hoverHighlight:Hide()
            self.hoverLine:Hide()
            self._hoveredCol = nil
        end
    end

    if opts.interactive ~= false then
        plot:EnableMouse(true)
        if opts.dragParent then
            plot:RegisterForDrag("LeftButton")
            plot:SetScript("OnDragStart", function()
                local dp = opts.dragParent
                if dp and dp:GetScript("OnDragStart") then
                    dp:GetScript("OnDragStart")(dp)
                end
            end)
            plot:SetScript("OnDragStop", function()
                local dp = opts.dragParent
                if dp and dp:GetScript("OnDragStop") then
                    dp:GetScript("OnDragStop")(dp)
                end
            end)
        end
        plot:SetScript("OnEnter", function(self)
            local c = self._chart
            c._lastCursorCol = nil
            c._needsHoverRefresh = true
            self:SetScript("OnUpdate", onPlotHoverUpdate)
            onPlotHoverUpdate(self)
        end)
        local function clearPlotHover(self)
            self:SetScript("OnUpdate", nil)
            local c = self._chart
            c._lastCursorCol = nil
            if c.syncGroup then
                c.syncGroup:Clear()
            else
                c:SetHoverCol(nil)
                if GameTooltip:IsOwned(self) then
                    GameTooltip:Hide()
                end
            end
        end
        plot:SetScript("OnLeave", clearPlotHover)
        plot:SetScript("OnHide", clearPlotHover)
    end

    return container
end

local function updateBarTexture(tex, h, r, g, b, a)
    local changed = false
    if tex._h ~= h then
        tex:SetHeight(h)
        tex._h = h
        changed = true
    end
    if tex._r ~= r or tex._g ~= g or tex._b ~= b or tex._a ~= a then
        tex:SetColorTexture(r, g, b, a)
        tex._r, tex._g, tex._b, tex._a = r, g, b, a
        changed = true
    end
    if not tex._shown then
        tex:Show()
        tex._shown = true
        changed = true
    end
    return changed
end

local function hideBarTexture(tex)
    if tex._shown then
        tex:Hide()
        tex._shown = false
        return true
    end
    return false
end

local function updateEventTick(tick, flags)
    if not tick then
        return
    end
    if flags and flags > 0 and ns.stats and ns.stats.HasEventFlag then
        local r, g, b
        if ns.stats.HasEventFlag(flags, ns.stats.EVENT_FREEZE) or ns.stats.HasEventFlag(flags, ns.stats.EVENT_BW_STALL) then
            r, g, b = 1.0, 0.25, 0.32
        elseif ns.stats.HasEventFlag(flags, ns.stats.EVENT_ADDON_SPIKE)
            or ns.stats.HasEventFlag(flags, ns.stats.EVENT_PING_SPIKE)
            or ns.stats.HasEventFlag(flags, ns.stats.EVENT_STUTTER) then
            r, g, b = 1.0, 0.78, 0.22
        else
            r, g, b = 0.30, 0.85, 1.0
        end
        if tick._r ~= r or tick._g ~= g or tick._b ~= b then
            tick:SetColorTexture(r, g, b, 0.95)
            tick._r, tick._g, tick._b = r, g, b
        end
        if not tick._shown then
            tick:Show()
            tick._shown = true
        end
    else
        if tick._shown then
            tick:Hide()
            tick._shown = false
        end
    end
end

local function setTextCached(fs, text)
    if fs._lastText ~= text then
        fs._lastText = text
        fs:SetText(text)
    end
end

local function updateChartSummaryCached(chart, hasData, summaryFmt, observedMin, latest, fgMax, bgMax, ctx)
    if not (hasData and summaryFmt) then
        chart._sumValid = false
        setTextCached(chart.summary, "--")
        return
    end
    local isTableCtx = (type(ctx) == "table")
    local qMin = math.floor((observedMin or 0) * 100 + 0.5)
    local qNow = math.floor((latest or 0) * 100 + 0.5)
    local qMax = math.floor((fgMax or 0) * 100 + 0.5)
    local qBg = math.floor((bgMax or 0) * 100 + 0.5)
    local qCtx = type(ctx) == "number" and math.floor(ctx * 10 + 0.5) or ctx
    if not isTableCtx and chart._sumValid
        and chart._sumFmt == summaryFmt
        and chart._sumMin == qMin
        and chart._sumNow == qNow
        and chart._sumMax == qMax
        and chart._sumBg == qBg
        and chart._sumCtx == qCtx
    then
        return
    end
    chart._sumValid = not isTableCtx
    chart._sumFmt = summaryFmt
    chart._sumMin = qMin
    chart._sumNow = qNow
    chart._sumMax = qMax
    chart._sumBg = qBg
    chart._sumCtx = qCtx
    setTextCached(chart.summary, summaryFmt(observedMin or 0, latest, fgMax, bgMax, ctx))
end

local function setColorCached(tex, r, g, b, a)
    if tex._cr ~= r or tex._cg ~= g or tex._cb ~= b or tex._ca ~= a then
        tex._cr, tex._cg, tex._cb, tex._ca = r, g, b, a
        tex:SetColorTexture(r, g, b, a)
    end
end

local function setTextColorCached(fs, r, g, b)
    if fs._tr ~= r or fs._tg ~= g or fs._tb ~= b then
        fs._tr, fs._tg, fs._tb = r, g, b
        fs:SetTextColor(r, g, b)
    end
end

function Kit.UpdateAreaChart(chart, ring, steps, colorFn, summaryFmt, bgRing, ctx, eventRing, timeRing)
    local dbg = ns.db and ns.db.debug
    local t0 = dbg and ns.DebugNowMs() or nil

    local cols = chart.numCols
    local count = ring.count
    local cap = ring.capacity
    local base = ring.head - count
    local rVals = ring.values
    local fgMax = 0
    local bgMax = 0
    local observedMin = nil
    local latest = 0

    local ignoreZero = chart.ignoreZeroMin and true or false
    for i = 1, count do
        local slot = base + i
        if slot <= 0 then slot = slot + cap end
        local v = rVals[slot] or 0
        if v > fgMax then fgMax = v end
        if (not ignoreZero or v > 0) and (observedMin == nil or v < observedMin) then
            observedMin = v
        end
        if i == count then latest = v end
    end

    local bgVals, bgCount, bgCap, bgBase = nil, 0, 1, 0
    if bgRing then
        bgVals = bgRing.values
        bgCount = bgRing.count
        bgCap = bgRing.capacity
        bgBase = bgRing.head - bgCount
        for i = 1, bgCount do
            local bslot = bgBase + i
            if bslot <= 0 then bslot = bslot + bgCap end
            local bv = bgVals[bslot] or 0
            if bv > bgMax then bgMax = bv end
        end
    end

    local evVals, evCount, evCap, evBase = nil, 0, 1, 0
    if eventRing and eventRing.count > 0 then
        evVals = eventRing.values
        evCount = eventRing.count
        evCap = eventRing.capacity
        evBase = eventRing.head - evCount
    end

    local tsVals, tsCount, tsCap, tsBase = nil, 0, 1, 0
    if timeRing and timeRing.count > 0 then
        tsVals = timeRing.values
        tsCount = timeRing.count
        tsCap = timeRing.capacity
        tsBase = timeRing.head - tsCount
    end

    local observedMax = math.max(fgMax, bgMax)
    local ceiling = Kit.SnapCeiling(observedMax, steps)
    if chart._lastCeiling ~= ceiling then
        chart._lastCeiling = ceiling
        chart.maxLbl:SetText(Kit.FormatAxisTick(ceiling))
        chart.midLbl:SetText(Kit.FormatAxisTick(ceiling / 2))
    end

    updateChartSummaryCached(chart, count > 0 and (not ignoreZero or observedMin ~= nil), summaryFmt, observedMin, latest, fgMax, bgMax, ctx)

    local maxH = chart.plotH - 2
    local offset = cols - count
    local barsUpdated = 0
    local barsSkipped = 0
    chart._sampleStepSec = (ns.db and ns.db.sampleInterval) or 1.0

    for i = 1, cols do
        local fill = chart.fills[i]
        local capTex = chart.caps[i]
        local bgFill = chart.bgFills and chart.bgFills[i] or nil
        local bgCapTex = chart.bgCaps and chart.bgCaps[i] or nil
        local evTick = chart.eventTicks and chart.eventTicks[i] or nil
        local idx = i - offset

        if idx >= 1 and idx <= count then
            local slot = base + idx
            if slot <= 0 then slot = slot + cap end
            local v = rVals[slot] or 0
            local r, g, b = colorFn(v)
            chart._colHasData[i] = true
            chart._colVals[i] = v
            chart._colTimeLabels[i] = nil

            local colChanged
            if v > 0 then
                local ratio = math.min(1, v / ceiling)
                local h = math.max(2, math.floor(ratio * maxH + 0.5))
                local c1 = updateBarTexture(fill, h, r, g, b, 0.30)
                local c2 = updateBarTexture(capTex, h < 2 and h or 2, r, g, b, 0.98)
                colChanged = c1 or c2
            else
                local c1 = updateBarTexture(fill, 1, r, g, b, 0.20)
                local c2 = updateBarTexture(capTex, 1, r, g, b, 0.70)
                colChanged = c1 or c2
            end
            if colChanged then
                barsUpdated = barsUpdated + 1
            else
                barsSkipped = barsSkipped + 1
            end

            if bgFill and bgCapTex and bgVals and idx <= bgCount then
                local bslot = bgBase + idx
                if bslot <= 0 then bslot = bslot + bgCap end
                local bv = bgVals[bslot] or 0
                chart._colBgVals[i] = bv
                if bv > 0 then
                    local bRatio = math.min(1, bv / ceiling)
                    local bh = math.max(2, math.floor(bRatio * maxH + 0.5))
                    local bc = false
                    if bgFill._h ~= bh then
                        bgFill:SetHeight(bh)
                        bgFill._h = bh
                        bc = true
                    end
                    if not bgFill._shown then
                        bgFill:Show()
                        bgFill._shown = true
                        bc = true
                    end
                    if not bgCapTex._shown then
                        bgCapTex:Show()
                        bgCapTex._shown = true
                        bc = true
                    end
                    if bc then barsUpdated = barsUpdated + 1 else barsSkipped = barsSkipped + 1 end
                else
                    local bc1 = hideBarTexture(bgFill)
                    local bc2 = hideBarTexture(bgCapTex)
                    if bc1 or bc2 then barsUpdated = barsUpdated + 1 else barsSkipped = barsSkipped + 1 end
                end
            elseif bgFill and bgCapTex then
                chart._colBgVals[i] = nil
                local bc1 = hideBarTexture(bgFill)
                local bc2 = hideBarTexture(bgCapTex)
                if bc1 or bc2 then barsUpdated = barsUpdated + 1 else barsSkipped = barsSkipped + 1 end
            else
                chart._colBgVals[i] = nil
            end

            local evFlag = 0
            if evVals then
                local evIdx = evCount - (count - idx)
                if evIdx >= 1 and evIdx <= evCount then
                    local eslot = evBase + evIdx
                    if eslot <= 0 then eslot = eslot + evCap end
                    evFlag = evVals[eslot] or 0
                end
            end
            chart._colFlags[i] = evFlag
            updateEventTick(evTick, evFlag)

            local tsVal = nil
            if tsVals then
                local tsIdx = tsCount - (count - idx)
                if tsIdx >= 1 and tsIdx <= tsCount then
                    local tslot = tsBase + tsIdx
                    if tslot <= 0 then tslot = tslot + tsCap end
                    tsVal = tsVals[tslot]
                end
            end
            chart._colTimestamps[i] = tsVal
        else
            chart._colHasData[i] = false
            chart._colVals[i] = nil
            chart._colBgVals[i] = nil
            chart._colFlags[i] = 0
            chart._colTimeLabels[i] = nil
            chart._colTimestamps[i] = nil
            updateEventTick(evTick, 0)
            local c1 = hideBarTexture(fill)
            local c2 = hideBarTexture(capTex)
            if c1 or c2 then barsUpdated = barsUpdated + 1 else barsSkipped = barsSkipped + 1 end
            if bgFill and bgCapTex then
                local bc1 = hideBarTexture(bgFill)
                local bc2 = hideBarTexture(bgCapTex)
                if bc1 or bc2 then barsUpdated = barsUpdated + 1 else barsSkipped = barsSkipped + 1 end
            end
        end
    end

    if chart._hoveredCol then
        chart._needsHoverRefresh = true
    end

    if dbg then
        ns.DebugCountBars(barsUpdated, barsSkipped)
        ns.DebugRecord("updateAreaChart", ns.DebugNowMs() - t0)
    end
end

-- Flat-array variant for multi-minute bucketed timelines and saved Session Replay graphs.
function Kit.UpdateAreaChartFromArrays(chart, vals, count, steps, colorFn, summaryFmt, bgVals, evFlags, timeLabels, ctx, stepSec)
    local dbg = ns.db and ns.db.debug
    local t0 = dbg and ns.DebugNowMs() or nil

    local cols = chart.numCols
    count = math.min(count or 0, cols)
    local fgMax = 0
    local bgMax = 0
    local observedMin = nil
    local latest = 0

    for i = 1, count do
        local v = vals[i] or 0
        if v > fgMax then fgMax = v end
        if (not chart.ignoreZeroMin or v > 0) and (observedMin == nil or v < observedMin) then
            observedMin = v
        end
        if i == count then latest = v end
    end
    if bgVals then
        for i = 1, count do
            local bv = bgVals[i] or 0
            if bv > bgMax then bgMax = bv end
        end
    end

    local observedMax = math.max(fgMax, bgMax)
    local ceiling = Kit.SnapCeiling(observedMax, steps)
    if chart._lastCeiling ~= ceiling then
        chart._lastCeiling = ceiling
        chart.maxLbl:SetText(Kit.FormatAxisTick(ceiling))
        chart.midLbl:SetText(Kit.FormatAxisTick(ceiling / 2))
    end

    updateChartSummaryCached(chart, count > 0 and (not chart.ignoreZeroMin or observedMin ~= nil), summaryFmt, observedMin, latest, fgMax, bgMax, ctx)

    local maxH = chart.plotH - 2
    local offset = cols - count
    local barsUpdated = 0
    local barsSkipped = 0
    chart._sampleStepSec = stepSec or 1

    for i = 1, cols do
        local fill = chart.fills[i]
        local cap = chart.caps[i]
        local bgFill = chart.bgFills and chart.bgFills[i] or nil
        local bgCap = chart.bgCaps and chart.bgCaps[i] or nil
        local evTick = chart.eventTicks and chart.eventTicks[i] or nil
        local idx = i - offset

        if idx >= 1 and idx <= count then
            local v = vals[idx] or 0
            local r, g, b = colorFn(v)
            chart._colHasData[i] = true
            chart._colVals[i] = v
            chart._colTimeLabels[i] = timeLabels and timeLabels[idx] or nil

            local colChanged
            if v > 0 then
                local ratio = math.min(1, v / ceiling)
                local h = math.max(2, math.floor(ratio * maxH + 0.5))
                local c1 = updateBarTexture(fill, h, r, g, b, 0.30)
                local c2 = updateBarTexture(cap, h < 2 and h or 2, r, g, b, 0.98)
                colChanged = c1 or c2
            else
                local c1 = updateBarTexture(fill, 1, r, g, b, 0.20)
                local c2 = updateBarTexture(cap, 1, r, g, b, 0.70)
                colChanged = c1 or c2
            end
            if colChanged then barsUpdated = barsUpdated + 1 else barsSkipped = barsSkipped + 1 end

            if bgFill and bgCap and bgVals then
                local bv = bgVals[idx] or 0
                chart._colBgVals[i] = bv
                if bv > 0 then
                    local bRatio = math.min(1, bv / ceiling)
                    local bh = math.max(2, math.floor(bRatio * maxH + 0.5))
                    local bc = false
                    if bgFill._h ~= bh then
                        bgFill:SetHeight(bh)
                        bgFill._h = bh
                        bc = true
                    end
                    if not bgFill._shown then
                        bgFill:Show()
                        bgFill._shown = true
                        bc = true
                    end
                    if not bgCap._shown then
                        bgCap:Show()
                        bgCap._shown = true
                        bc = true
                    end
                    if bc then barsUpdated = barsUpdated + 1 else barsSkipped = barsSkipped + 1 end
                else
                    local bc1 = hideBarTexture(bgFill)
                    local bc2 = hideBarTexture(bgCap)
                    if bc1 or bc2 then barsUpdated = barsUpdated + 1 else barsSkipped = barsSkipped + 1 end
                end
            else
                chart._colBgVals[i] = nil
                if bgFill and bgCap then
                    local bc1 = hideBarTexture(bgFill)
                    local bc2 = hideBarTexture(bgCap)
                    if bc1 or bc2 then barsUpdated = barsUpdated + 1 else barsSkipped = barsSkipped + 1 end
                end
            end

            local evFlag = evFlags and (evFlags[idx] or 0) or 0
            chart._colFlags[i] = evFlag
            updateEventTick(evTick, evFlag)
        else
            chart._colHasData[i] = false
            chart._colVals[i] = nil
            chart._colBgVals[i] = nil
            chart._colFlags[i] = 0
            chart._colTimeLabels[i] = nil
            updateEventTick(evTick, 0)
            local c1 = hideBarTexture(fill)
            local c2 = hideBarTexture(cap)
            if c1 or c2 then barsUpdated = barsUpdated + 1 else barsSkipped = barsSkipped + 1 end
            if bgFill and bgCap then
                local bc1 = hideBarTexture(bgFill)
                local bc2 = hideBarTexture(bgCap)
                if bc1 or bc2 then barsUpdated = barsUpdated + 1 else barsSkipped = barsSkipped + 1 end
            end
        end
    end

    if chart._hoveredCol then
        chart._needsHoverRefresh = true
    end

    if dbg then
        ns.DebugCountBars(barsUpdated, barsSkipped)
        ns.DebugRecord("updateAreaChart", ns.DebugNowMs() - t0)
    end
end

-- ============================================================================
-- Main HUD (Full Card Mode + Compact Single-Line Strip Mode)
-- ============================================================================

local HUD_WIDTH = 300
local COMPACT_WIDTH = 308
local COMPACT_HEIGHT = 26
local PAD = 8
local HEADER_H = 24
local CARD_H = 40
local CARD_GAP = 6
local CHART_PLOT_H = 38

local mainFrame = nil
local fullBody = nil
local compactBar = nil
local headerBar = nil
local compactBtn, dashBtn, lockBtn, closeBtn = nil, nil, nil, nil
local cText, cExpandBtn, cDashBtn = nil, nil, nil
local cards = {}
local ribbonLeft, ribbonRight = nil, nil
local graphPills = {}
local charts = {}

local GRAPH_ORDER = {
    { key = "fps",       pill = "FPS",   title = "FPS (60s)",             dual = false, fgLabel = "FPS",        valFmt = "%.1f fps" },
    { key = "ping",      pill = "Ping",  title = "World Ping (ms)",       dual = false, fgLabel = "World Ping", valFmt = "%.0f ms" },
    { key = "loss",      pill = "Loss",  title = "Net Loss (%)",          dual = false, fgLabel = "Est. Loss",  valFmt = "%.1f%%" },
    { key = "frametime", pill = "Frame", title = "Frame Time Peak (ms)",  dual = false, fgLabel = "Peak Frame", valFmt = "%.1f ms" },
    { key = "bandwidth", pill = "BW",    title = "Bandwidth In (KB/s)",   dual = false, fgLabel = "BW In",      valFmt = "%.2f KB/s" },
    { key = "cpu",       pill = "CPU",   title = "CPU Addons / App (ms)", dual = true,  fgLabel = "Addons CPU", valFmt = "%.3f ms", bgLabel = "App CPU", bgFmt = "%.2f ms" },
    { key = "memory",    pill = "Mem",   title = "UI Lua Memory (MB)",    dual = false, fgLabel = "Lua Heap",   valFmt = "%.1f MB" },
}

local function createKpiCard(parent, width, title)
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local card = CreateFrame("Frame", nil, parent, template)
    card:SetSize(width, CARD_H)
    Kit.ApplyFlatBackdrop(card, Kit.COLORS.card, Kit.COLORS.cardBorder)

    local accent = card:CreateTexture(nil, "ARTWORK")
    accent:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -1)
    accent:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 1, 1)
    accent:SetWidth(3)
    accent:SetColorTexture(unpack(Kit.COLORS.good))
    card.accent = accent

    local lbl = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lbl:SetPoint("TOPLEFT", card, "TOPLEFT", 8, -5)
    lbl:SetTextColor(Kit.COLORS.muted[1], Kit.COLORS.muted[2], Kit.COLORS.muted[3])
    Kit.SetFontSize(lbl, 9, "")
    lbl:SetText(title)
    card.label = lbl

    local topRight = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    topRight:SetPoint("TOPRIGHT", card, "TOPRIGHT", -6, -5)
    topRight:SetJustifyH("RIGHT")
    topRight:SetTextColor(Kit.COLORS.dim[1], Kit.COLORS.dim[2], Kit.COLORS.dim[3])
    Kit.SetFontSize(topRight, 9, "")
    topRight:SetText("")
    card.topRight = topRight

    local mainVal = card:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    mainVal:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 8, 5)
    Kit.SetFontSize(mainVal, 14, "")
    mainVal:SetText("--")
    card.mainVal = mainVal

    local subVal = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    subVal:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -6, 6)
    subVal:SetJustifyH("RIGHT")
    subVal:SetTextColor(Kit.COLORS.muted[1], Kit.COLORS.muted[2], Kit.COLORS.muted[3])
    Kit.SetFontSize(subVal, 9, "")
    subVal:SetText("")
    card.subVal = subVal

    return card
end

local function anchorTooltipToHud(anchorFrame)
    local target = anchorFrame or mainFrame
    GameTooltip:SetOwner(target, "ANCHOR_NONE")
    GameTooltip:ClearAllPoints()

    local uiScale = UIParent and UIParent:GetEffectiveScale() or 1
    local frameScale = target:GetEffectiveScale() or uiScale
    local ratio = (uiScale > 0) and (frameScale / uiScale) or 1

    local left = (target:GetLeft() or 0) * ratio
    local right = (target:GetRight() or 0) * ratio
    local top = (target:GetTop() or 0) * ratio
    local bottom = (target:GetBottom() or 0) * ratio
    local screenW = UIParent and UIParent:GetWidth() or 1200
    local screenH = UIParent and UIParent:GetHeight() or 800

    local spaceRight = screenW - right
    local spaceLeft = left
    local placeRight = spaceRight >= spaceLeft

    if ns.db and ns.db.compact then
        local spaceBelow = bottom
        local spaceAbove = screenH - top
        local placeBelow = (spaceBelow >= 320) or (spaceBelow >= spaceAbove)
        if placeBelow then
            if placeRight then
                GameTooltip:SetPoint("TOPLEFT", target, "BOTTOMLEFT", 0, -6)
            else
                GameTooltip:SetPoint("TOPRIGHT", target, "BOTTOMRIGHT", 0, -6)
            end
        else
            if placeRight then
                GameTooltip:SetPoint("BOTTOMLEFT", target, "TOPLEFT", 0, 6)
            else
                GameTooltip:SetPoint("BOTTOMRIGHT", target, "TOPRIGHT", 0, 6)
            end
        end
    else
        local alignTop = top >= 320
        if placeRight then
            if alignTop then
                GameTooltip:SetPoint("TOPLEFT", target, "TOPRIGHT", 8, 0)
            else
                GameTooltip:SetPoint("BOTTOMLEFT", target, "BOTTOMRIGHT", 8, 0)
            end
        else
            if alignTop then
                GameTooltip:SetPoint("TOPRIGHT", target, "TOPLEFT", -8, 0)
            else
                GameTooltip:SetPoint("BOTTOMRIGHT", target, "BOTTOMLEFT", -8, 0)
            end
        end
    end
end

local lastTooltipCpuAt = 0

local function populateTooltip(anchorFrame, refreshCpu)
    if not ns.stats then
        return
    end
    local dbg = ns.db and ns.db.debug
    local t0 = dbg and ns.DebugNowMs() or nil

    if refreshCpu then
        local now = GetTime()
        if (now - lastTooltipCpuAt) >= 3.0 then
            lastTooltipCpuAt = now
            ns.stats.RefreshAddonCpu()
        end
    end

    local cur = ns.stats.current
    local env = ns.stats.environment or {}
    local probe = ns.probe and ns.probe.GetState() or nil
    local session = ns.recorder and ns.recorder.GetActiveSession() or nil

    anchorTooltipToHud(anchorFrame)
    GameTooltip:ClearLines()
    GameTooltip:AddDoubleLine("PerfScope", "v" .. ns.version, 0.30, 0.76, 0.98, 0.65, 0.72, 0.80)

    if env.clientVersion then
        GameTooltip:AddDoubleLine(
            "Client / GPU",
            string.format("%s (%s) | %s", tostring(env.clientVersion), tostring(env.interfaceVersion), tostring(env.gxApi or "?")),
            0.58, 0.65, 0.75, 0.85, 0.90, 0.95
        )
    end

    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Performance", 1.0, 0.82, 0.25)
    GameTooltip:AddDoubleLine("FPS / 1% Low", string.format("%.1f / %.1f fps", cur.fps, cur.fps1Low), 0.78, 0.84, 0.90, 1, 1, 1)
    GameTooltip:AddDoubleLine("Frame Time (avg / p99 / pk)", string.format("%.1f / %.1f / %.1f ms (±%.1f)", cur.avgFrameMs, cur.p99FrameMs, cur.maxFrameMs, cur.frameJitterMs or 0), 0.78, 0.84, 0.90, 1, 1, 1)
    GameTooltip:AddDoubleLine("Freezes / Stutters", string.format("%d / %d (last %.0f ms)", cur.freezeCount, cur.stutterCount, cur.lastFreezeMs), 0.78, 0.84, 0.90, 1, 1, 1)
    local gcSuffix = string.format("+%.0f KB/s | %d GC", cur.gcRateKBs or 0, cur.gcSweepCount or 0)
    if cur.addonMemKB > 0 then
        GameTooltip:AddDoubleLine("Memory (Addons / Lua)", string.format("%s / %s (%s)", Kit.FormatMemory(cur.addonMemKB), Kit.FormatMemory(cur.luaMemKB), gcSuffix), 0.78, 0.84, 0.90, 1, 1, 1)
    else
        GameTooltip:AddDoubleLine("UI Lua Heap / Churn", string.format("%s (%s)", Kit.FormatMemory(cur.luaMemKB), gcSuffix), 0.78, 0.84, 0.90, 1, 1, 1)
    end
    if cur.profilerEnabled and cur.overallCpuMs then
        GameTooltip:AddDoubleLine(
            "CPU Addons / App / Peak",
            string.format("%.2f / %s / %s ms", cur.overallCpuMs, cur.appCpuMs and string.format("%.2f", cur.appCpuMs) or "?", cur.peakCpuMs and string.format("%.1f", cur.peakCpuMs) or "?"),
            0.78, 0.84, 0.90, 1, 1, 1
        )
    end

    if cur.topCpuAddons and #cur.topCpuAddons > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Top CPU Addons", 1.0, 0.82, 0.25)
        for i = 1, math.min(3, #cur.topCpuAddons) do
            local it = cur.topCpuAddons[i]
            GameTooltip:AddDoubleLine("  " .. it.name, string.format("%.2f ms (pk %s)", it.ms, it.peakMs and string.format("%.1f", it.peakMs) or "?"), 0.72, 0.80, 0.88, 1, 1, 1)
        end
    end

    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Network", 1.0, 0.82, 0.25)
    GameTooltip:AddDoubleLine("Home / World Ping", string.format("%d / %d ms (jitter %.1f)", cur.homePing, cur.worldPing, cur.worldJitter), 0.78, 0.84, 0.90, 1, 1, 1)
    GameTooltip:AddDoubleLine("Bandwidth In / Out", string.format("%.2f / %.2f KB/s [%s]", cur.bwIn, cur.bwOut, cur.worldIpType), 0.78, 0.84, 0.90, 1, 1, 1)
    if probe then
        GameTooltip:AddDoubleLine("Net Health (" .. probe.source .. ")", string.format("%.1f%% [%s] (stalls %d, spikes %d)", probe.lossPct, probe.health, probe.stallTicks, probe.spikeTicks), 0.78, 0.84, 0.90, 1, 1, 1)
    end

    GameTooltip:AddLine(" ")
    local totalSessions = ns.db and ns.db.sessions and #ns.db.sessions or 0
    if session then
        GameTooltip:AddDoubleLine("Recording", string.format("ON (%d samples | %d saved)", #session.samples, totalSessions), 0.26, 0.88, 0.50, 0.85, 0.90, 0.95)
    else
        GameTooltip:AddDoubleLine("Recording", string.format("OFF (%d saved sessions)", totalSessions), 0.65, 0.70, 0.78, 0.85, 0.90, 0.95)
    end
    GameTooltip:AddLine("Click [D] for full Dashboard | Drag to move", 0.52, 0.64, 0.78)
    GameTooltip:Show()

    if dbg then
        ns.DebugRecord("tooltipPopulate", ns.DebugNowMs() - t0)
    end
end

local function pinTopLeft(saveToDb)
    if not mainFrame then
        return
    end
    local left = mainFrame:GetLeft()
    local top = mainFrame:GetTop()
    local uiTop = UIParent and UIParent:GetTop()
    if not (left and top and uiTop) then
        return
    end
    local frameScale = mainFrame:GetEffectiveScale() or 1
    local uiScale = UIParent:GetEffectiveScale() or 1
    if frameScale <= 0 then
        return
    end
    local x = math.floor(left + 0.5)
    local y = math.floor((top - (uiTop * uiScale / frameScale)) + 0.5)
    mainFrame:ClearAllPoints()
    mainFrame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", x, y)
    if mainFrame.SetUserPlaced then
        mainFrame:SetUserPlaced(false)
    end
    if saveToDb and ns.db then
        ns.db.position = {
            point = "TOPLEFT",
            relativePoint = "TOPLEFT",
            x = x,
            y = y,
        }
    end
end

function UI.ApplyLayout()
    if not mainFrame or not ns.db then
        return
    end

    local curPoint = mainFrame:GetPoint(1)
    if curPoint and curPoint ~= "TOPLEFT" and (mainFrame:GetHeight() or 0) > 0 then
        pinTopLeft(true)
    end

    local oldScale = mainFrame:GetScale() or 1.0
    local newScale = ns.db.scale or 1.0
    if math.abs(newScale - oldScale) > 0.0001 and newScale > 0 then
        local pt, relTo, relPt, ox, oy = mainFrame:GetPoint(1)
        mainFrame:SetScale(newScale)
        if pt == "TOPLEFT" and ox and oy then
            local ratio = oldScale / newScale
            local nx = math.floor(ox * ratio + 0.5)
            local ny = math.floor(oy * ratio + 0.5)
            mainFrame:ClearAllPoints()
            mainFrame:SetPoint("TOPLEFT", relTo or UIParent, relPt or "TOPLEFT", nx, ny)
            if ns.db.position then
                ns.db.position.point = "TOPLEFT"
                ns.db.position.relativePoint = relPt or "TOPLEFT"
                ns.db.position.x = nx
                ns.db.position.y = ny
            end
        end
    else
        mainFrame:SetScale(newScale)
    end
    local alpha = ns.db.bgAlpha
    if alpha == nil then alpha = 0.84 end
    Kit.ApplyFlatBackdrop(mainFrame, Kit.COLORS.bg, Kit.COLORS.border, alpha)

    if headerBar and headerBar.bg then
        local hdrA = alpha > 0 and math.min(0.96, alpha + 0.10) or 0
        headerBar.bg:SetColorTexture(Kit.COLORS.header[1], Kit.COLORS.header[2], Kit.COLORS.header[3], hdrA)
    end
    for _, card in pairs(cards) do
        Kit.ApplyFlatBackdrop(card, Kit.COLORS.card, Kit.COLORS.cardBorder, alpha)
    end
    if fullBody and fullBody.ribbon then
        Kit.ApplyFlatBackdrop(fullBody.ribbon, Kit.COLORS.plotBg, Kit.COLORS.cardBorder, alpha)
    end
    local plotA = alpha > 0 and math.min(0.96, alpha + 0.10) or 0
    for _, chart in pairs(charts) do
        if chart.plotBg then
            chart.plotBg:SetColorTexture(Kit.COLORS.plotBg[1], Kit.COLORS.plotBg[2], Kit.COLORS.plotBg[3], plotA)
        end
    end
    if charts.fps and charts.fps.header then
        local spanSec = math.max(1, math.floor(60 * (ns.db.sampleInterval or 1.0) + 0.5))
        local spanLbl
        if spanSec >= 60 then
            local m = math.floor(spanSec / 60)
            local s = spanSec % 60
            spanLbl = s == 0 and string.format("%dm", m) or string.format("%dm%ds", m, s)
        else
            spanLbl = string.format("%ds", spanSec)
        end
        charts.fps.header:SetText("FPS (" .. spanLbl .. ")")
        charts.fps.titleText = "FPS (" .. spanLbl .. ")"
    end

    lockBtn.label:SetText(ns.db.locked and "L" or "U")
    lockBtn:SetActive(ns.db.locked, true)
    lockBtn.tooltipText = ns.db.locked and "HUD Locked (click to unlock)" or "HUD Unlocked (click to lock)"

    if ns.db.compact then
        headerBar:Hide()
        fullBody:Hide()
        compactBar:Show()
        mainFrame:SetSize(COMPACT_WIDTH, COMPACT_HEIGHT)
    else
        compactBar:Hide()
        headerBar:Show()
        fullBody:Show()

        local y = -(HEADER_H + PAD)

        -- 2x2 KPI cards
        cards.fps:ClearAllPoints()
        cards.fps:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", PAD, y)
        cards.ping:ClearAllPoints()
        cards.ping:SetPoint("TOPLEFT", cards.fps, "TOPRIGHT", CARD_GAP, 0)
        y = y - CARD_H - CARD_GAP

        cards.net:ClearAllPoints()
        cards.net:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", PAD, y)
        cards.cpu:ClearAllPoints()
        cards.cpu:SetPoint("TOPLEFT", cards.net, "TOPRIGHT", CARD_GAP, 0)
        y = y - CARD_H - CARD_GAP

        -- Status ribbon
        fullBody.ribbon:ClearAllPoints()
        fullBody.ribbon:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", PAD, y)
        y = y - 20 - 5

        -- Graph toggle pill bar
        fullBody.pillBar:ClearAllPoints()
        fullBody.pillBar:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", PAD, y)
        y = y - 18

        for _, spec in ipairs(GRAPH_ORDER) do
            local pill = graphPills[spec.key]
            local chart = charts[spec.key]
            local enabled = ns.db.graphs[spec.key] and true or false
            if pill then
                pill:SetActive(enabled)
            end
            if chart then
                if enabled then
                    y = y - 6
                    chart:ClearAllPoints()
                    chart:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", PAD, y)
                    chart:Show()
                    y = y - (14 + CHART_PLOT_H + 2)
                else
                    chart:Hide()
                end
            end
        end

        mainFrame:SetSize(HUD_WIDTH, math.abs(y) + PAD)
    end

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
    mainFrame:SetScale(ns.db.scale or 1.0)
    local pos = ns.db.position
    mainFrame:ClearAllPoints()
    mainFrame:SetPoint(pos.point or "TOPLEFT", UIParent, pos.relativePoint or "TOPLEFT", pos.x or 24, pos.y or -120)
    if mainFrame.SetUserPlaced then
        mainFrame:SetUserPlaced(false)
    end
end

local function fmtHudFps(lo, nowVal, hi)
    return string.format("min %.0f  now %.0f  max %.0f", lo, nowVal, hi)
end
local function fmtHudPing(lo, nowVal, hi)
    return string.format("min %.0f  now %.0f  max %.0f ms", lo, nowVal, hi)
end
local function fmtHudLoss(_, nowVal, hi, _, health)
    return string.format("now %.1f%%  pk %.1f%% [%s]", nowVal, hi, health or "Good")
end
local function fmtHudFrame(_, nowVal, hi, _, jitterMs)
    return string.format("now %.1f  pk %.1f  ±%.1f ms", nowVal, hi, jitterMs or 0)
end
local function fmtHudBw(_, nowVal, hi)
    return string.format("in %.1f  pk %.1f KB/s", nowVal, hi)
end
local function fmtHudCpu(_, nowVal, fgHi, _, appCpuMs)
    return string.format("|cff42e080add|r %.2f (pk %.2f)  |cff6bb8ffapp|r %.1f", nowVal, fgHi, appCpuMs or 0)
end
local function fmtHudMem(_, nowVal, _, _, gcRateKBs)
    return string.format("%.1f MB  +%.0f KB/s", nowVal, gcRateKBs or 0)
end

function UI.Refresh(cur)
    if not mainFrame or not cur then
        return
    end

    local dbg = ns.db and ns.db.debug
    local t0 = dbg and ns.DebugNowMs() or nil
    local memBefore = dbg and collectgarbage("count") or nil

    local probe = ns.probe and ns.probe.GetState() or nil
    local lossPct = probe and probe.lossPct or 0
    local health = probe and probe.health or "Good"
    local memKB = cur.luaMemKB > 0 and cur.luaMemKB or cur.addonMemKB

    if not mainFrame:IsShown() then
        return
    end

    if ns.db.compact then
        local qFps = math.floor(cur.fps + 0.5)
        local qPing = cur.worldPing or 0
        local qLoss = math.floor(lossPct * 10 + 0.5)
        local qCpu = cur.overallCpuMs and math.floor(cur.overallCpuMs * 100 + 0.5) or -1
        if cText._qFps ~= qFps or cText._qPing ~= qPing or cText._qLoss ~= qLoss or cText._qCpu ~= qCpu then
            cText._qFps, cText._qPing, cText._qLoss, cText._qCpu = qFps, qPing, qLoss, qCpu
            local fr, fg, fb = Kit.FpsColor(cur.fps)
            local pr, pg, pb = Kit.PingColor(qPing)
            local lr, lg, lb = Kit.LossColor(lossPct)
            local sep = "|cff3d4f63 || |r"
            local fpsHex = string.format("|cff%02x%02x%02x%.0f|r |cff8fa2b8FPS|r", fr * 255, fg * 255, fb * 255, cur.fps)
            local pingHex
            if qPing > 0 then
                pingHex = string.format("|cff%02x%02x%02x%dms|r", pr * 255, pg * 255, pb * 255, qPing)
            else
                pingHex = "|cff8fa2b8--ms|r"
            end
            local lossHex = string.format("|cff%02x%02x%02x%.1f%%|r", lr * 255, lg * 255, lb * 255, lossPct)
            local cpuStr
            if cur.overallCpuMs then
                local cr, cg, cb = Kit.CpuColor(cur.overallCpuMs)
                cpuStr = string.format("|cff8fa2b8AddOns|r |cff%02x%02x%02x%.2fms|r", cr * 255, cg * 255, cb * 255, cur.overallCpuMs)
            else
                cpuStr = "|cff8fa2b8AddOns|r n/a"
            end
            cText:SetText(fpsHex .. sep .. pingHex .. sep .. lossHex .. sep .. cpuStr)
        end
        if dbg then
            local memAfter = collectgarbage("count") or memBefore
            ns.DebugRecord("uiRefresh", ns.DebugNowMs() - t0, math.max(0, memAfter - memBefore))
        end
        return
    end

    -- KPI 1: FPS (quantized numeric guards skip string.format allocations when unchanged)
    do
        local r, g, b = Kit.FpsColor(cur.fps)
        setColorCached(cards.fps.accent, r, g, b, 0.95)
        setTextColorCached(cards.fps.mainVal, r, g, b)
        local qFps = math.floor(cur.fps + 0.5)
        if cards.fps._qFps ~= qFps then
            cards.fps._qFps = qFps
            cards.fps.mainVal:SetText(string.format("%d", qFps))
        end
        local q1L = math.floor(cur.fps1Low + 0.5)
        if cards.fps._q1L ~= q1L then
            cards.fps._q1L = q1L
            cards.fps.topRight:SetText(string.format("1%%L %d", q1L))
        end
        local avgMs = cur.avgFrameMs > 0 and cur.avgFrameMs or (cur.fps > 0 and (1000 / cur.fps) or cur.frameMs)
        local qAvg = math.floor(avgMs * 10 + 0.5)
        if cards.fps._qAvg ~= qAvg then
            cards.fps._qAvg = qAvg
            cards.fps.subVal:SetText(string.format("%.1f ms", avgMs))
        end
    end

    -- KPI 2: Ping
    do
        local wp = cur.worldPing or 0
        local hp = cur.homePing or 0
        if wp > 0 then
            local r, g, b = Kit.PingColor(wp)
            setColorCached(cards.ping.accent, r, g, b, 0.95)
            setTextColorCached(cards.ping.mainVal, r, g, b)
            if cards.ping._qWp ~= wp then
                cards.ping._qWp = wp
                cards.ping.mainVal:SetText(string.format("%d ms", wp))
            end
            local qJit = math.floor(cur.worldJitter + 0.5)
            if cards.ping._qJit ~= qJit then
                cards.ping._qJit = qJit
                cards.ping.topRight:SetText(string.format("±%d ms", qJit))
            end
        else
            setColorCached(cards.ping.accent, Kit.COLORS.muted[1], Kit.COLORS.muted[2], Kit.COLORS.muted[3], 0.75)
            setTextColorCached(cards.ping.mainVal, Kit.COLORS.muted[1], Kit.COLORS.muted[2], Kit.COLORS.muted[3])
            if cards.ping._qWp ~= 0 then
                cards.ping._qWp = 0
                cards.ping.mainVal:SetText("--")
            end
            if cards.ping._qJit ~= -1 then
                cards.ping._qJit = -1
                cards.ping.topRight:SetText("")
            end
        end
        if cards.ping._qHp ~= hp then
            cards.ping._qHp = hp
            cards.ping.subVal:SetText(hp > 0 and string.format("H:%d", hp) or "H:--")
        end
    end

    -- KPI 3: Net Health / Loss
    do
        local r, g, b = Kit.LossColor(lossPct)
        setColorCached(cards.net.accent, r, g, b, 0.95)
        setTextColorCached(cards.net.mainVal, r, g, b)
        local qLoss = math.floor(lossPct * 10 + 0.5)
        if cards.net._qLoss ~= qLoss then
            cards.net._qLoss = qLoss
            cards.net.mainVal:SetText(string.format("%.1f%%", lossPct))
        end
        setTextCached(cards.net.topRight, cur.worldIpType ~= "?" and cur.worldIpType or "")
        setTextCached(cards.net.subVal, health)
    end

    -- KPI 4: CPU & Memory
    do
        if cur.profilerEnabled and cur.overallCpuMs then
            local r, g, b = Kit.CpuColor(cur.overallCpuMs)
            setColorCached(cards.cpu.accent, r, g, b, 0.95)
            setTextColorCached(cards.cpu.mainVal, r, g, b)
            local qCpu = cur.overallCpuMs >= 10 and (100000 + math.floor(cur.overallCpuMs * 10 + 0.5)) or math.floor(cur.overallCpuMs * 100 + 0.5)
            if cards.cpu._qCpu ~= qCpu then
                cards.cpu._qCpu = qCpu
                cards.cpu.mainVal:SetText(cur.overallCpuMs >= 10 and string.format("%.1f ms", cur.overallCpuMs) or string.format("%.2f ms", cur.overallCpuMs))
            end
            local qMem = memKB >= 1024 and math.floor(memKB / 102.4 + 0.5) or -math.floor(memKB + 0.5)
            if cards.cpu._qMem ~= qMem then
                cards.cpu._qMem = qMem
                cards.cpu.topRight:SetText(Kit.FormatMemory(memKB))
            end
            local qApp = cur.appCpuMs and (cur.appCpuMs >= 100 and (100000 + math.floor(cur.appCpuMs + 0.5)) or math.floor(cur.appCpuMs * 10 + 0.5)) or -1
            if cards.cpu._qApp ~= qApp then
                cards.cpu._qApp = qApp
                if cur.appCpuMs then
                    cards.cpu.subVal:SetText(cur.appCpuMs >= 100 and string.format("App %.0fms", cur.appCpuMs) or string.format("App %.1fms", cur.appCpuMs))
                else
                    cards.cpu.subVal:SetText("")
                end
            end
        else
            setColorCached(cards.cpu.accent, Kit.COLORS.accent[1], Kit.COLORS.accent[2], Kit.COLORS.accent[3], 1)
            setTextColorCached(cards.cpu.mainVal, Kit.COLORS.text[1], Kit.COLORS.text[2], Kit.COLORS.text[3])
            local qMem = memKB >= 1024 and math.floor(memKB / 102.4 + 0.5) or -math.floor(memKB + 0.5)
            if cards.cpu._qCpu ~= -999 or cards.cpu._qMem ~= qMem then
                cards.cpu._qCpu = -999
                cards.cpu._qMem = qMem
                cards.cpu.mainVal:SetText(Kit.FormatMemory(memKB))
            end
            setTextCached(cards.cpu.topRight, "CPU n/a")
            if cards.cpu._qApp ~= -1 then
                cards.cpu._qApp = -1
                cards.cpu.subVal:SetText("")
            end
        end
    end

    -- Status ribbon
    local qBwIn = math.floor(cur.bwIn * 10 + 0.5)
    local qBwOut = math.floor(cur.bwOut * 10 + 0.5)
    if ribbonLeft._qIn ~= qBwIn or ribbonLeft._qOut ~= qBwOut then
        ribbonLeft._qIn, ribbonLeft._qOut = qBwIn, qBwOut
        ribbonLeft:SetText(string.format("BW  %.1f in / %.1f out KB/s", cur.bwIn, cur.bwOut))
    end
    if ribbonRight._qFrz ~= cur.freezeCount or ribbonRight._qStut ~= cur.stutterCount or ribbonRight._qSpk ~= cur.pingSpikeCount then
        ribbonRight._qFrz, ribbonRight._qStut, ribbonRight._qSpk = cur.freezeCount, cur.stutterCount, cur.pingSpikeCount
        local frzCol = cur.freezeCount > 0 and "|cffff5555" or "|cff8fa2b8"
        local stutCol = cur.stutterCount > 0 and "|cffffc838" or "|cff8fa2b8"
        local spkCol = cur.pingSpikeCount > 0 and "|cffffc838" or "|cff8fa2b8"
        ribbonRight:SetText(string.format("%sFrz %d|r  %sStut %d|r  %sSpk %d|r", frzCol, cur.freezeCount, stutCol, cur.stutterCount, spkCol, cur.pingSpikeCount))
    end

    -- 60-sample area+cap charts (hoisted formatters, real sample timestamps, zero per-tick closures)
    local evRing = ns.stats.history.eventFlags
    local tsRing = ns.stats.history.timestamps
    if charts.fps:IsShown() then
        Kit.UpdateAreaChart(charts.fps, ns.stats.history.fps, Kit.SCALE_STEPS.fps, Kit.FpsColor, fmtHudFps, nil, nil, evRing, tsRing)
    end
    if charts.ping:IsShown() then
        Kit.UpdateAreaChart(charts.ping, ns.stats.history.worldPing, Kit.SCALE_STEPS.ping, Kit.PingColor, fmtHudPing, nil, nil, evRing, tsRing)
    end
    if charts.loss:IsShown() then
        Kit.UpdateAreaChart(charts.loss, ns.stats.history.lossPct, Kit.SCALE_STEPS.loss, Kit.LossColor, fmtHudLoss, nil, health, evRing, tsRing)
    end
    if charts.frametime:IsShown() then
        Kit.UpdateAreaChart(charts.frametime, ns.stats.history.frameMs, Kit.SCALE_STEPS.frametime, Kit.FrameTimeColor, fmtHudFrame, nil, cur.frameJitterMs, evRing, tsRing)
    end
    if charts.bandwidth:IsShown() then
        Kit.UpdateAreaChart(charts.bandwidth, ns.stats.history.bwIn, Kit.SCALE_STEPS.bandwidth, Kit.BwColor, fmtHudBw, nil, nil, evRing, tsRing)
    end
    if charts.cpu:IsShown() then
        Kit.UpdateAreaChart(charts.cpu, ns.stats.history.addonCpuMs, Kit.SCALE_STEPS.cpu, Kit.CpuColor, fmtHudCpu, ns.stats.history.appCpuMs, cur.appCpuMs, evRing, tsRing)
    end
    if charts.memory:IsShown() then
        Kit.UpdateAreaChart(charts.memory, ns.stats.history.memMB, Kit.SCALE_STEPS.memory, Kit.MemColor, fmtHudMem, nil, cur.gcRateKBs, evRing, tsRing)
    end

    if dbg then
        local memAfter = collectgarbage("count") or memBefore
        ns.DebugRecord("uiRefresh", ns.DebugNowMs() - t0, math.max(0, memAfter - memBefore))
    end

    if GameTooltip:IsOwned(mainFrame) then
        populateTooltip(mainFrame, false)
    end
end

local function registerBlizzardSettings()
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then
        return
    end
    local panel = CreateFrame("Frame", "PerfScopeBlizzOptionsPanel")
    panel.name = "PerfScope"

    local panelIcon = panel:CreateTexture(nil, "ARTWORK")
    panelIcon:SetPoint("TOPLEFT", 16, -14)
    panelIcon:SetSize(28, 28)
    panelIcon:SetTexture(ns.iconPath)

    local heading = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    heading:SetPoint("LEFT", panelIcon, "RIGHT", 10, 0)
    heading:SetText("PerfScope  v" .. ns.version)

    local desc = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    desc:SetPoint("TOPLEFT", panelIcon, "BOTTOMLEFT", 0, -10)
    desc:SetTextColor(0.75, 0.80, 0.88)
    desc:SetText("Real-time network, FPS, frame-time, freeze, and addon profiler HUD for WoW Forever.")

    local openBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    openBtn:SetSize(190, 26)
    openBtn:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -14)
    openBtn:SetText("Open PerfScope Dashboard")
    openBtn:SetScript("OnClick", function()
        if ns.dashboard then
            ns.dashboard.Show()
        end
    end)

    local function addCheck(yOffset, label, getter, setter)
        local cb = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
        cb:SetPoint("TOPLEFT", openBtn, "BOTTOMLEFT", 0, yOffset)
        local text = cb.text or cb.Text or _G[cb:GetName() and (cb:GetName() .. "Text") or ""]
        if not text then
            text = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            text:SetPoint("LEFT", cb, "RIGHT", 4, 0)
        end
        text:SetText(label)
        cb:SetScript("OnShow", function(self) self:SetChecked(getter()) end)
        cb:SetScript("OnClick", function(self)
            setter(self:GetChecked() and true or false)
            UI.ApplyLayout()
            UI.Refresh(ns.stats.current)
        end)
        return cb
    end

    addCheck(-14, "Show HUD overlay", function() return ns.db.visible end, function(v) ns.db.visible = v end)
    addCheck(-42, "Compact single-line strip mode", function() return ns.db.compact end, function(v) ns.db.compact = v end)
    addCheck(-70, "Lock HUD position", function() return ns.db.locked end, function(v) ns.db.locked = v end)
    addCheck(-98, "Record session telemetry to SavedVariables", function() return ns.db.recorder.enabled end, function(v)
        if v then ns.recorder.StartSession() else ns.recorder.StopSession() end
    end)

    local category = Settings.RegisterCanvasLayoutCategory(panel, "PerfScope")
    Settings.RegisterAddOnCategory(category)
    UI.settingsCategory = category
end

local function buildUI()
    if mainFrame then
        return
    end

    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    mainFrame = CreateFrame("Frame", "PerfScopeFrame", UIParent, template)
    mainFrame:SetFrameStrata("MEDIUM")
    mainFrame:SetClampedToScreen(true)
    mainFrame:SetMovable(true)
    if mainFrame.SetDontSavePosition then
        mainFrame:SetDontSavePosition(true)
    end
    mainFrame:EnableMouse(true)
    mainFrame:RegisterForDrag("LeftButton")
    Kit.ApplyFlatBackdrop(mainFrame, Kit.COLORS.bg, Kit.COLORS.border, 0.84)

    -- Header bar (Full mode)
    headerBar = CreateFrame("Frame", nil, mainFrame)
    headerBar:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", 1, -1)
    headerBar:SetPoint("TOPRIGHT", mainFrame, "TOPRIGHT", -1, -1)
    headerBar:SetHeight(HEADER_H)

    local hBg = headerBar:CreateTexture(nil, "BACKGROUND")
    hBg:SetAllPoints(headerBar)
    hBg:SetColorTexture(unpack(Kit.COLORS.header))
    headerBar.bg = hBg

    local hLine = headerBar:CreateTexture(nil, "ARTWORK")
    hLine:SetPoint("BOTTOMLEFT", headerBar, "BOTTOMLEFT", 0, 0)
    hLine:SetPoint("BOTTOMRIGHT", headerBar, "BOTTOMRIGHT", 0, 0)
    hLine:SetHeight(1)
    hLine:SetColorTexture(unpack(Kit.COLORS.hairline))

    local brandIcon = headerBar:CreateTexture(nil, "ARTWORK")
    brandIcon:SetPoint("LEFT", headerBar, "LEFT", 6, 0)
    brandIcon:SetSize(16, 16)
    brandIcon:SetTexture(ns.iconPath)

    local title = headerBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    title:SetPoint("LEFT", brandIcon, "RIGHT", 6, 0)
    title:SetTextColor(Kit.COLORS.text[1], Kit.COLORS.text[2], Kit.COLORS.text[3])
    Kit.SetFontSize(title, 11, "")
    title:SetText("PerfScope")

    -- Header action buttons (right to left)
    closeBtn = Kit.CreateButton(headerBar, 18, 16, "X", function()
        ns.db.visible = false
        UI.ApplyLayout()
        ns.Print("HUD hidden. Click PerfScope in the Addon Compartment or run /perfscope show.")
    end, "Hide HUD")
    closeBtn:SetPoint("RIGHT", headerBar, "RIGHT", -5, 0)

    lockBtn = Kit.CreateButton(headerBar, 18, 16, "U", function()
        ns.db.locked = not ns.db.locked
        UI.ApplyLayout()
    end, "Lock / Unlock HUD")
    lockBtn:SetPoint("RIGHT", closeBtn, "LEFT", -3, 0)

    dashBtn = Kit.CreateButton(headerBar, 18, 16, "D", function()
        if ns.dashboard then
            ns.dashboard.Toggle()
        end
    end, "Open Analytics Dashboard")
    dashBtn:SetPoint("RIGHT", lockBtn, "LEFT", -3, 0)

    compactBtn = Kit.CreateButton(headerBar, 18, 16, "", function()
        ns.db.compact = true
        UI.ApplyLayout()
        UI.Refresh(ns.stats.current)
    end, "Switch to Compact Strip")
    local minusBar = compactBtn:CreateTexture(nil, "OVERLAY")
    minusBar:SetPoint("CENTER", compactBtn, "CENTER", 0, 0)
    minusBar:SetSize(8, 2)
    minusBar:SetColorTexture(Kit.COLORS.text[1], Kit.COLORS.text[2], Kit.COLORS.text[3], 0.95)
    compactBtn:SetPoint("RIGHT", dashBtn, "LEFT", -3, 0)

    -- Compact strip bar
    compactBar = CreateFrame("Frame", nil, mainFrame)
    compactBar:SetAllPoints(mainFrame)
    compactBar:Hide()

    local cBrandIcon = compactBar:CreateTexture(nil, "ARTWORK")
    cBrandIcon:SetPoint("LEFT", compactBar, "LEFT", 5, 0)
    cBrandIcon:SetSize(16, 16)
    cBrandIcon:SetTexture(ns.iconPath)

    cText = compactBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    cText:SetPoint("LEFT", cBrandIcon, "RIGHT", 5, 0)
    cText:SetWordWrap(false)
    Kit.SetFontSize(cText, 10, "")
    cText:SetText("--")

    cExpandBtn = Kit.CreateButton(compactBar, 18, 16, "", function()
        ns.db.compact = false
        UI.ApplyLayout()
        UI.Refresh(ns.stats.current)
    end, "Expand to Full HUD")
    local plusH = cExpandBtn:CreateTexture(nil, "OVERLAY")
    plusH:SetPoint("CENTER", cExpandBtn, "CENTER", 0, 0)
    plusH:SetSize(8, 2)
    plusH:SetColorTexture(Kit.COLORS.text[1], Kit.COLORS.text[2], Kit.COLORS.text[3], 0.95)
    local plusV = cExpandBtn:CreateTexture(nil, "OVERLAY")
    plusV:SetPoint("CENTER", cExpandBtn, "CENTER", 0, 0)
    plusV:SetSize(2, 8)
    plusV:SetColorTexture(Kit.COLORS.text[1], Kit.COLORS.text[2], Kit.COLORS.text[3], 0.95)
    cExpandBtn:SetPoint("RIGHT", compactBar, "RIGHT", -5, 0)

    cDashBtn = Kit.CreateButton(compactBar, 18, 16, "D", function()
        if ns.dashboard then
            ns.dashboard.Toggle()
        end
    end, "Open Analytics Dashboard")
    cDashBtn:SetPoint("RIGHT", cExpandBtn, "LEFT", -3, 0)
    cText:SetPoint("RIGHT", cDashBtn, "LEFT", -6, 0)
    cText:SetJustifyH("LEFT")

    -- Full mode body container
    fullBody = CreateFrame("Frame", nil, mainFrame)
    fullBody:SetAllPoints(mainFrame)

    local innerW = HUD_WIDTH - (PAD * 2)
    local cardW = math.floor((innerW - CARD_GAP) / 2)

    cards.fps  = createKpiCard(fullBody, cardW, "FPS")
    cards.ping = createKpiCard(fullBody, cardW, "PING WORLD")
    cards.net  = createKpiCard(fullBody, cardW, "NET LOSS")
    cards.cpu  = createKpiCard(fullBody, cardW, "CPU / LUA")
    cards.cpu.mainVal:SetWidth(76)
    cards.cpu.mainVal:SetWordWrap(false)

    -- Status ribbon
    local ribbon = CreateFrame("Frame", nil, fullBody, template)
    ribbon:SetSize(innerW, 20)
    Kit.ApplyFlatBackdrop(ribbon, Kit.COLORS.plotBg, Kit.COLORS.cardBorder)
    fullBody.ribbon = ribbon

    ribbonLeft = ribbon:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ribbonLeft:SetPoint("LEFT", ribbon, "LEFT", 6, 0)
    ribbonLeft:SetTextColor(0.70, 0.84, 0.96)
    Kit.SetFontSize(ribbonLeft, 9, "")
    ribbonLeft:SetText("BW --")

    ribbonRight = ribbon:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ribbonRight:SetPoint("RIGHT", ribbon, "RIGHT", -6, 0)
    ribbonRight:SetJustifyH("RIGHT")
    Kit.SetFontSize(ribbonRight, 9, "")
    ribbonRight:SetText("Frz 0  Stut 0  Spk 0")

    -- Interactive graph toggle pill bar
    local pillBar = CreateFrame("Frame", nil, fullBody)
    pillBar:SetSize(innerW, 18)
    fullBody.pillBar = pillBar

    local pillGap = 3
    local pillW = math.floor((innerW - (pillGap * (#GRAPH_ORDER - 1))) / #GRAPH_ORDER)
    for idx, spec in ipairs(GRAPH_ORDER) do
        local key = spec.key
        local pill = Kit.CreateButton(pillBar, pillW, 18, spec.pill, function()
            ns.db.graphs[key] = not ns.db.graphs[key]
            UI.ApplyLayout()
            UI.Refresh(ns.stats.current)
        end, "Toggle " .. spec.title .. " graph")
        pill:SetPoint("LEFT", pillBar, "LEFT", (idx - 1) * (pillW + pillGap), 0)
        Kit.SetFontSize(pill.label, 8.5, "")
        graphPills[key] = pill

        charts[key] = Kit.CreateAreaChart(fullBody, innerW, CHART_PLOT_H, spec.title, 60, spec.dual, {
            dragParent = mainFrame,
            fgLabel = spec.fgLabel,
            valFmt = spec.valFmt,
            bgLabel = spec.bgLabel,
            bgFmt = spec.bgFmt,
        })
        if key == "fps" or key == "ping" or key == "memory" then
            charts[key].ignoreZeroMin = true
        end
    end

    mainFrame:SetScript("OnDragStart", function(self)
        if ns.db and not ns.db.locked then
            self:StartMoving()
        end
    end)
    mainFrame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        pinTopLeft(true)
    end)
    mainFrame:SetScript("OnEnter", function(self)
        populateTooltip(self, true)
    end)
    mainFrame:SetScript("OnLeave", function()
        if GameTooltip:IsOwned(mainFrame) then
            GameTooltip:Hide()
        end
    end)
    mainFrame:SetScript("OnHide", function()
        if GameTooltip:IsOwned(mainFrame) then
            GameTooltip:Hide()
        end
    end)

    UI.ApplyPosition()
    UI.ApplyLayout()
    if ns.db and ns.db.position and ns.db.position.point ~= "TOPLEFT" then
        pinTopLeft(true)
    end
    registerBlizzardSettings()
end

-- Global Addon Compartment callbacks declared in PerfScope.toc
function PerfScope_OnAddonCompartmentClick(_, buttonName)
    if not ns.db then
        return
    end
    if IsShiftKeyDown() then
        ns.db.compact = not ns.db.compact
        ns.db.visible = true
        UI.ApplyLayout()
        UI.Refresh(ns.stats.current)
    elseif buttonName == "RightButton" then
        if ns.dashboard then
            ns.dashboard.Toggle()
        end
    else
        ns.db.visible = not ns.db.visible
        UI.ApplyLayout()
        UI.Refresh(ns.stats.current)
    end
end

function PerfScope_OnAddonCompartmentEnter(_, menuButton)
    GameTooltip:SetOwner(menuButton or UIParent, "ANCHOR_LEFT")
    GameTooltip:ClearLines()
    GameTooltip:AddDoubleLine("PerfScope", "v" .. ns.version, 0.30, 0.76, 0.98, 0.7, 0.75, 0.82)
    GameTooltip:AddLine("Left-Click: Toggle HUD", 0.85, 0.90, 0.95)
    GameTooltip:AddLine("Right-Click: Open Analytics Dashboard", 0.85, 0.90, 0.95)
    GameTooltip:AddLine("Shift-Click: Toggle Compact Strip", 0.85, 0.90, 0.95)
    GameTooltip:Show()
end

function PerfScope_OnAddonCompartmentLeave(_, menuButton)
    if not menuButton or GameTooltip:IsOwned(menuButton) then
        GameTooltip:Hide()
    end
end

ns.RegisterCallback("ADDON_INITIALIZED", buildUI)
ns.RegisterCallback("PLAYER_READY", function()
    UI.ApplyPosition()
    UI.ApplyLayout()
end)
ns.RegisterCallback("STATS_UPDATED", UI.Refresh)
ns.RegisterCallback("CONFIG_RESET", function()
    UI.ApplyPosition()
    UI.ApplyLayout()
    UI.Refresh(ns.stats.current)
end)
