local addonName, ns = ...

local Stats = {}
ns.stats = Stats

local HISTORY_SIZE = 60
local LONG_HISTORY_SIZE = 300
local FRAME_WINDOW_SIZE = 240
local CPU_SCAN_INTERVAL = 10.0
local LOADING_GRACE_SECONDS = 3.5

Stats.EVENT_FREEZE      = 1
Stats.EVENT_STUTTER     = 2
Stats.EVENT_PING_SPIKE  = 4
Stats.EVENT_GC_SWEEP    = 8
Stats.EVENT_ADDON_SPIKE = 16
Stats.EVENT_BW_STALL    = 32

function Stats.HasEventFlag(mask, flag)
    if not mask or mask == 0 then
        return false
    end
    return (math.floor(mask / flag) % 2) == 1
end

local getNumAddOns = (C_AddOns and C_AddOns.GetNumAddOns) or GetNumAddOns
local isAddOnLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
local getAddOnInfo = (C_AddOns and C_AddOns.GetAddOnInfo) or GetAddOnInfo
local getCVar = (C_CVar and C_CVar.GetCVar) or GetCVar

local function formatIpType(val)
    if val == 1 then
        return "IPv4"
    elseif val == 2 then
        return "IPv6"
    elseif type(val) == "string" and val ~= "" then
        return val
    end
    return "?"
end

local function safeCall(fn, ...)
    if type(fn) ~= "function" then
        return false
    end
    return pcall(fn, ...)
end

local function safeCVar(name)
    if type(getCVar) ~= "function" then
        return nil
    end
    local ok, val = pcall(getCVar, name)
    if ok and val ~= nil and val ~= "" then
        return val
    end
    return nil
end

local function round2(n)
    if type(n) ~= "number" then
        return nil
    end
    return math.floor(n * 100 + 0.5) / 100
end

-- Rolling 60s history buffers for live HUD sparkline graphs.
Stats.history = {
    fps = ns.NewRingBuffer(HISTORY_SIZE),
    worldPing = ns.NewRingBuffer(HISTORY_SIZE),
    homePing = ns.NewRingBuffer(HISTORY_SIZE),
    frameMs = ns.NewRingBuffer(HISTORY_SIZE),
    frameJitterMs = ns.NewRingBuffer(HISTORY_SIZE),
    bwIn = ns.NewRingBuffer(HISTORY_SIZE),
    bwOut = ns.NewRingBuffer(HISTORY_SIZE),
    addonCpuMs = ns.NewRingBuffer(HISTORY_SIZE),
    appCpuMs = ns.NewRingBuffer(HISTORY_SIZE),
    memMB = ns.NewRingBuffer(HISTORY_SIZE),
    gcRateKBs = ns.NewRingBuffer(HISTORY_SIZE),
    lossPct = ns.NewRingBuffer(HISTORY_SIZE),
    eventFlags = ns.NewRingBuffer(HISTORY_SIZE),
    timestamps = ns.NewRingBuffer(HISTORY_SIZE),
}

-- Rolling 5-minute (300s) history buffers for Dashboard synchronized diagnostics.
Stats.longHistory = {
    fps = ns.NewRingBuffer(LONG_HISTORY_SIZE),
    worldPing = ns.NewRingBuffer(LONG_HISTORY_SIZE),
    homePing = ns.NewRingBuffer(LONG_HISTORY_SIZE),
    frameMs = ns.NewRingBuffer(LONG_HISTORY_SIZE),
    frameJitterMs = ns.NewRingBuffer(LONG_HISTORY_SIZE),
    bwIn = ns.NewRingBuffer(LONG_HISTORY_SIZE),
    bwOut = ns.NewRingBuffer(LONG_HISTORY_SIZE),
    addonCpuMs = ns.NewRingBuffer(LONG_HISTORY_SIZE),
    appCpuMs = ns.NewRingBuffer(LONG_HISTORY_SIZE),
    memMB = ns.NewRingBuffer(LONG_HISTORY_SIZE),
    gcRateKBs = ns.NewRingBuffer(LONG_HISTORY_SIZE),
    lossPct = ns.NewRingBuffer(LONG_HISTORY_SIZE),
    inCombat = ns.NewRingBuffer(LONG_HISTORY_SIZE),
    bgCapped = ns.NewRingBuffer(LONG_HISTORY_SIZE),
    eventFlags = ns.NewRingBuffer(LONG_HISTORY_SIZE),
    timestamps = ns.NewRingBuffer(LONG_HISTORY_SIZE),
}

-- Chronological live incident feed (works even if SavedVariables recorder is paused).
Stats.incidents = {}
local MAX_INCIDENTS = 80
local HEALTH_WINDOW_SECONDS = 300 -- Rolling 5m window before health alerts auto-clear
local sessionStartedAt = time()

local function pushIncident(severity, kind, message, meta)
    if #Stats.incidents >= MAX_INCIDENTS then
        table.remove(Stats.incidents, 1)
    end
    table.insert(Stats.incidents, {
        t = time(),
        offsetSec = math.max(0, time() - sessionStartedAt),
        severity = severity, -- bad | warn | info
        kind = kind,
        message = message,
        meta = meta,
    })
end

-- Recent per-frame deltas (ms) for 1% Low FPS and p95/p99 frame time.
local frameDeltaRing = ns.NewRingBuffer(FRAME_WINDOW_SIZE)
local frameSortScratch = {}

Stats.environment = {}
Stats.apiAudit = {}

Stats.current = {
    fps = 0,
    fps1Low = 0,
    fgFpsMin = nil,
    isBgCapped = false,
    frameMs = 0,
    avgFrameMs = 0,
    p99FrameMs = 0,
    maxFrameMs = 0,
    frameJitterMs = 0,
    homePing = 0,
    worldPing = 0,
    worldJitter = 0,
    homeJitter = 0,
    worldBaseline = nil,
    bwIn = 0,
    bwOut = 0,
    netExtraReturns = nil,
    bwAvailable = nil,
    downloadedPct = nil,
    bgLoading = false,
    streamingStatus = nil,
    homeIpType = "?",
    worldIpType = "?",
    luaMemKB = 0,
    peakLuaMemMB = 0,
    gcRateKBs = 0,
    gcSweepCount = 0,
    lastGcDropMB = 0,
    addonMemKB = 0,
    selfMemKB = 0,
    profilerEnabled = false,
    overallCpuMs = nil,
    sessionCpuMs = nil,
    appCpuMs = nil,
    appSessionCpuMs = nil,
    peakCpuMs = nil,
    appPeakCpuMs = nil,
    selfCpuMs = nil,
    profilerOverall = {},
    profilerApp = {},
    profilerSelf = {},
    topMemAddons = {},
    topCpuAddons = {},
    cpuAddonsAll = {},
    freezeCount = 0,
    stutterCount = 0,
    lastFreezeMs = 0,
    pingSpikeCount = 0,
    bwStallTicks = 0,
    addonSpikeCount = 0,
    inCombat = false,
    groupSize = 1,
    zone = "",
    subZone = "",
    instanceType = "none",
    instanceName = "",
    difficultyName = "",
    uiMapID = nil,
}

local sampleElapsed = 0
local cpuScanElapsed = CPU_SCAN_INTERVAL
local lastMemScanAt = 0
local windowMaxFrameMs = 0
local lastWorldPing = nil
local lastHomePing = nil
local lastLuaMemKB = nil
local lastLuaMemAt = nil
local gcCycleDropKB = 0
local gcCycleMaxFrameMs = 0
local lastSpikeAt = 0
local lastStutterAt = 0
local lastStallAt = 0
local pendingEventFlags = 0
local prevAddonOver50 = {}
local prevAddonOver100 = {}
local addonSpikesSeeded = false
local ignoreFreezeUntil = 0

local function setPendingFlag(flag)
    if not Stats.HasEventFlag(pendingEventFlags, flag) then
        pendingEventFlags = pendingEventFlags + flag
    end
end

function Stats.IsInLoadingGrace()
    return GetTime() < ignoreFreezeUntil
end

