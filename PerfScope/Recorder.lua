local addonName, ns = ...

-- Session recorder that persists hardware/client metadata, compact snapshots,
-- all dynamic C_AddOnProfiler metrics, top CPU/Memory addons, and discrete
-- anomaly events into PerfScopeDB.sessions.

local Recorder = {}
ns.recorder = Recorder

local activeSession = nil
local sessionBaselines = nil
local lastSnapshotAt = 0

local function getZoneInfo()
    local zone = GetRealZoneText() or GetZoneText() or "Unknown"
    local subZone = GetSubZoneText() or ""
    local _, instanceType = IsInInstance()
    return zone, subZone, instanceType or "none"
end

local function round1(n)
    if type(n) ~= "number" then
        return nil
    end
    return math.floor(n * 10 + 0.5) / 10
end

local function round2(n)
    if type(n) ~= "number" then
        return nil
    end
    return math.floor(n * 100 + 0.5) / 100
end

local function shallowCopy(tbl)
    if type(tbl) ~= "table" then
        return nil
    end
    local out = {}
    for k, v in pairs(tbl) do
        out[k] = v
    end
    return out
end

local function pruneOldSessions()
    local sessions = ns.db and ns.db.sessions
    if type(sessions) ~= "table" then
        return
    end
    local maxSessions = math.max(1, (ns.db.recorder and ns.db.recorder.maxSessions) or 20)
    while #sessions > maxSessions do
        if sessions[1] == activeSession then
            break
        end
        table.remove(sessions, 1)
    end
end

Recorder.PruneSessions = pruneOldSessions

local function accumulateCounter(summary, field, curVal)
    curVal = curVal or 0
    if not sessionBaselines then
        sessionBaselines = {}
    end
    local prev = sessionBaselines[field]
    if prev == nil then
        sessionBaselines[field] = curVal
        return
    end
    local delta = curVal >= prev and (curVal - prev) or curVal
    if delta > 0 then
        summary[field] = (summary[field] or 0) + delta
    end
    sessionBaselines[field] = curVal
end

local function recordEvent(kind, detail)
    if not activeSession or not ns.db or not ns.db.recorder.enabled then
        return
    end
    local maxEvents = ns.db.recorder.maxEventsPerSession or 200
    if #activeSession.events >= maxEvents then
        return
    end
    table.insert(activeSession.events, {
        t = time() - activeSession.startedAt,
        kind = kind,
        detail = detail,
    })
end

function Recorder.IsRecording()
    return activeSession ~= nil and ns.db and ns.db.recorder.enabled
end

function Recorder.GetActiveSession()
    return activeSession
end

local function cloneAddonList(list)
    if type(list) ~= "table" then
        return nil
    end
    local out = {}
    for i = 1, #list do
        out[i] = shallowCopy(list[i])
    end
    return out
end

local function flushProfilerSnapshot()
    if not activeSession or not ns.stats then
        return
    end
    if ns.stats.SampleFullProfiler then
        ns.stats.SampleFullProfiler()
    end
    local cur = ns.stats.current
    activeSession.profilerFinal = {
        overall = shallowCopy(cur.profilerOverall),
        app = shallowCopy(cur.profilerApp),
        selfAddon = shallowCopy(cur.profilerSelf),
    }
    activeSession.topCpuAddons = cloneAddonList(cur.topCpuAddons)
    activeSession.topSpikeAddons = cloneAddonList(ns.stats.GetTopSpikeAddons and ns.stats.GetTopSpikeAddons(10) or nil)
    activeSession.topSessionCpuAddons = cloneAddonList(ns.stats.GetTopSessionCpuAddons and ns.stats.GetTopSessionCpuAddons(10) or nil)
    activeSession.topMemAddons = cloneAddonList(cur.topMemAddons)
end

