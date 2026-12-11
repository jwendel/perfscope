local addonName, ns = ...

local Stats = {}
ns.stats = Stats

local HISTORY_SIZE = 60
local FRAME_WINDOW_SIZE = 240
local CPU_SCAN_INTERVAL = 10.0
local LOADING_GRACE_SECONDS = 3.5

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

-- Rolling history buffers for live sparkline graphs (42 samples each).
Stats.history = {
    fps = ns.NewRingBuffer(HISTORY_SIZE),
    worldPing = ns.NewRingBuffer(HISTORY_SIZE),
    homePing = ns.NewRingBuffer(HISTORY_SIZE),
    frameMs = ns.NewRingBuffer(HISTORY_SIZE),
    bwIn = ns.NewRingBuffer(HISTORY_SIZE),
    bwOut = ns.NewRingBuffer(HISTORY_SIZE),
    addonCpuMs = ns.NewRingBuffer(HISTORY_SIZE),
    appCpuMs = ns.NewRingBuffer(HISTORY_SIZE),
    memMB = ns.NewRingBuffer(HISTORY_SIZE),
    lossPct = ns.NewRingBuffer(HISTORY_SIZE),
}

-- Recent per-frame deltas (ms) for 1% Low FPS and p95/p99 frame time.
local frameDeltaRing = ns.NewRingBuffer(FRAME_WINDOW_SIZE)
local frameSortScratch = {}

Stats.environment = {}
Stats.apiAudit = {}

Stats.current = {
    fps = 0,
    fps1Low = 0,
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
local lastSpikeAt = 0
local ignoreFreezeUntil = 0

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

-- Fast per-addon CPU scan using C_AddOnProfiler (safe to run periodically).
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
    local cpuList = {}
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
                    table.insert(cpuList, {
                        name = name,
                        ms = recentMs,
                        sessionMs = sessionMs,
                        encounterMs = encounterMs,
                        peakMs = peakMs,
                        over10 = over10,
                        over50 = over50,
                        over100 = over100,
                    })
                end
            end
        end
    end

    table.sort(cpuList, function(a, b) return a.ms > b.ms end)
    local topCpu = {}
    for i = 1, math.min(10, #cpuList) do
        topCpu[i] = cpuList[i]
    end
    Stats.current.cpuAddonsAll = cpuList
    Stats.current.topCpuAddons = topCpu

    if dbg then
        ns.DebugRecord("addonCpuScan", ns.DebugNowMs() - t0)
    end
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

    table.sort(memList, function(a, b) return a.kb > b.kb end)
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

local function sampleContext(cur)
    cur.inCombat = (InCombatLockdown and InCombatLockdown()) or (UnitAffectingCombat and UnitAffectingCombat("player")) or false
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
        if lastLuaMemKB ~= nil and lastLuaMemAt ~= nil then
            local deltaKB = cur.luaMemKB - lastLuaMemKB
            local dt = now - lastLuaMemAt
            if dt >= 0.2 then
                if deltaKB >= 0 then
                    local rate = deltaKB / dt
                    if cur.gcRateKBs <= 0 then
                        cur.gcRateKBs = rate
                    else
                        cur.gcRateKBs = cur.gcRateKBs * 0.7 + rate * 0.3
                    end
                elseif deltaKB <= -2048 then
                    cur.gcSweepCount = cur.gcSweepCount + 1
                    cur.lastGcDropMB = math.abs(deltaKB) / 1024
                end
            end
        end
        lastLuaMemKB = cur.luaMemKB
        lastLuaMemAt = now
    end
    local doFullCpu = cpuScanElapsed >= CPU_SCAN_INTERVAL
    sampleProfiler(cur, doFullCpu)
    if doFullCpu then
        cpuScanElapsed = 0
        Stats.RefreshAddonCpu()
    end

    -- Gameplay context (zone, combat, group size)
    sampleContext(cur)

    -- Feed passive packet-loss / instability estimator and record history only after loading settles
    if not inGrace then
        local lossPct = 0
        if ns.probe and ns.probe.EvaluateTick then
            local pState = ns.probe.EvaluateTick(cur, stalledThisTick, spikedThisTick)
            lossPct = pState and pState.lossPct or 0
        end

        if cur.fps > 0 then
            Stats.history.fps:Push(cur.fps)
        end
        if cur.worldPing > 0 then
            Stats.history.worldPing:Push(cur.worldPing)
        end
        if cur.homePing > 0 then
            Stats.history.homePing:Push(cur.homePing)
        end
        local peakFrame = cur.maxFrameMs > 0 and cur.maxFrameMs or cur.frameMs
        if peakFrame > 0 then
            Stats.history.frameMs:Push(peakFrame)
        end
        Stats.history.bwIn:Push(cur.bwIn)
        Stats.history.bwOut:Push(cur.bwOut)
        Stats.history.addonCpuMs:Push(cur.overallCpuMs or 0)
        Stats.history.appCpuMs:Push(cur.appCpuMs or 0)
        local memKB = cur.luaMemKB > 0 and cur.luaMemKB or cur.addonMemKB
        Stats.history.memMB:Push(memKB / 1024)
        Stats.history.lossPct:Push(lossPct)
    end

    if dbg then
        local memAfter = collectgarbage("count") or memBefore
        ns.DebugRecord("takeSample", ns.DebugNowMs() - t0, math.max(0, memAfter - memBefore))
    end

    ns.FireCallback("STATS_UPDATED", cur)
end

function Stats.ResetCounters()
    local cur = Stats.current
    cur.freezeCount = 0
    cur.stutterCount = 0
    cur.lastFreezeMs = 0
    cur.pingSpikeCount = 0
    cur.bwStallTicks = 0
    cur.worldJitter = 0
    cur.homeJitter = 0
    cur.frameJitterMs = 0
    cur.gcRateKBs = 0
    cur.gcSweepCount = 0
    cur.lastGcDropMB = 0
    cur.worldBaseline = nil
    lastWorldPing = nil
    lastHomePing = nil
    lastLuaMemKB = nil
    lastLuaMemAt = nil
    frameDeltaRing:Clear()
    for _, ring in pairs(Stats.history) do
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
            ns.FireCallback("FREEZE_DETECTED", frameMs)
        elseif frameMs >= stutterMs then
            Stats.current.stutterCount = Stats.current.stutterCount + 1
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

local function suppressFreezesForLoading()
    ignoreFreezeUntil = GetTime() + LOADING_GRACE_SECONDS
    windowMaxFrameMs = 0
end

ns.RegisterWoWEvent("PLAYER_ENTERING_WORLD", function()
    suppressFreezesForLoading()
    if not Stats.environment.realm then
        Stats.CaptureEnvironment()
    end
end)
ns.RegisterWoWEvent("LOADING_SCREEN_ENABLED", suppressFreezesForLoading)
ns.RegisterWoWEvent("LOADING_SCREEN_DISABLED", suppressFreezesForLoading)

ns.RegisterCallback("PLAYER_READY", function()
    suppressFreezesForLoading()
    Stats.CaptureEnvironment()
    takeSample()
    Stats.RunApiAudit()
end)