local function computeFramePercentiles(cur)
    local n = frameDeltaRing.count
    if n < 10 then
        cur.avgFrameMs = cur.frameMs
        cur.p99FrameMs = cur.maxFrameMs
        cur.fps1Low = cur.fps
        cur.frameJitterMs = 0
        return
    end

    local sum = 0
    local deltaSum = 0
    local prev = nil
    for i = 1, n do
        local v = frameDeltaRing:Get(i) or 0
        frameSortScratch[i] = v
        sum = sum + v
        if prev ~= nil then
            deltaSum = deltaSum + math.abs(v - prev)
        end
        prev = v
    end
    for i = n + 1, #frameSortScratch do
        frameSortScratch[i] = nil
    end
    table.sort(frameSortScratch)

    local p99Idx = math.max(1, math.min(n, math.ceil(n * 0.99)))
    local p99Ms = frameSortScratch[p99Idx] or cur.frameMs
    cur.avgFrameMs = sum / n
    cur.p99FrameMs = p99Ms
    cur.fps1Low = p99Ms > 0 and (1000 / p99Ms) or cur.fps
    cur.frameJitterMs = n > 1 and (deltaSum / (n - 1)) or 0
end

function Stats.CaptureEnvironment()
    local buildVer, buildNum, buildDate, iface = GetBuildInfo()
    local physW, physH = 0, 0
    local okPhys, pw, ph = safeCall(GetPhysicalScreenSize)
    if okPhys then
        physW, physH = pw or 0, ph or 0
    end

    local winW, winH = nil, nil
    if C_VideoOptions and C_VideoOptions.GetCurrentGameWindowSize then
        local okWin, sz = safeCall(C_VideoOptions.GetCurrentGameWindowSize)
        if okWin and type(sz) == "table" then
            winW, winH = sz.x, sz.y
        end
    end

    local totalAddons = getNumAddOns and getNumAddOns() or 0
    local loadedAddons = 0
    for i = 1, totalAddons do
        if isAddOnLoaded and isAddOnLoaded(i) then
            loadedAddons = loadedAddons + 1
        end
    end

    local okReg, regName = safeCall(GetCurrentRegionName)
    local okRegId, regId = safeCall(GetCurrentRegion)
    local realmName = GetRealmName()
    local okNorm, normRealm = safeCall(GetNormalizedRealmName)
    if (not realmName or realmName == "") and okNorm and normRealm and normRealm ~= "" then
        realmName = normRealm
    end

    Stats.environment = {
        clientVersion = buildVer,
        buildNumber = buildNum,
        buildDate = buildDate,
        interfaceVersion = iface,
        region = okReg and regName or nil,
        regionId = okRegId and regId or nil,
        realm = (realmName and realmName ~= "") and realmName or nil,
        normalizedRealm = (okNorm and normRealm and normRealm ~= "") and normRealm or nil,
        physicalRes = string.format("%dx%d", physW, physH),
        windowRes = (winW and winH) and string.format("%dx%d", winW, winH) or nil,
        uiScale = round2(UIParent and UIParent:GetEffectiveScale() or 1),
        gxApi = safeCVar("gxApi"),
        gxAdapter = safeCVar("gxAdapter"),
        gxRefresh = safeCVar("gxRefresh"),
        vsync = safeCVar("vsync"),
        maxFPS = safeCVar("maxFPS"),
        maxFPSBk = safeCVar("maxFPSBk"),
        useMaxFPSBk = safeCVar("useMaxFPSBk"),
        renderScale = safeCVar("RenderScale"),
        graphicsQuality = safeCVar("graphicsQuality"),
        useIPv6 = safeCVar("useIPv6"),
        disableServerNagle = safeCVar("disableServerNagle"),
        spellQueueWindow = safeCVar("SpellQueueWindow"),
        totalAddOns = totalAddons,
        loadedAddOns = loadedAddons,
    }
    return Stats.environment
end

function Stats.RunApiAudit()
    local netReturns = { GetNetStats() }
    local okIp, ipHome, ipWorld = safeCall(GetNetIpTypes)
    local okAvail, bwAvail = safeCall(GetAvailableBandwidth)
    local okPct, dlPct = safeCall(GetDownloadedPercentage)
    local okBg, bgLoad = safeCall(GetBackgroundLoadingStatus)
    local okStr, streamStat = safeCall(GetFileStreamingStatus)

    local profilerKeys = {}
    if Enum and Enum.AddOnProfilerMetric then
        for k, v in pairs(Enum.AddOnProfilerMetric) do
            profilerKeys[k] = v
        end
    end

    local sendResultKeys = {}
    if Enum and Enum.SendAddonMessageResult then
        for k, v in pairs(Enum.SendAddonMessageResult) do
            sendResultKeys[k] = v
        end
    end

    Stats.apiAudit = {
        capturedAt = time(),
        getNetStatsCount = #netReturns,
        getNetStatsSample = netReturns,
        hasGetNetIpTypes = okIp,
        ipTypes = okIp and { ipHome, ipWorld } or nil,
        hasGetAvailableBandwidth = okAvail,
        availableBandwidth = okAvail and bwAvail or nil,
        hasGetDownloadedPercentage = okPct,
        downloadedPercentage = okPct and dlPct or nil,
        hasGetBackgroundLoadingStatus = okBg,
        backgroundLoadingStatus = okBg and bgLoad or nil,
        hasGetFileStreamingStatus = okStr,
        fileStreamingStatus = okStr and streamStat or nil,
        hasAddOnProfiler = (C_AddOnProfiler ~= nil),
        addOnProfilerEnabled = Stats.current.profilerEnabled,
        addOnProfilerMetrics = profilerKeys,
        sendAddonMessageResults = sendResultKeys,
        environment = Stats.environment,
    }

    if ns.db then
        ns.db.apiAudit = Stats.apiAudit
    end
    return Stats.apiAudit
end

local function cmpCpuMsDesc(a, b)
    return (a.ms or 0) > (b.ms or 0)
end

local function cmpSpikeSeverityDesc(a, b)
    if (a.over100 or 0) ~= (b.over100 or 0) then return (a.over100 or 0) > (b.over100 or 0) end
    if (a.over50 or 0) ~= (b.over50 or 0) then return (a.over50 or 0) > (b.over50 or 0) end
    if (a.over10 or 0) ~= (b.over10 or 0) then return (a.over10 or 0) > (b.over10 or 0) end
    return (a.peakMs or 0) > (b.peakMs or 0)
end

local function cmpSessionCpuDesc(a, b)
    return (a.sessionMs or a.ms or 0) > (b.sessionMs or b.ms or 0)
end

local function cmpMemKbDesc(a, b)
    return (a.kb or 0) > (b.kb or 0)
end

local function cmpRecentAddonDesc(a, b)
    if a.over100 ~= b.over100 then return a.over100 > b.over100 end
    if a.over50 ~= b.over50 then return a.over50 > b.over50 end
    return a.peakMs > b.peakMs
end

local addonCpuPool = {}
local cpuListScratch = {}
local topCpuScratch = {}
local topSpikeScratch = {}

