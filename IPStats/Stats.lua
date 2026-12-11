local addonName, ns = ...

local Stats = {}
ns.stats = Stats

local HISTORY_SIZE = 40
local MEM_SCAN_INTERVAL = 10.0
local LOADING_GRACE_SECONDS = 3.5

local getNumAddOns = (C_AddOns and C_AddOns.GetNumAddOns) or GetNumAddOns
local isAddOnLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded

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

Stats.history = {
    fps = ns.NewRingBuffer(HISTORY_SIZE),
    worldPing = ns.NewRingBuffer(HISTORY_SIZE),
    homePing = ns.NewRingBuffer(HISTORY_SIZE),
    frameMs = ns.NewRingBuffer(HISTORY_SIZE),
}

Stats.current = {
    fps = 0,
    frameMs = 0,
    maxFrameMs = 0,
    homePing = 0,
    worldPing = 0,
    worldJitter = 0,
    bwIn = 0,
    bwOut = 0,
    bwAvailable = nil,
    downloadedPct = nil,
    bgLoading = false,
    streamingStatus = nil,
    homeIpType = "?",
    worldIpType = "?",
    luaMemKB = 0,
    addonMemKB = 0,
    selfMemKB = 0,
    profilerEnabled = false,
    overallCpuMs = nil,
    appCpuMs = nil,
    peakCpuMs = nil,
    selfCpuMs = nil,
    cpuOver5Ms = nil,
    cpuOver10Ms = nil,
    freezeCount = 0,
    stutterCount = 0,
    lastFreezeMs = 0,
    pingSpikeCount = 0,
    bwStallTicks = 0,
}

local sampleElapsed = 0
local memScanElapsed = MEM_SCAN_INTERVAL
local windowMaxFrameMs = 0
local lastWorldPing = nil
local lastSpikeAt = 0
local ignoreFreezeUntil = 0

function Stats.RefreshAddonMemory()
    if type(UpdateAddOnMemoryUsage) ~= "function" or type(GetAddOnMemoryUsage) ~= "function" then
        return
    end
    UpdateAddOnMemoryUsage()
    local total = 0
    local selfMem = 0
    local count = getNumAddOns and getNumAddOns() or 0
    for i = 1, count do
        if not isAddOnLoaded or isAddOnLoaded(i) then
            local mem = GetAddOnMemoryUsage(i) or 0
            total = total + mem
        end
    end
    selfMem = GetAddOnMemoryUsage(addonName) or 0
    Stats.current.addonMemKB = total
    Stats.current.selfMemKB = selfMem
end

local function sampleProfiler(cur)
    if not (C_AddOnProfiler and C_AddOnProfiler.IsEnabled and Enum and Enum.AddOnProfilerMetric) then
        cur.profilerEnabled = false
        return
    end

    local okEnabled, enabled = safeCall(C_AddOnProfiler.IsEnabled)
    if not okEnabled or not enabled then
        cur.profilerEnabled = false
        return
    end

    cur.profilerEnabled = true
    local M = Enum.AddOnProfilerMetric

    if M.RecentAverageTime then
        local ok, v = safeCall(C_AddOnProfiler.GetOverallMetric, M.RecentAverageTime)
        cur.overallCpuMs = ok and v or nil

        local okApp, vApp = safeCall(C_AddOnProfiler.GetApplicationMetric, M.RecentAverageTime)
        cur.appCpuMs = okApp and vApp or nil

        local okSelf, vSelf = safeCall(C_AddOnProfiler.GetAddOnMetric, addonName, M.RecentAverageTime)
        cur.selfCpuMs = okSelf and vSelf or nil
    end

    if M.PeakTime then
        local okPeak, vPeak = safeCall(C_AddOnProfiler.GetOverallMetric, M.PeakTime)
        cur.peakCpuMs = okPeak and vPeak or nil
    end

    if M.CountTimeOver5Ms then
        local ok5, v5 = safeCall(C_AddOnProfiler.GetOverallMetric, M.CountTimeOver5Ms)
        cur.cpuOver5Ms = ok5 and v5 or nil
    end

    if M.CountTimeOver10Ms then
        local ok10, v10 = safeCall(C_AddOnProfiler.GetOverallMetric, M.CountTimeOver10Ms)
        cur.cpuOver10Ms = ok10 and v10 or nil
    end