local function finalizeSession(sess)
    if not sess then
        return false, 0, 0
    end
    local sampleCount = sess.samples and #sess.samples or 0
    local eventCount = sess.events and #sess.events or 0
    local hasData = sampleCount > 0 or eventCount > 0
    if not hasData then
        local sessions = ns.db and ns.db.sessions
        if type(sessions) == "table" then
            for i = #sessions, 1, -1 do
                if sessions[i] == sess then
                    table.remove(sessions, i)
                    break
                end
            end
        end
        return false, 0, 0
    end
    flushProfilerSnapshot()
    sess.endedAt = time()
    local dur = math.max(0, (sess.endedAt or 0) - (sess.startedAt or 0))
    return true, sampleCount, dur
end

function Recorder.StartSession()
    if not ns.db then
        return
    end
    if activeSession then
        finalizeSession(activeSession)
        activeSession = nil
    end
    ns.db.recorder.enabled = true

    local now = time()
    local zone, subZone, instanceType = getZoneInfo()
    local env = ns.stats and ns.stats.CaptureEnvironment() or {}
    local charName = UnitName("player")
    if not charName or charName == "" then charName = "Unknown" end
    local realmName = GetRealmName()
    if not realmName or realmName == "" then realmName = (env and env.realm) or "Unknown" end

    activeSession = {
        startedAt = now,
        endedAt = now,
        character = charName,
        realm = realmName,
        startZone = zone,
        startSubZone = subZone,
        instanceType = instanceType,
        environment = shallowCopy(env),
        sampleSchema = {
            "offsetSec", "fps", "fps1Low", "maxFrameMs",
            "homePing", "worldPing", "worldJitter",
            "bwIn", "bwOut", "lossPct",
            "addonCpuMs", "appCpuMs", "memMB",
            "inCombat", "groupSize",
            "frameJitterMs", "gcRateKBs", "bgCapped",
        },
        summary = {
            sampleCount = 0,
            fpsMin = nil,
            fgFpsMin = nil,
            fpsMax = nil,
            fpsSum = 0,
            fps1LowMin = nil,
            frameMsMax = 0,
            frameJitterMaxMs = 0,
            worldPingMin = nil,
            worldPingMax = nil,
            worldPingSum = 0,
            worldPingCount = 0,
            homePingSum = 0,
            jitterMax = 0,
            bwInMax = 0,
            bwOutMax = 0,
            memMaxKB = 0,
            gcRateMaxKBs = 0,
            gcSweepCount = 0,
            addonCpuMaxMs = 0,
            appCpuMaxMs = 0,
            freezeCount = 0,
            stutterCount = 0,
            pingSpikeCount = 0,
            bwStallTicks = 0,
            addonSpikeCount = 0,
            lossMaxPct = 0,
            ipHome = nil,
            ipWorld = nil,
        },
        samples = {},
        events = {},
    }

    table.insert(ns.db.sessions, activeSession)
    pruneOldSessions()
    local cur = ns.stats and ns.stats.current or nil
    sessionBaselines = {
        freezeCount = cur and cur.freezeCount or 0,
        stutterCount = cur and cur.stutterCount or 0,
        pingSpikeCount = cur and cur.pingSpikeCount or 0,
        bwStallTicks = cur and cur.bwStallTicks or 0,
        addonSpikeCount = cur and cur.addonSpikeCount or 0,
        gcSweepCount = cur and cur.gcSweepCount or 0,
    }
    lastSnapshotAt = 0
    return activeSession
end

function Recorder.StopSession()
    local saved, samples, dur = false, 0, 0
    if activeSession then
        saved, samples, dur = finalizeSession(activeSession)
        activeSession = nil
    end
    if ns.db and ns.db.recorder then
        ns.db.recorder.enabled = false
    end
    return saved, samples, dur
end

function Recorder.ClearSessions()
    if not ns.db then
        return
    end
    local wasRecording = Recorder.IsRecording()
    activeSession = nil
    ns.db.sessions = {}
    if wasRecording then
        Recorder.StartSession()
    end
end