-- Fast per-addon CPU scan using C_AddOnProfiler (safe to run periodically, pooled tables).
function Stats.RefreshAddonCpu()
    local hasCpu = Stats.current.profilerEnabled
        and C_AddOnProfiler
        and C_AddOnProfiler.GetAddOnMetric
        and Enum
        and Enum.AddOnProfilerMetric
        and Enum.AddOnProfilerMetric.RecentAverageTime

    if not hasCpu then
        return
    end

    local dbg = ns.db and ns.db.debug
    local t0 = dbg and ns.DebugNowMs() or nil

    local count = getNumAddOns and getNumAddOns() or 0
    local nCpu = 0
    local mEnum = Enum.AddOnProfilerMetric
    local recentKey = mEnum.RecentAverageTime
    local sessionKey = mEnum.SessionAverageTime
    local encounterKey = mEnum.EncounterAverageTime
    local peakKey = mEnum.PeakTime
    local over10Key = mEnum.CountTimeOver10Ms
    local over50Key = mEnum.CountTimeOver50Ms
    local over100Key = mEnum.CountTimeOver100Ms

    for i = 1, count do
        if not isAddOnLoaded or isAddOnLoaded(i) then
            local name = getAddOnInfo and getAddOnInfo(i) or ("AddOn#" .. i)
            if name then
                local okC, recentMs = safeCall(C_AddOnProfiler.GetAddOnMetric, name, recentKey)
                recentMs = (okC and type(recentMs) == "number") and recentMs or 0

                local sessionMs = 0
                if sessionKey then
                    local okS, v = safeCall(C_AddOnProfiler.GetAddOnMetric, name, sessionKey)
                    if okS and type(v) == "number" then sessionMs = v end
                end

                local encounterMs = 0
                if encounterKey then
                    local okE, v = safeCall(C_AddOnProfiler.GetAddOnMetric, name, encounterKey)
                    if okE and type(v) == "number" then encounterMs = v end
                end

                local peakMs = 0
                if peakKey then
                    local okP, v = safeCall(C_AddOnProfiler.GetAddOnMetric, name, peakKey)
                    if okP and type(v) == "number" then peakMs = v end
                end

                local over10 = 0
                if over10Key then
                    local ok10, v = safeCall(C_AddOnProfiler.GetAddOnMetric, name, over10Key)
                    if ok10 and type(v) == "number" then over10 = v end
                end

                local over50 = 0
                if over50Key then
                    local ok50, v = safeCall(C_AddOnProfiler.GetAddOnMetric, name, over50Key)
                    if ok50 and type(v) == "number" then over50 = v end
                end

                local over100 = 0
                if over100Key then
                    local ok100, v = safeCall(C_AddOnProfiler.GetAddOnMetric, name, over100Key)
                    if ok100 and type(v) == "number" then over100 = v end
                end

                if recentMs > 0 or sessionMs > 0 or peakMs > 0 or over10 > 0 then
                    local rec = addonCpuPool[name]
                    if not rec then
                        rec = { name = name }
                        addonCpuPool[name] = rec
                    end
                    rec.ms = recentMs
                    rec.sessionMs = sessionMs
                    rec.encounterMs = encounterMs
                    rec.peakMs = peakMs
                    rec.over10 = over10
                    rec.over50 = over50
                    rec.over100 = over100
                    nCpu = nCpu + 1
                    cpuListScratch[nCpu] = rec
                end
            end
        end
    end
    for i = nCpu + 1, #cpuListScratch do
        cpuListScratch[i] = nil
    end

    table.sort(cpuListScratch, cmpCpuMsDesc)
    local topN = math.min(10, nCpu)
    for i = 1, topN do
        topCpuScratch[i] = cpuListScratch[i]
    end
    for i = topN + 1, #topCpuScratch do
        topCpuScratch[i] = nil
    end
    Stats.current.cpuAddonsAll = cpuListScratch
    Stats.current.topCpuAddons = topCpuScratch

    -- Populate cached top spike offenders without per-scan table allocations
    local nSpk = 0
    for i = 1, nCpu do
        local it = cpuListScratch[i]
        if (it.over10 or 0) > 0 or (it.over50 or 0) > 0 or (it.over100 or 0) > 0 or (it.peakMs or 0) >= 20 then
            nSpk = nSpk + 1
            topSpikeScratch[nSpk] = it
        end
    end
    for i = nSpk + 1, #topSpikeScratch do
        topSpikeScratch[i] = nil
    end
    table.sort(topSpikeScratch, cmpSpikeSeverityDesc)
    if nSpk > 10 then
        for i = nSpk, 11, -1 do
            topSpikeScratch[i] = nil
        end
    end
    Stats.current.topSpikeAddons = topSpikeScratch

    -- Seed spike baselines only AFTER loading grace settles so login-time addon
    -- initialization spikes don't flood the live Incident Feed right after /reload.
    if not addonSpikesSeeded then
        if not Stats.IsInLoadingGrace() then
            for i = 1, nCpu do
                local it = cpuListScratch[i]
                prevAddonOver50[it.name] = it.over50 or 0
                prevAddonOver100[it.name] = it.over100 or 0
            end
            addonSpikesSeeded = (nCpu > 0)
        end
    else
        for i = 1, nCpu do
            local it = cpuListScratch[i]
            local o50 = it.over50 or 0
            local o100 = it.over100 or 0
            local d100 = o100 - (prevAddonOver100[it.name] or 0)
            local d50 = o50 - (prevAddonOver50[it.name] or 0)
            prevAddonOver50[it.name] = o50
            prevAddonOver100[it.name] = o100

            if d100 > 0 then
                Stats.current.addonSpikeCount = Stats.current.addonSpikeCount + d100
                setPendingFlag(Stats.EVENT_ADDON_SPIKE)
                pushIncident("bad", "addon_spike", string.format("%s +%dx >100ms (pk %.1f ms)", it.name, d100, it.peakMs or 0), {
                    addon = it.name,
                    tier = 100,
                    count = d100,
                    peakMs = it.peakMs or 0,
                })
                ns.FireCallback("ADDON_SPIKE", it.name, 100, d100, it.peakMs or 0)
            elseif d50 > 0 then
                Stats.current.addonSpikeCount = Stats.current.addonSpikeCount + d50
                setPendingFlag(Stats.EVENT_ADDON_SPIKE)
                pushIncident("warn", "addon_spike", string.format("%s +%dx >50ms (pk %.1f ms)", it.name, d50, it.peakMs or 0), {
                    addon = it.name,
                    tier = 50,
                    count = d50,
                    peakMs = it.peakMs or 0,
                })
                ns.FireCallback("ADDON_SPIKE", it.name, 50, d50, it.peakMs or 0)
            end
        end
    end

    if dbg then
        ns.DebugRecord("addonCpuScan", ns.DebugNowMs() - t0)
    end
end

function Stats.GetTopSpikeAddons(limit)
    local src = Stats.current.cpuAddonsAll or Stats.current.topCpuAddons or {}
    local out = {}
    for i = 1, #src do
        local it = src[i]
        if (it.over10 or 0) > 0 or (it.over50 or 0) > 0 or (it.over100 or 0) > 0 or (it.peakMs or 0) >= 20 then
            table.insert(out, it)
        end
    end
    table.sort(out, cmpSpikeSeverityDesc)
    local maxN = limit or 10
    if #out > maxN then
        for i = #out, maxN + 1, -1 do
            out[i] = nil
        end
    end
    return out
end

function Stats.GetTopSessionCpuAddons(limit)
    local src = Stats.current.cpuAddonsAll or Stats.current.topCpuAddons or {}
    local out = {}
    for i = 1, #src do
        out[i] = src[i]
    end
    table.sort(out, cmpSessionCpuDesc)
    local maxN = limit or 10
    if #out > maxN then
        for i = #out, maxN + 1, -1 do
            out[i] = nil
        end
    end
    return out
end

