local addonName, ns = ...

-- Session recorder that persists compact performance/network snapshots and
-- discrete anomaly events (freezes, ping spikes, probe timeouts, zone changes)
-- into IPStatsDB.sessions so stats can be inspected or exported after play.

local Recorder = {}
ns.recorder = Recorder

local activeSession = nil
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

local function pruneOldSessions()
    local sessions = ns.db and ns.db.sessions
    if type(sessions) ~= "table" then
        return
    end
    local maxSessions = (ns.db.recorder and ns.db.recorder.maxSessions) or 20
    while #sessions > maxSessions do
        table.remove(sessions, 1)
    end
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

function Recorder.StartSession()
    if not ns.db then
        return
    end
    ns.db.recorder.enabled = true

    local now = time()
    local zone, subZone, instanceType = getZoneInfo()
    local buildVersion, buildNumber, _, interfaceVersion = GetBuildInfo()
    local charName = UnitName("player") or "Unknown"
    local realmName = GetRealmName() or "Unknown"

    activeSession = {
        startedAt = now,
        endedAt = now,
        character = charName,
        realm = realmName,
        clientVersion = buildVersion,
        buildNumber = buildNumber,
        interfaceVersion = interfaceVersion,
        startZone = zone,
        startSubZone = subZone,
        instanceType = instanceType,
        summary = {
            sampleCount = 0,
            fpsMin = nil,
            fpsMax = nil,
            fpsSum = 0,
            worldPingMin = nil,
            worldPingMax = nil,
            worldPingSum = 0,
            homePingSum = 0,
            jitterMax = 0,
            bwInMax = 0,
            bwOutMax = 0,
            memMaxKB = 0,
            freezeCount = 0,
            stutterCount = 0,
            pingSpikeCount = 0,
            probeSent = 0,
            probeLost = 0,
            probeLossMaxPct = 0,
        },
        samples = {},
        events = {},
    }

    table.insert(ns.db.sessions, activeSession)
    pruneOldSessions()
    lastSnapshotAt = 0
    return activeSession
end

function Recorder.StopSession()
    if activeSession then
        activeSession.endedAt = time()
        activeSession = nil
    end
    if ns.db and ns.db.recorder then
        ns.db.recorder.enabled = false
    end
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

    local now = GetTime()
    local interval = ns.db.recorder.snapshotInterval or 5.0
    if lastSnapshotAt > 0 and (now - lastSnapshotAt) < interval then
        return
    end
    lastSnapshotAt = now

    local s = activeSession.summary
    local probeState = ns.probe and ns.probe.GetState() or nil

    s.sampleCount = s.sampleCount + 1
    s.fpsSum = s.fpsSum + cur.fps
    if s.fpsMin == nil or cur.fps < s.fpsMin then
        s.fpsMin = round1(cur.fps)
    end
    if s.fpsMax == nil or cur.fps > s.fpsMax then
        s.fpsMax = round1(cur.fps)
    end

    if cur.worldPing > 0 then
        s.worldPingSum = s.worldPingSum + cur.worldPing
        if s.worldPingMin == nil or cur.worldPing < s.worldPingMin then
            s.worldPingMin = cur.worldPing
        end
        if s.worldPingMax == nil or cur.worldPing > s.worldPingMax then
            s.worldPingMax = cur.worldPing
        end
    end

    s.homePingSum = s.homePingSum + cur.homePing
    if cur.worldJitter > s.jitterMax then
        s.jitterMax = round1(cur.worldJitter)
    end
    if cur.bwIn > s.bwInMax then
        s.bwInMax = round1(cur.bwIn)
    end
    if cur.bwOut > s.bwOutMax then
        s.bwOutMax = round1(cur.bwOut)
    end
    if cur.luaMemKB > s.memMaxKB then
        s.memMaxKB = math.floor(cur.luaMemKB)
    end

    s.freezeCount = cur.freezeCount
    s.stutterCount = cur.stutterCount
    s.pingSpikeCount = cur.pingSpikeCount

    local lossPct = 0
    local probeRtt = nil
    if probeState then
        s.probeSent = probeState.sent
        s.probeLost = probeState.lost
        lossPct = round1(probeState.lossPct) or 0
        if lossPct > s.probeLossMaxPct then
            s.probeLossMaxPct = lossPct
        end
        probeRtt = round1(probeState.lastRttMs)
    end

    local maxSamples = ns.db.recorder.maxSamplesPerSession or 720
    if #activeSession.samples < maxSamples then
        -- Compact positional tuple to keep SavedVariables lean:
        -- { offsetSec, fps, maxFrameMs, homePing, worldPing, bwIn, bwOut, lossPct, probeRtt, overallCpuMs }
        table.insert(activeSession.samples, {
            time() - activeSession.startedAt,
            round1(cur.fps),
            round1(cur.maxFrameMs),
            cur.homePing,
            cur.worldPing,
            round1(cur.bwIn),
            round1(cur.bwOut),
            lossPct,
            probeRtt,
            round1(cur.overallCpuMs),
        })
    end

    activeSession.endedAt = time()
end

ns.RegisterCallback("STATS_UPDATED", onStatsUpdated)

ns.RegisterCallback("FREEZE_DETECTED", function(frameMs)
    recordEvent("freeze", { ms = round1(frameMs) })
end)

ns.RegisterCallback("PING_SPIKE", function(newPing, oldPing)
    recordEvent("ping_spike", { worldPing = newPing, prevPing = oldPing })
end)

ns.RegisterCallback("PROBE_TIMEOUT", function(probeSeq, lossPct)
    recordEvent("probe_timeout", { seq = probeSeq, lossPct = round1(lossPct) })
end)

ns.RegisterWoWEvent("ZONE_CHANGED_NEW_AREA", function()
    local zone, _, instanceType = getZoneInfo()
    recordEvent("zone_change", { zone = zone, instanceType = instanceType })
end)

ns.RegisterCallback("PLAYER_READY", function()
    if ns.db and ns.db.recorder and ns.db.recorder.enabled then
        Recorder.StartSession()
    end
end)

ns.RegisterCallback("PLAYER_LEAVING", function()
    if activeSession then
        activeSession.endedAt = time()
    end
end)