local function onStatsUpdated(cur)
    if not activeSession or not ns.db or not ns.db.recorder.enabled then
        return
    end
    if ns.stats and ns.stats.IsInLoadingGrace and ns.stats.IsInLoadingGrace() then
        return
    end

    local now = GetTime()
    local interval = ns.db.recorder.snapshotInterval or 5.0
    if lastSnapshotAt > 0 and (now - lastSnapshotAt) < interval then
        return
    end
    lastSnapshotAt = now

    local dbg = ns.db and ns.db.debug
    local t0 = dbg and ns.DebugNowMs() or nil

    -- Backfill startZone if PLAYER_LOGIN fired before zone text populated
    if (not activeSession.startZone or activeSession.startZone == "" or activeSession.startZone == "Unknown")
        and cur.zone and cur.zone ~= "" and cur.zone ~= "Unknown" then
        activeSession.startZone = cur.zone
        activeSession.startSubZone = cur.subZone or ""
        activeSession.instanceType = cur.instanceType or "none"
    end

    local s = activeSession.summary
    local probeState = ns.probe and ns.probe.GetState() or nil

    s.sampleCount = s.sampleCount + 1
    s.fpsSum = s.fpsSum + cur.fps
    if s.fpsMin == nil or cur.fps < s.fpsMin then s.fpsMin = round1(cur.fps) end
    if not cur.isBgCapped and cur.fps > 0 and (s.fgFpsMin == nil or cur.fps < s.fgFpsMin) then
        s.fgFpsMin = round1(cur.fps)
    end
    if s.fpsMax == nil or cur.fps > s.fpsMax then s.fpsMax = round1(cur.fps) end
    if cur.fps1Low > 0 and (s.fps1LowMin == nil or cur.fps1Low < s.fps1LowMin) then
        s.fps1LowMin = round1(cur.fps1Low)
    end
    if cur.maxFrameMs > s.frameMsMax then
        s.frameMsMax = round1(cur.maxFrameMs)
    end
    if cur.frameJitterMs and cur.frameJitterMs > (s.frameJitterMaxMs or 0) then
        s.frameJitterMaxMs = round2(cur.frameJitterMs)
    end

    if cur.worldPing > 0 then
        s.worldPingSum = s.worldPingSum + cur.worldPing
        s.worldPingCount = (s.worldPingCount or 0) + 1
        if s.worldPingMin == nil or cur.worldPing < s.worldPingMin then s.worldPingMin = cur.worldPing end
        if s.worldPingMax == nil or cur.worldPing > s.worldPingMax then s.worldPingMax = cur.worldPing end
    end

    s.homePingSum = s.homePingSum + cur.homePing
    if cur.worldJitter > s.jitterMax then s.jitterMax = round1(cur.worldJitter) end
    if cur.bwIn > s.bwInMax then s.bwInMax = round1(cur.bwIn) end
    if cur.bwOut > s.bwOutMax then s.bwOutMax = round1(cur.bwOut) end

    local memKB = cur.luaMemKB > 0 and cur.luaMemKB or cur.addonMemKB
    if memKB > s.memMaxKB then s.memMaxKB = math.floor(memKB) end
    if cur.gcRateKBs and cur.gcRateKBs > (s.gcRateMaxKBs or 0) then
        s.gcRateMaxKBs = round1(cur.gcRateKBs)
    end
    accumulateCounter(s, "gcSweepCount", cur.gcSweepCount)
    if cur.overallCpuMs and cur.overallCpuMs > s.addonCpuMaxMs then
        s.addonCpuMaxMs = round2(cur.overallCpuMs)
    end
    if cur.appCpuMs and cur.appCpuMs > s.appCpuMaxMs then
        s.appCpuMaxMs = round2(cur.appCpuMs)
    end

    accumulateCounter(s, "freezeCount", cur.freezeCount)
    accumulateCounter(s, "stutterCount", cur.stutterCount)
    accumulateCounter(s, "pingSpikeCount", cur.pingSpikeCount)
    accumulateCounter(s, "bwStallTicks", cur.bwStallTicks)
    accumulateCounter(s, "addonSpikeCount", cur.addonSpikeCount)
    s.ipHome = cur.homeIpType
    s.ipWorld = cur.worldIpType

    if cur.topSpikeAddons then
        activeSession.topSpikeAddons = cur.topSpikeAddons
    end

    local lossPct = probeState and round1(probeState.lossPct) or 0
    if lossPct > s.lossMaxPct then
        s.lossMaxPct = lossPct
    end

    local maxSamples = ns.db.recorder.maxSamplesPerSession or 720
    if #activeSession.samples < maxSamples then
        table.insert(activeSession.samples, {
            time() - activeSession.startedAt,
            round1(cur.fps),
            round1(cur.fps1Low),
            round1(cur.maxFrameMs),
            cur.homePing,
            cur.worldPing,
            round1(cur.worldJitter),
            round1(cur.bwIn),
            round1(cur.bwOut),
            lossPct,
            round2(cur.overallCpuMs) or 0,
            round2(cur.appCpuMs) or 0,
            round1(memKB / 1024),
            cur.inCombat and 1 or 0,
            cur.groupSize,
            round2(cur.frameJitterMs or 0),
            round1(cur.gcRateKBs or 0),
            cur.isBgCapped and 1 or 0,
        })
    end

    activeSession.endedAt = time()

    if dbg then
        ns.DebugRecord("recorderSnapshot", ns.DebugNowMs() - t0)
    end