-- Expensive per-addon memory walk (UpdateAddOnMemoryUsage can stall 20-50ms on
-- large Lua heaps). Call only on-demand (Top Addons tab, /perfscope top, Refresh).
function Stats.RefreshAddonMemory(force)
    local hasMem = (type(UpdateAddOnMemoryUsage) == "function" and type(GetAddOnMemoryUsage) == "function")
    if not hasMem then
        return
    end
    if not force and Stats.current.inCombat then
        return
    end

    local now = GetTime()
    if not force and lastMemScanAt > 0 and (now - lastMemScanAt) < 30.0 then
        return
    end
    lastMemScanAt = now

    local dbg = ns.db and ns.db.debug
    local t0 = dbg and ns.DebugNowMs() or nil

    UpdateAddOnMemoryUsage()

    local count = getNumAddOns and getNumAddOns() or 0
    local memList = {}
    local totalMem = 0
    local selfMem = GetAddOnMemoryUsage(addonName) or 0

    for i = 1, count do
        if not isAddOnLoaded or isAddOnLoaded(i) then
            local name = getAddOnInfo and getAddOnInfo(i) or ("AddOn#" .. i)
            local mem = GetAddOnMemoryUsage(i) or 0
            totalMem = totalMem + mem
            if mem > 0 then
                table.insert(memList, { name = name, kb = mem })
            end
        end
    end

    table.sort(memList, cmpMemKbDesc)
    local topMem = {}
    for i = 1, math.min(10, #memList) do
        topMem[i] = memList[i]
    end
    Stats.current.addonMemKB = totalMem
    Stats.current.selfMemKB = selfMem
    Stats.current.topMemAddons = topMem

    if dbg then
        ns.DebugRecord("addonMemScan", ns.DebugNowMs() - t0)
    end
end

function Stats.RefreshAddonBreakdown(includeMemory)
    Stats.RefreshAddonCpu()
    if includeMemory then
        Stats.RefreshAddonMemory(true)
    end
end

local cachedAllMetrics = nil
local cachedLiveMetrics = nil

local function buildProfilerMetricCaches()
    if cachedAllMetrics or not (Enum and Enum.AddOnProfilerMetric) then
        return
    end
    cachedAllMetrics = {}
    cachedLiveMetrics = {}
    local liveSet = {
        RecentAverageTime = true,
        LastTime = true,
        PeakTime = true,
        OverallPeakTime = true,
    }
    for metricName, metricId in pairs(Enum.AddOnProfilerMetric) do
        local entry = { name = metricName, id = metricId }
        table.insert(cachedAllMetrics, entry)
        if liveSet[metricName] then
            table.insert(cachedLiveMetrics, entry)
        end
    end
end

local function sampleProfiler(cur, fullScan)
    if not (C_AddOnProfiler and C_AddOnProfiler.IsEnabled and Enum and Enum.AddOnProfilerMetric) then
        cur.profilerEnabled = false
        return
    end

    local okEnabled, enabled = safeCall(C_AddOnProfiler.IsEnabled)
    if not okEnabled or not enabled then
        cur.profilerEnabled = false
        return
    end

    buildProfilerMetricCaches()
    cur.profilerEnabled = true
    local overall = cur.profilerOverall
    local app = cur.profilerApp
    local selfMap = cur.profilerSelf
    local list = (fullScan and cachedAllMetrics) or cachedLiveMetrics or cachedAllMetrics

    for i = 1, #list do
        local entry = list[i]
        local metricName = entry.name
        local metricId = entry.id

        local okO, vO = safeCall(C_AddOnProfiler.GetOverallMetric, metricId)
        if okO and type(vO) == "number" then
            overall[metricName] = vO
        end

        local okA, vA = safeCall(C_AddOnProfiler.GetApplicationMetric, metricId)
        if okA and type(vA) == "number" then
            app[metricName] = vA
        end

        local okS, vS = safeCall(C_AddOnProfiler.GetAddOnMetric, addonName, metricId)
        if okS and type(vS) == "number" then
            selfMap[metricName] = vS
        end
    end

    cur.overallCpuMs = overall.RecentAverageTime or overall.LastTime
    cur.sessionCpuMs = overall.SessionAverageTime
    cur.peakCpuMs = overall.PeakTime or overall.OverallPeakTime
    cur.appCpuMs = app.RecentAverageTime or app.LastTime
    cur.appSessionCpuMs = app.SessionAverageTime
    cur.appPeakCpuMs = app.PeakTime or app.OverallPeakTime
    cur.selfCpuMs = selfMap.RecentAverageTime or selfMap.LastTime
end

function Stats.SampleFullProfiler()
    sampleProfiler(Stats.current, true)
end

local function refreshZoneAndGroupContext()
    local cur = Stats.current
    local numGroup = GetNumGroupMembers and GetNumGroupMembers() or 0
    cur.groupSize = math.max(1, numGroup)
    cur.zone = GetRealZoneText() or GetZoneText() or "Unknown"
    cur.subZone = GetSubZoneText() or ""

    local okInst, instName, instType, _, diffName = safeCall(GetInstanceInfo)
    if okInst then
        cur.instanceName = instName or ""
        cur.instanceType = instType or "none"
        cur.difficultyName = diffName or ""
    end

    if C_Map and C_Map.GetBestMapForUnit then
        local okMap, mapID = safeCall(C_Map.GetBestMapForUnit, "player")
        cur.uiMapID = okMap and mapID or nil
    end
end

local function sampleContext(cur)
    cur.inCombat = (InCombatLockdown and InCombatLockdown()) or (UnitAffectingCombat and UnitAffectingCombat("player")) or false
    if cur.zone == "" or cur.zone == "Unknown" then
        refreshZoneAndGroupContext()
    end
end

local netExtraScratch = {}

local function takeSample()
    local db = ns.db
    local dbg = db and db.debug
    local t0 = dbg and ns.DebugNowMs() or nil
    local memBefore = dbg and collectgarbage("count") or nil

    local cur = Stats.current
    local now = GetTime()
    local inGrace = now < ignoreFreezeUntil

    -- Frame rate, peak frame time, and 1% Low FPS
    local rawFps = GetFramerate() or 0
    if not inGrace then
        cur.fps = rawFps
    elseif rawFps > 0 and rawFps <= 500 then
        cur.fps = rawFps
    end

    if inGrace then
        windowMaxFrameMs = 0
        cur.maxFrameMs = 0
    else
        cur.maxFrameMs = windowMaxFrameMs
        windowMaxFrameMs = 0
    end
    computeFramePercentiles(cur)

    -- Network bandwidth & latency (zero-allocation multi-return capture)
    local bwIn, bwOut, homePing, worldPing, extra1, extra2 = GetNetStats()
    cur.bwIn = bwIn or 0
    cur.bwOut = bwOut or 0
    cur.homePing = homePing or 0
    cur.worldPing = worldPing or 0
    if extra1 ~= nil then
        netExtraScratch[1] = extra1
        netExtraScratch[2] = extra2
        cur.netExtraReturns = netExtraScratch
    else
        cur.netExtraReturns = nil
    end

    -- Passive world & home ping jitter, rolling baseline, and spike tracking
    local spikedThisTick = false
    if not inGrace then
        if lastWorldPing ~= nil and cur.worldPing > 0 then
            local delta = math.abs(cur.worldPing - lastWorldPing)
            if delta > 0 then
                cur.worldJitter = cur.worldJitter * 0.7 + delta * 0.3
            else
                cur.worldJitter = cur.worldJitter * 0.85
            end

            if cur.worldBaseline == nil then
                cur.worldBaseline = cur.worldPing
            else
                -- Slow EMA baseline that resists single spikes
                local clamped = math.min(cur.worldPing, cur.worldBaseline * 2 + 30)
                cur.worldBaseline = cur.worldBaseline * 0.92 + clamped * 0.08
            end

            local spikeDelta = db and db.pingSpikeDeltaMs or 80
            local spikeAbs = db and db.pingSpikeAbsMs or 200
            local isSpike = (cur.worldPing - lastWorldPing >= spikeDelta)
                or (cur.worldPing >= spikeAbs and lastWorldPing < spikeAbs)
            if isSpike then
                spikedThisTick = true
                if (now - lastSpikeAt) >= 5.0 then
                    lastSpikeAt = now
                    cur.pingSpikeCount = cur.pingSpikeCount + 1
                    setPendingFlag(Stats.EVENT_PING_SPIKE)
                    pushIncident("warn", "ping_spike", string.format("World ping %d -> %d ms", lastWorldPing, cur.worldPing))
                    ns.FireCallback("PING_SPIKE", cur.worldPing, lastWorldPing)
                end
            end
        elseif cur.worldPing > 0 then
            cur.worldBaseline = cur.worldPing
        end
        if cur.worldPing > 0 then
            lastWorldPing = cur.worldPing
        end

        if lastHomePing ~= nil and cur.homePing > 0 then
            local hDelta = math.abs(cur.homePing - lastHomePing)
            cur.homeJitter = hDelta > 0 and (cur.homeJitter * 0.7 + hDelta * 0.3) or (cur.homeJitter * 0.85)
        end
        if cur.homePing > 0 then
            lastHomePing = cur.homePing
        end
    end

    -- Passive bandwidth stall detection (ignoring loading screens)
    local stalledThisTick = false
    if not inGrace and cur.bwIn == 0 and cur.bwOut == 0 then
        stalledThisTick = true
        cur.bwStallTicks = cur.bwStallTicks + 1
        if (now - lastStallAt) >= 5.0 then
            lastStallAt = now
            setPendingFlag(Stats.EVENT_BW_STALL)
            pushIncident("bad", "bw_stall", string.format("Zero bandwidth stall (ping %d ms)", cur.worldPing or 0))
            ns.FireCallback("BW_STALL", cur.worldPing or 0)
        end
    end

    -- IPv4 / IPv6 protocol types
    local okIp, homeIp, worldIp = safeCall(GetNetIpTypes)
    if okIp then
        cur.homeIpType = formatIpType(homeIp)
        cur.worldIpType = formatIpType(worldIp)
    end

    -- Optional streaming / background download stats
    local okAvail, avail = safeCall(GetAvailableBandwidth)
    cur.bwAvailable = okAvail and avail or nil

    local okPct, pct = safeCall(GetDownloadedPercentage)
    cur.downloadedPct = okPct and pct or nil

    local okBg, bgLoading = safeCall(GetBackgroundLoadingStatus)
    cur.bgLoading = okBg and (bgLoading and bgLoading ~= 0 and bgLoading ~= false) or false

    local okStream, streamStatus = safeCall(GetFileStreamingStatus)
    cur.streamingStatus = okStream and streamStatus or nil

    -- Memory (instant Lua heap every tick + GC churn rate / sweep detection;
    -- fast live profiler every tick; full profiler + CPU top-10 every CPU_SCAN_INTERVAL;
    -- expensive UpdateAddOnMemoryUsage strictly on-demand)
    cur.luaMemKB = collectgarbage("count") or 0
    if not inGrace then
        if lastLuaMemKB == nil or lastLuaMemAt == nil then
            lastLuaMemKB = cur.luaMemKB
            lastLuaMemAt = now
        else
            local dt = now - lastLuaMemAt
            if dt >= 0.2 then
                local deltaKB = cur.luaMemKB - lastLuaMemKB
                if deltaKB <= -1024 then
                    -- Coalesce consecutive incremental GC sweep ticks into a single sweep event
                    gcCycleDropKB = gcCycleDropKB + (-deltaKB)
                    local pkF = cur.maxFrameMs or 0
                    if pkF > gcCycleMaxFrameMs then
                        gcCycleMaxFrameMs = pkF
                    end
                else
                    if gcCycleDropKB >= 4096 then
                        local dropMB = gcCycleDropKB / 1024
                        cur.gcSweepCount = cur.gcSweepCount + 1
                        cur.lastGcDropMB = dropMB
                        setPendingFlag(Stats.EVENT_GC_SWEEP)
                        if dropMB >= 10.0 or gcCycleMaxFrameMs >= 25.0 then
                            pushIncident("info", "gc_sweep", string.format("-%.1f MB collected (pk frame %.1f ms)", dropMB, gcCycleMaxFrameMs))
                            ns.FireCallback("GC_SWEEP", dropMB, gcCycleMaxFrameMs)
                        end
                    end
                    gcCycleDropKB = 0
                    gcCycleMaxFrameMs = 0
                    if deltaKB >= 0 then
                        local rate = deltaKB / dt
                        if cur.gcRateKBs <= 0 then
                            cur.gcRateKBs = rate
                        else
                            cur.gcRateKBs = cur.gcRateKBs * 0.7 + rate * 0.3
                        end
                    end
                end
                lastLuaMemKB = cur.luaMemKB
                lastLuaMemAt = now
            end
        end
    end
    local doFullCpu = cpuScanElapsed >= CPU_SCAN_INTERVAL
    sampleProfiler(cur, doFullCpu)
    if doFullCpu then
        cpuScanElapsed = 0
        Stats.RefreshAddonCpu()
    end

    -- Gameplay context (zone, combat, group size)
    sampleContext(cur)

    -- Detect background FPS cap throttling (e.g. alt-tabbed at maxFPSBk = 30)
    local useBk = Stats.environment and Stats.environment.useMaxFPSBk
    local maxBk = tonumber(Stats.environment and Stats.environment.maxFPSBk) or 0
    local maxFg = tonumber(Stats.environment and Stats.environment.maxFPS) or 0
    local isBg = false
    if useBk ~= "0" and maxBk > 0 and (maxFg == 0 or maxBk < maxFg - 5) and cur.fps > 0 then
        local targetMs = 1000 / maxBk
        local refMs = cur.appCpuMs or cur.avgFrameMs
        if math.abs(cur.fps - maxBk) <= 3.0 and refMs and refMs > 0 and math.abs(refMs - targetMs) <= 4.0 then
            isBg = true
        end
    end
    cur.isBgCapped = isBg
    if not inGrace and not isBg and cur.fps > 0 then
        if cur.fgFpsMin == nil or cur.fps < cur.fgFpsMin then
            cur.fgFpsMin = cur.fps
        end
    end

    -- Feed passive packet-loss / instability estimator and record history only after loading settles
    if not inGrace then
        local lossPct = 0
        if ns.probe and ns.probe.EvaluateTick then
            local pState = ns.probe.EvaluateTick(cur, stalledThisTick, spikedThisTick)
            lossPct = pState and pState.lossPct or 0
        end

        local peakFrame = cur.maxFrameMs > 0 and cur.maxFrameMs or cur.frameMs
        local memKB = cur.luaMemKB > 0 and cur.luaMemKB or cur.addonMemKB
        local memMB = memKB / 1024
        if memMB > (cur.peakLuaMemMB or 0) then
            cur.peakLuaMemMB = memMB
        end
        local evFlags = pendingEventFlags
        pendingEventFlags = 0

        -- Push all HUD 60s history rings unconditionally in lockstep so event markers & timestamps align 1:1
        Stats.history.fps:Push(cur.fps)
        Stats.history.worldPing:Push(cur.worldPing)
        Stats.history.homePing:Push(cur.homePing)
        Stats.history.frameMs:Push(peakFrame)
        Stats.history.frameJitterMs:Push(cur.frameJitterMs or 0)
        Stats.history.bwIn:Push(cur.bwIn)
        Stats.history.bwOut:Push(cur.bwOut)
        Stats.history.addonCpuMs:Push(cur.overallCpuMs or 0)
        Stats.history.appCpuMs:Push(cur.appCpuMs or 0)
        Stats.history.memMB:Push(memMB)
        Stats.history.gcRateKBs:Push(cur.gcRateKBs or 0)
        Stats.history.lossPct:Push(lossPct)
        Stats.history.eventFlags:Push(evFlags)
        Stats.history.timestamps:Push(now)

        -- Synchronized 5-minute timeline rings (pushed in lockstep so indices align 1:1!)
        Stats.longHistory.fps:Push(cur.fps)
        Stats.longHistory.worldPing:Push(cur.worldPing)
        Stats.longHistory.homePing:Push(cur.homePing)
        Stats.longHistory.frameMs:Push(peakFrame)
        Stats.longHistory.frameJitterMs:Push(cur.frameJitterMs or 0)
        Stats.longHistory.bwIn:Push(cur.bwIn)
        Stats.longHistory.bwOut:Push(cur.bwOut)
        Stats.longHistory.addonCpuMs:Push(cur.overallCpuMs or 0)
        Stats.longHistory.appCpuMs:Push(cur.appCpuMs or 0)
        Stats.longHistory.memMB:Push(memMB)
        Stats.longHistory.gcRateKBs:Push(cur.gcRateKBs or 0)
        Stats.longHistory.lossPct:Push(lossPct)
        Stats.longHistory.inCombat:Push(cur.inCombat and 1 or 0)
        Stats.longHistory.bgCapped:Push(isBg and 1 or 0)
        Stats.longHistory.eventFlags:Push(evFlags)
        Stats.longHistory.timestamps:Push(now)
    end

    if dbg then
        local memAfter = collectgarbage("count") or memBefore
        ns.DebugRecord("takeSample", ns.DebugNowMs() - t0, math.max(0, memAfter - memBefore))
    end

    ns.FireCallback("STATS_UPDATED", cur)
end

local function formatShortAge(sec)
    sec = math.max(0, math.floor(sec or 0))
    if sec < 5 then
        return "now"
    elseif sec < 60 then
        return string.format("%ds ago", sec)
    else
        return string.format("%dm ago", math.floor(sec / 60))
    end
end

local function seedAddonSpikeBaselines()
    for k in pairs(prevAddonOver50) do prevAddonOver50[k] = nil end
    for k in pairs(prevAddonOver100) do prevAddonOver100[k] = nil end
    local src = Stats.current.cpuAddonsAll or Stats.current.topCpuAddons or {}
    for i = 1, #src do
        local it = src[i]
        prevAddonOver50[it.name] = it.over50 or 0
        prevAddonOver100[it.name] = it.over100 or 0
    end
    addonSpikesSeeded = (#src > 0)
end

function Stats.ClearAlerts()
    Stats.incidents = {}
    seedAddonSpikeBaselines()
    if ns.probe and ns.probe.Reset then
        ns.probe.Reset()
    end
    ns.FireCallback("STATS_UPDATED", Stats.current)
end

local function scanRecentIncidents(cur, buildAddonList)
    local nowEpoch = time()
    local recentFreezes, lastFreezeAge, lastFreezeMs = 0, nil, 0
    local recentStutters = 0
    local recentPingSpikes = 0
    local recentStalls = 0
    local recentAddonMap = nil

    for i = #Stats.incidents, 1, -1 do
        local inc = Stats.incidents[i]
        local age = math.max(0, nowEpoch - (inc.t or nowEpoch))
        if age > HEALTH_WINDOW_SECONDS then
            break
        end
        if inc.kind == "freeze" then
            recentFreezes = recentFreezes + 1
            if not lastFreezeAge then
                lastFreezeAge = age
                lastFreezeMs = (inc.meta and inc.meta.ms) or cur.lastFreezeMs or 0
            end
        elseif inc.kind == "stutter" then
            recentStutters = recentStutters + 1
        elseif inc.kind == "ping_spike" then
            recentPingSpikes = recentPingSpikes + 1
        elseif inc.kind == "bw_stall" then
            recentStalls = recentStalls + 1
        elseif inc.kind == "addon_spike" and inc.meta and inc.meta.addon then
            if not recentAddonMap then recentAddonMap = {} end
            local name = inc.meta.addon
            local rec = recentAddonMap[name]
            if not rec then
                rec = { name = name, over100 = 0, over50 = 0, peakMs = inc.meta.peakMs or 0, age = age }
                recentAddonMap[name] = rec
            end
            if inc.meta.tier == 100 then
                rec.over100 = rec.over100 + (inc.meta.count or 1)
            elseif inc.meta.tier == 50 then
                rec.over50 = rec.over50 + (inc.meta.count or 1)
            end
            if (inc.meta.peakMs or 0) > rec.peakMs then
                rec.peakMs = inc.meta.peakMs or 0
            end
        end
    end

    local recentCulprit = nil
    local recentAddonList = nil
    if recentAddonMap then
        if buildAddonList then
            recentAddonList = {}
            for _, rec in pairs(recentAddonMap) do
                table.insert(recentAddonList, rec)
            end
            table.sort(recentAddonList, cmpRecentAddonDesc)
            recentCulprit = recentAddonList[1]
        else
            for _, rec in pairs(recentAddonMap) do
                if not recentCulprit or cmpRecentAddonDesc(rec, recentCulprit) then
                    recentCulprit = rec
                end
            end
        end
    end

    return recentFreezes, lastFreezeAge, lastFreezeMs, recentStutters, recentPingSpikes, recentStalls, recentCulprit, recentAddonList
end

local healthReportCache = {
    rendering = { title = "RENDERING" },
    network   = { title = "NETWORK" },
    addons    = { title = "ADDONS CPU" },
    memory    = { title = "UI LUA / GC" },
}

function Stats.GetHealthReport()
    local cur = Stats.current
    local probe = ns.probe and ns.probe.GetState() or nil
    local lossPct = probe and probe.lossPct or 0
    local spikes = cur.topSpikeAddons or {}
    local topCulprit = spikes[1]
    local env = Stats.environment or {}

    local recentFreezes, lastFreezeAge, _, recentStutters, recentPingSpikes, recentStalls, recentCulprit = scanRecentIncidents(cur, false)

    -- 1. Rendering & Pacing
    local rStatus, rBadge, rSecondary = "good", "OK", string.format("1%%L %.0f | %d frz %d stut (5m)", cur.fps1Low, recentFreezes, recentStutters)
    if cur.isBgCapped then
        rStatus, rBadge = "info", "BG CAP"
        rSecondary = string.format("Throttled (maxFPSBk=%s)", tostring(env.maxFPSBk or "?"))
    elseif recentFreezes > 0 or (cur.fps > 0 and cur.fps < 30) then
        rStatus, rBadge = "bad", "ISSUE"
        if recentFreezes > 0 then
            rSecondary = string.format("%d freeze%s (%s)", recentFreezes, recentFreezes == 1 and "" or "s", formatShortAge(lastFreezeAge))
        else
            rSecondary = string.format("Low FPS (1%%L %.0f)", cur.fps1Low)
        end
    elseif recentStutters >= 3 or (cur.frameJitterMs or 0) >= 4.0 or (cur.fps > 0 and cur.fps < 55) then
        rStatus, rBadge = "warn", "WARN"
        if (cur.frameJitterMs or 0) >= 4.0 then
            rSecondary = string.format("Uneven pacing (±%.1fms)", cur.frameJitterMs)
        elseif recentStutters >= 3 then
            rSecondary = string.format("%d stutters (last 5m)", recentStutters)
        end
    end

    -- 2. Network
    local nStatus, nBadge, nSecondary = "good", "OK", string.format("H:%d | %d spk %d stall (5m)", cur.homePing, recentPingSpikes, recentStalls)
    local netDiv = (cur.worldPing > 0 and cur.homePing > 0) and (cur.worldPing - cur.homePing) or 0
    if lossPct >= 5.0 or cur.worldPing >= 180 or recentStalls >= 2 then
        nStatus, nBadge = "bad", "ISSUE"
        if recentStalls >= 2 then
            nSecondary = string.format("%d socket stalls (5m)", recentStalls)
        elseif lossPct >= 5.0 then
            nSecondary = string.format("%.1f%% est. instability", lossPct)
        else
            nSecondary = string.format("High world ping (%dms)", cur.worldPing)
        end
    elseif lossPct >= 1.0 or cur.worldPing >= 110 or recentPingSpikes > 0 or netDiv >= 80 then
        nStatus, nBadge = "warn", "WARN"
        if netDiv >= 80 then
            nSecondary = string.format("World +%dms vs Home", netDiv)
        elseif recentPingSpikes > 0 then
            nSecondary = string.format("%d ping spike%s (5m)", recentPingSpikes, recentPingSpikes == 1 and "" or "s")
        end
    end

    -- 3. Addons CPU (live CPU + rolling 5m spikes; session peak stays in tooltip without sticking badge red)
    local aStatus, aBadge, aSecondary = "good", "OK", "All addons smooth"
    local cpuMs = cur.overallCpuMs or 0
    if not cur.profilerEnabled then
        aStatus, aBadge, aSecondary = "info", "N/A", "Profiler unavailable"
    elseif cpuMs >= 8.0 or (recentCulprit and recentCulprit.over100 > 0) then
        aStatus, aBadge = "bad", "ISSUE"
        if recentCulprit and recentCulprit.over100 > 0 then
            aSecondary = string.format("%s %dx>100ms (%s)", recentCulprit.name:sub(1, 12), recentCulprit.over100, formatShortAge(recentCulprit.age))
        else
            aSecondary = string.format("High addon CPU (%.1fms)", cpuMs)
        end
    elseif cpuMs >= 3.0 or (recentCulprit and recentCulprit.over50 > 0) then
        aStatus, aBadge = "warn", "WARN"
        if recentCulprit and recentCulprit.over50 > 0 then
            aSecondary = string.format("%s %dx>50ms (%s)", recentCulprit.name:sub(1, 12), recentCulprit.over50, formatShortAge(recentCulprit.age))
        else
            aSecondary = string.format("Elevated addon CPU (%.1fms)", cpuMs)
        end
    elseif topCulprit and ((topCulprit.over100 or 0) > 0 or (topCulprit.over50 or 0) > 0) then
        aSecondary = string.format("Smooth 5m (sess pk %.0fms)", topCulprit.peakMs or 0)
    elseif topCulprit and (topCulprit.over10 or 0) > 0 then
        aSecondary = string.format("Smooth 5m (%s %dx>10ms)", topCulprit.name:sub(1, 10), topCulprit.over10)
    end

    -- 4. UI Lua Memory & GC
    local memMB = (cur.luaMemKB or 0) / 1024
    local gcRate = cur.gcRateKBs or 0
    local mStatus, mBadge, mSecondary = "good", "OK", string.format("+%.0f KB/s | %d GC", gcRate, cur.gcSweepCount or 0)
    if memMB >= 750 or gcRate >= 1500 then
        mStatus, mBadge = "bad", "ISSUE"
        mSecondary = gcRate >= 1500 and string.format("Heavy churn (+%.0f KB/s)", gcRate) or string.format("High heap (%.0f MB)", memMB)
    elseif memMB >= 400 or gcRate >= 400 then
        mStatus, mBadge = "warn", "WARN"
        mSecondary = gcRate >= 400 and string.format("High churn (+%.0f KB/s)", gcRate) or string.format("Elevated heap (%.0f MB)", memMB)
    end

    local r = healthReportCache.rendering
    r.status = rStatus
    r.badge = rBadge
    r.primary = string.format("%.0f FPS  ±%.1fms", cur.fps, cur.frameJitterMs or 0)
    r.secondary = rSecondary

    local n = healthReportCache.network
    n.status = nStatus
    n.badge = nBadge
    n.primary = cur.worldPing > 0 and string.format("%dms  %.1f%%", cur.worldPing, lossPct) or "--ms  0.0%"
    n.secondary = nSecondary

    local a = healthReportCache.addons
    a.status = aStatus
    a.badge = aBadge
    a.primary = cur.profilerEnabled and string.format("%.2fms  App %.1f", cpuMs, cur.appCpuMs or 0) or "n/a"
    a.secondary = aSecondary

    local m = healthReportCache.memory
    m.status = mStatus
    m.badge = mBadge
    m.primary = string.format("%.1f MB", memMB)
    m.secondary = mSecondary

    return healthReportCache
end

-- Lazily build structured tooltip rows only when a health card is actually hovered.
function Stats.GetHealthTooltipLines(key, statusKey)
    local cur = Stats.current
    local env = Stats.environment or {}
    local probe = ns.probe and ns.probe.GetState() or nil
    local lossPct = probe and probe.lossPct or 0

    if key == "rendering" then
        local recentFreezes, lastFreezeAge, lastFreezeMs, recentStutters = scanRecentIncidents(cur, false)
        local rsNum = tonumber(env.renderScale)
        local scaleStr = rsNum and string.format("%d%%", math.floor(rsNum * 100 + 0.5)) or "100%"
        local vsyncStr = env.vsync == "1" and "On" or (env.vsync == "0" and "Off" or "?")
        local rLines = {
            { label = "FPS / 1% Low", value = string.format("%.1f / %.1f fps", cur.fps, cur.fps1Low), tone = statusKey == "bad" and "bad" or (statusKey == "warn" and "warn" or "good") },
            { label = "Foreground Min", value = cur.fgFpsMin and string.format("%.0f fps", cur.fgFpsMin) or "--" },
            { label = "Frame Time (avg / p99 / pk)", value = string.format("%.1f / %.1f / %.1f ms", cur.avgFrameMs, cur.p99FrameMs, cur.maxFrameMs) },
            { label = "Frame Jitter", value = string.format("±%.2f ms", cur.frameJitterMs or 0), tone = (cur.frameJitterMs or 0) >= 4.0 and "warn" or nil },
            { section = "Display & Context" },
            { label = "Caps & VSync", value = string.format("FG %s | BG %s | VSync %s", tostring(env.maxFPS or "0"), tostring(env.maxFPSBk or "0"), vsyncStr) },
            { label = "Graphics", value = string.format("%s | %s (%s)", tostring(env.gxApi or "?"), tostring(env.physicalRes or "?"), scaleStr) },
            { label = "Zone / State", value = string.format("%s (%s)", tostring(cur.zone ~= "" and cur.zone or "?"), cur.inCombat and "Combat" or "Idle") },
            { section = "Incidents (Last 5m / Session)" },
            { label = "Freezes (>=250ms)", value = string.format("%d / %d", recentFreezes, cur.freezeCount), tone = recentFreezes > 0 and "bad" or nil },
            { label = "Stutters (>=100ms)", value = string.format("%d / %d", recentStutters, cur.stutterCount), tone = recentStutters >= 3 and "warn" or nil },
            { note = "Alerts auto-clear after 5m without new spikes (or click Clear)." },
        }
        if lastFreezeAge then
            table.insert(rLines, #rLines, { label = "Last Freeze", value = string.format("%.0f ms (%s)", lastFreezeMs, formatShortAge(lastFreezeAge)), tone = "bad" })
        end
        return rLines
    elseif key == "network" then
        local _, _, _, _, recentPingSpikes, recentStalls = scanRecentIncidents(cur, false)
        local netDiv = (cur.worldPing > 0 and cur.homePing > 0) and (cur.worldPing - cur.homePing) or 0
        local nagleStr = env.disableServerNagle == "1" and "Off" or (env.disableServerNagle == "0" and "On" or "?")
        return {
            { label = "Home / World Ping", value = string.format("%d / %d ms", cur.homePing, cur.worldPing), tone = cur.worldPing >= 180 and "bad" or (cur.worldPing >= 110 and "warn" or "good") },
            { label = "World Baseline / Delta", value = string.format("%s ms (%+d ms W-H)", cur.worldBaseline and string.format("%.0f", cur.worldBaseline) or "--", netDiv), tone = netDiv >= 80 and "warn" or nil },
            { label = "Jitter (World / Home)", value = string.format("±%.1f / ±%.1f ms", cur.worldJitter, cur.homeJitter) },
            { label = "Bandwidth (In / Out)", value = string.format("%.1f / %.1f KB/s", cur.bwIn, cur.bwOut) },
            { label = "Net Health (Passive)", value = string.format("%.1f%% [%s]", lossPct, probe and probe.health or "Good"), tone = lossPct >= 5.0 and "bad" or (lossPct >= 1.0 and "warn" or "good") },
            { section = "Connection & CVars" },
            { label = "Protocol (Home / World)", value = string.format("%s / %s", tostring(cur.homeIpType or "?"), tostring(cur.worldIpType or "?")) },
            { label = "Nagle / Spell Queue", value = string.format("Nagle %s | SQW %s ms", nagleStr, tostring(env.spellQueueWindow or "?")) },
            { section = "Incidents (Last 5m / Session)" },
            { label = "Ping Spikes", value = string.format("%d / %d", recentPingSpikes, cur.pingSpikeCount), tone = recentPingSpikes > 0 and "warn" or nil },
            { label = "Socket Stalls", value = string.format("%d / %d", recentStalls, cur.bwStallTicks), tone = recentStalls >= 2 and "bad" or nil },
            { note = "Alerts auto-clear after 5m without new spikes (or click Clear)." },
        }
    elseif key == "addons" then
        local _, _, _, _, _, _, _, recentAddonList = scanRecentIncidents(cur, true)
        local cpuMs = cur.overallCpuMs or 0
        local spikes = cur.topSpikeAddons or {}
        local aLines = {
            { label = "Addons (Now / Sess / Pk)", value = cur.profilerEnabled and string.format("%.2f / %.2f / %.1f ms", cpuMs, cur.sessionCpuMs or 0, cur.peakCpuMs or 0) or "n/a", tone = cpuMs >= 8.0 and "bad" or (cpuMs >= 3.0 and "warn" or "good") },
            { label = "Game App (Now / Sess / Pk)", value = cur.appCpuMs and string.format("%.1f / %.1f / %.1f ms", cur.appCpuMs, cur.appSessionCpuMs or 0, cur.appPeakCpuMs or 0) or "n/a" },
            { label = "PerfScope Self / AddOns", value = string.format("%.3f ms  (%s/%s loaded)", cur.selfCpuMs or 0, tostring(env.loadedAddOns or "?"), tostring(env.totalAddOns or "?")) },
            { section = "Recent Spikes (Last 5m)" },
        }
        if recentAddonList and #recentAddonList > 0 then
            for i = 1, math.min(3, #recentAddonList) do
                local rc = recentAddonList[i]
                table.insert(aLines, {
                    label = "  " .. rc.name,
                    value = string.format("%dx>100 / %dx>50 (%s)", rc.over100, rc.over50, formatShortAge(rc.age)),
                    tone = rc.over100 > 0 and "bad" or "warn",
                })
            end
        else
            table.insert(aLines, { label = "  Status", value = "None (all addons smooth)", tone = "good" })
        end
        table.insert(aLines, { section = "Top Spike Offenders (Since Reload)" })
        if #spikes > 0 then
            for i = 1, math.min(3, #spikes) do
                local sp = spikes[i]
                table.insert(aLines, {
                    label = "  " .. sp.name,
                    value = string.format("pk %.1fms (10/50/100: %d/%d/%d)", sp.peakMs or 0, sp.over10 or 0, sp.over50 or 0, sp.over100 or 0),
                    tone = (sp.over100 or 0) > 0 and "bad" or ((sp.over50 or 0) > 0 and "warn" or nil),
                })
            end
        else
            table.insert(aLines, { label = "  Status", value = "No frame spikes recorded", tone = "good" })
        end
        local topCpu = cur.topCpuAddons or {}
        if #topCpu > 0 then
            table.insert(aLines, { section = "Top CPU Addons (Recent / Session)" })
            for i = 1, math.min(3, #topCpu) do
                local it = topCpu[i]
                table.insert(aLines, {
                    label = "  " .. it.name,
                    value = string.format("%.2f / %.2f ms (pk %.1f)", it.ms or 0, it.sessionMs or 0, it.peakMs or 0),
                })
            end
        end
        table.insert(aLines, { note = "Alerts auto-clear after 5m without new spikes (or click Clear)." })
        return aLines
    elseif key == "memory" then
        local memMB = (cur.luaMemKB or 0) / 1024
        local gcRate = cur.gcRateKBs or 0
        local peakMemMB = math.max(memMB, cur.peakLuaMemMB or 0)
        local mLines = {
            { label = "UI Lua Heap (Now / Peak)", value = string.format("%.1f / %.1f MB", memMB, peakMemMB), tone = memMB >= 750 and "bad" or (memMB >= 400 and "warn" or "good") },
            { label = "Addon Memory (Last Scan)", value = (cur.addonMemKB and cur.addonMemKB > 0) and string.format("%.1f MB (self %.1f KB)", cur.addonMemKB / 1024, cur.selfMemKB or 0) or "Not scanned (open Top Addons)" },
            { label = "Allocation Churn", value = string.format("+%.1f KB/s", gcRate), tone = gcRate >= 1500 and "bad" or (gcRate >= 400 and "warn" or "good") },
            { label = "Major GC Sweeps (>2MB)", value = string.format("%d (last -%.1f MB)", cur.gcSweepCount or 0, cur.lastGcDropMB or 0) },
        }
        local topMem = cur.topMemAddons or {}
        if #topMem > 0 then
            table.insert(mLines, { section = "Top Memory Addons (Last Scan)" })
            for i = 1, math.min(3, #topMem) do
                local it = topMem[i]
                table.insert(mLines, {
                    label = "  " .. it.name,
                    value = string.format("%.1f MB", (it.kb or 0) / 1024),
                })
            end
        end
        table.insert(mLines, { section = "Thresholds" })
        table.insert(mLines, { label = "Warn / Issue Heap", value = "400 MB / 750 MB" })
        table.insert(mLines, { label = "Warn / Issue Churn", value = "400 / 1500 KB/s" })
        return mLines
    end
    return nil
end

local function resizeRing(oldRing, newCap)
    local nextRing = ns.NewRingBuffer(newCap)
    if oldRing and oldRing.count > 0 then
        local take = math.min(oldRing.count, newCap)
        local startIdx = oldRing.count - take + 1
        for i = 1, take do
            nextRing:Push(oldRing:Get(startIdx + i - 1))
        end
    end
    return nextRing
end

function Stats.SetLongHistorySize(newCap)
    newCap = math.max(60, math.min(3600, math.floor(tonumber(newCap) or LONG_HISTORY_SIZE)))
    if ns.db then
        ns.db.longHistorySize = newCap
    end
    for k, ring in pairs(Stats.longHistory) do
        if ring.capacity ~= newCap then
            Stats.longHistory[k] = resizeRing(ring, newCap)
        end
    end
end

function Stats.GetLongHistorySize()
    return (ns.db and ns.db.longHistorySize) or LONG_HISTORY_SIZE
end

function Stats.ResetCounters()
    local cur = Stats.current
    cur.freezeCount = 0
    cur.stutterCount = 0
    cur.lastFreezeMs = 0
    cur.pingSpikeCount = 0
    cur.bwStallTicks = 0
    cur.addonSpikeCount = 0
    cur.fgFpsMin = nil
    cur.worldJitter = 0
    cur.homeJitter = 0
    cur.frameJitterMs = 0
    cur.gcRateKBs = 0
    cur.gcSweepCount = 0
    cur.lastGcDropMB = 0
    cur.peakLuaMemMB = 0
    cur.worldBaseline = nil
    lastWorldPing = nil
    lastHomePing = nil
    lastLuaMemKB = nil
    lastLuaMemAt = nil
    gcCycleDropKB = 0
    gcCycleMaxFrameMs = 0
    pendingEventFlags = 0
    sessionStartedAt = time()
    Stats.incidents = {}
    seedAddonSpikeBaselines()
    frameDeltaRing:Clear()
    for _, ring in pairs(Stats.history) do
        ring:Clear()
    end
    for _, ring in pairs(Stats.longHistory) do
        ring:Clear()
    end
end

local tickerFrame = CreateFrame("Frame", "PerfScopeSamplerFrame")

tickerFrame:SetScript("OnUpdate", function(_, elapsed)
    if not ns.db or not ns.db.enabled then
        return
    end

    local now = GetTime()
    local frameMs = elapsed * 1000
    Stats.current.frameMs = frameMs

    -- Peak frame time, percentile ring, and freeze/stutter detection (suppressed during loading screens)
    if now >= ignoreFreezeUntil then
        if frameMs > windowMaxFrameMs then
            windowMaxFrameMs = frameMs
        end
        frameDeltaRing:Push(frameMs)

        local freezeMs = ns.db.freezeThresholdMs or 250
        local stutterMs = ns.db.stutterThresholdMs or 100
        if frameMs >= freezeMs then
            Stats.current.freezeCount = Stats.current.freezeCount + 1
            Stats.current.lastFreezeMs = frameMs
            setPendingFlag(Stats.EVENT_FREEZE)
            pushIncident("bad", "freeze", string.format("%.0f ms freeze%s", frameMs, Stats.current.inCombat and " (Combat)" or ""), { ms = frameMs })
            ns.FireCallback("FREEZE_DETECTED", frameMs)
        elseif frameMs >= stutterMs then
            if not Stats.current.isBgCapped then
                Stats.current.stutterCount = Stats.current.stutterCount + 1
                if (now - lastStutterAt) >= 2.0 then
                    lastStutterAt = now
                    setPendingFlag(Stats.EVENT_STUTTER)
                    pushIncident("warn", "stutter", string.format("%.0f ms stutter%s", frameMs, Stats.current.inCombat and " (Combat)" or ""))
                    ns.FireCallback("STUTTER_DETECTED", frameMs)
                end
            end
        end
    end

    sampleElapsed = sampleElapsed + elapsed
    cpuScanElapsed = cpuScanElapsed + elapsed

    local interval = ns.db.sampleInterval or 1.0
    if sampleElapsed >= interval then
        sampleElapsed = 0
        takeSample()
    end
end)

local function suppressFreezesForLoadingStart()
    ignoreFreezeUntil = GetTime() + 60.0
    windowMaxFrameMs = 0
end

local function suppressFreezesForLoading()
    ignoreFreezeUntil = GetTime() + LOADING_GRACE_SECONDS
    windowMaxFrameMs = 0
end

ns.RegisterWoWEvent("PLAYER_ENTERING_WORLD", function()
    suppressFreezesForLoading()
    refreshZoneAndGroupContext()
    if not Stats.environment.clientVersion then
        Stats.CaptureEnvironment()
    end
end)
ns.RegisterWoWEvent("ZONE_CHANGED_NEW_AREA", refreshZoneAndGroupContext)
ns.RegisterWoWEvent("ZONE_CHANGED", refreshZoneAndGroupContext)
ns.RegisterWoWEvent("ZONE_CHANGED_INDOORS", refreshZoneAndGroupContext)
ns.RegisterWoWEvent("GROUP_ROSTER_UPDATE", refreshZoneAndGroupContext)
ns.RegisterWoWEvent("LOADING_SCREEN_ENABLED", suppressFreezesForLoadingStart)
ns.RegisterWoWEvent("LOADING_SCREEN_DISABLED", suppressFreezesForLoading)

ns.RegisterCallback("ADDON_INITIALIZED", function()
    if ns.db and ns.db.longHistorySize then
        Stats.SetLongHistorySize(ns.db.longHistorySize)
    end
end)

ns.RegisterCallback("CONFIG_RESET", function()
    if ns.db and ns.db.longHistorySize then
        Stats.SetLongHistorySize(ns.db.longHistorySize)
    end
end)

ns.RegisterCallback("PLAYER_READY", function()
    suppressFreezesForLoading()
    refreshZoneAndGroupContext()
    Stats.CaptureEnvironment()
    takeSample()
    Stats.RunApiAudit()
end)