end

local function takeSample()
    local db = ns.db
    local cur = Stats.current
    local now = GetTime()

    -- Frame rate & worst frame time since last sample
    cur.fps = GetFramerate() or 0
    cur.maxFrameMs = windowMaxFrameMs
    windowMaxFrameMs = 0

    -- Network bandwidth & latency
    local bwIn, bwOut, homePing, worldPing = GetNetStats()
    cur.bwIn = bwIn or 0
    cur.bwOut = bwOut or 0
    cur.homePing = homePing or 0
    cur.worldPing = worldPing or 0

    -- Passive world ping jitter & spike tracking
    if lastWorldPing ~= nil and cur.worldPing > 0 then
        local delta = math.abs(cur.worldPing - lastWorldPing)
        if delta > 0 then
            cur.worldJitter = cur.worldJitter * 0.7 + delta * 0.3
        else
            cur.worldJitter = cur.worldJitter * 0.85
        end

        local spikeDelta = db and db.pingSpikeDeltaMs or 80
        local spikeAbs = db and db.pingSpikeAbsMs or 200
        local isSpike = (cur.worldPing - lastWorldPing >= spikeDelta)
            or (cur.worldPing >= spikeAbs and lastWorldPing < spikeAbs)
        if isSpike and (now - lastSpikeAt) >= 5.0 then
            lastSpikeAt = now
            cur.pingSpikeCount = cur.pingSpikeCount + 1
            ns.FireCallback("PING_SPIKE", cur.worldPing, lastWorldPing)
        end
    end
    if cur.worldPing > 0 then
        lastWorldPing = cur.worldPing
    end

    -- Passive bandwidth stall detection (ignoring loading screens)
    if now >= ignoreFreezeUntil and cur.bwIn == 0 and cur.bwOut == 0 then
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

    -- Memory (Lua heap every tick; full addon scan every MEM_SCAN_INTERVAL)
    cur.luaMemKB = collectgarbage("count") or 0
    if memScanElapsed >= MEM_SCAN_INTERVAL then
        memScanElapsed = 0
        Stats.RefreshAddonMemory()
    end

    -- C_AddOnProfiler CPU metrics (if available & enabled)
    sampleProfiler(cur)

    -- Record into ring buffers for live sparklines
    Stats.history.fps:Push(cur.fps)
    Stats.history.worldPing:Push(cur.worldPing)
    Stats.history.homePing:Push(cur.homePing)
    Stats.history.frameMs:Push(cur.maxFrameMs)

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
    lastWorldPing = nil
    Stats.history.fps:Clear()
    Stats.history.worldPing:Clear()
    Stats.history.homePing:Clear()
    Stats.history.frameMs:Clear()
end

local tickerFrame = CreateFrame("Frame", "IPStatsSamplerFrame")

tickerFrame:SetScript("OnUpdate", function(_, elapsed)
    if not ns.db or not ns.db.enabled then
        return
    end

    local now = GetTime()
    local frameMs = elapsed * 1000
    Stats.current.frameMs = frameMs
    if frameMs > windowMaxFrameMs then
        windowMaxFrameMs = frameMs
    end

    -- Freeze / stutter detection (suppressed briefly after loading screens)
    if now >= ignoreFreezeUntil then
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
    memScanElapsed = memScanElapsed + elapsed

    local interval = ns.db.sampleInterval or 1.0
    if sampleElapsed >= interval then
        sampleElapsed = 0
        takeSample()
    end
end)

local function suppressFreezesForLoading()
    ignoreFreezeUntil = GetTime() + LOADING_GRACE_SECONDS
end

ns.RegisterWoWEvent("PLAYER_ENTERING_WORLD", suppressFreezesForLoading)
ns.RegisterWoWEvent("LOADING_SCREEN_DISABLED", suppressFreezesForLoading)

ns.RegisterCallback("PLAYER_READY", function()
    suppressFreezesForLoading()
    takeSample()
end)