end

ns.RegisterCallback("STATS_UPDATED", onStatsUpdated)

ns.RegisterCallback("FREEZE_DETECTED", function(frameMs)
    recordEvent("freeze", { ms = round1(frameMs), inCombat = ns.stats.current.inCombat and 1 or 0 })
end)

ns.RegisterCallback("STUTTER_DETECTED", function(frameMs)
    recordEvent("stutter", { ms = round1(frameMs), inCombat = ns.stats.current.inCombat and 1 or 0 })
end)

ns.RegisterCallback("PING_SPIKE", function(newPing, oldPing)
    recordEvent("ping_spike", { worldPing = newPing, prevPing = oldPing })
end)

ns.RegisterCallback("BW_STALL", function(worldPing)
    recordEvent("bw_stall", { worldPing = worldPing })
end)

ns.RegisterCallback("GC_SWEEP", function(dropMB, frameMs)
    recordEvent("gc_sweep", { dropMB = round1(dropMB), frameMs = round1(frameMs) })
end)

ns.RegisterCallback("ADDON_SPIKE", function(addon, thresholdMs, count, peakMs)
    recordEvent("addon_spike", { addon = addon, thresholdMs = thresholdMs, count = count, peakMs = round1(peakMs) })
end)

ns.RegisterWoWEvent("ZONE_CHANGED_NEW_AREA", function()
    local zone, subZone, instanceType = getZoneInfo()
    if activeSession and (not activeSession.startZone or activeSession.startZone == "" or activeSession.startZone == "Unknown")
        and zone and zone ~= "" and zone ~= "Unknown" then
        activeSession.startZone = zone
        activeSession.startSubZone = subZone
        activeSession.instanceType = instanceType
    end
    recordEvent("zone_change", { zone = zone, instanceType = instanceType })
end)

ns.RegisterCallback("PLAYER_READY", function()
    if ns.db and ns.db.recorder and ns.db.recorder.enabled then
        Recorder.StartSession()
    end
end)

ns.RegisterCallback("CONFIG_RESET", function()
    if ns.db and ns.db.recorder and ns.db.recorder.enabled and not activeSession then
        Recorder.StartSession()
    elseif activeSession and ns.stats and ns.stats.current then
        local cur = ns.stats.current
        sessionBaselines = {
            freezeCount = cur.freezeCount or 0,
            stutterCount = cur.stutterCount or 0,
            pingSpikeCount = cur.pingSpikeCount or 0,
            bwStallTicks = cur.bwStallTicks or 0,
            addonSpikeCount = cur.addonSpikeCount or 0,
            gcSweepCount = cur.gcSweepCount or 0,
        }
    end
end)

ns.RegisterCallback("PLAYER_LEAVING", function()
    if activeSession then
        finalizeSession(activeSession)
        activeSession = nil
    end
end)
