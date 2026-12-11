local addonName, ns = ...

ns.name = addonName
ns.version = "0.3.0"
ns.prefix = "PerfScope"
ns.iconPath = "Interface\\AddOns\\PerfScope\\Media\\Icon"

local getAddOnMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
if getAddOnMetadata then
    local metaVersion = getAddOnMetadata(addonName, "Version")
    if metaVersion and metaVersion ~= "" then
        ns.version = metaVersion
    end
end

-- Default persistent configuration stored in PerfScopeDB.
ns.DEFAULTS = {
    schemaVersion = 6,
    enabled = true,
    debug = false,
    locked = false,
    visible = true,
    compact = false,
    scale = 1.0,
    bgAlpha = 0.84,
    sampleInterval = 1.0,      -- seconds between network/memory/graph samples
    longHistorySize = 300,     -- samples kept for Dashboard Diagnostics timelines (300 @ 1s = 5m)
    freezeThresholdMs = 250,   -- frame delta >= this counts as a freeze
    stutterThresholdMs = 100,  -- frame delta >= this counts as a stutter
    pingSpikeDeltaMs = 80,     -- world ping jump >= this logs a spike
    pingSpikeAbsMs = 200,      -- world ping >= this logs a spike
    probe = {
        mode = "passive",
        windowSize = 60,
        timeout = 4.0,
    },
    recorder = {
        enabled = true,
        snapshotInterval = 2.0,
        maxSessions = 20,
        maxSamplesPerSession = 900,
        maxEventsPerSession = 200,
    },
    metrics = {
        fps = true,
        ping = true,
        packetloss = true,
        bandwidth = true,
        freezes = true,
        memory = true,
        cpu = true,
    },
    graphs = {
        fps = true,
        ping = true,
        loss = false,
        frametime = true,
        bandwidth = false,
        cpu = true,
        memory = false,
    },
    position = {
        point = "TOPLEFT",
        relativePoint = "TOPLEFT",
        x = 24,
        y = -120,
    },
}

-- Deep copy defaults into destination without clobbering existing user values.
function ns.CopyDefaults(src, dst)
    if type(src) ~= "table" then
        return dst
    end
    if type(dst) ~= "table" then
        dst = {}
    end
    for k, v in pairs(src) do
        if type(v) == "table" then
            dst[k] = ns.CopyDefaults(v, dst[k])
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
    return dst
end

function ns.Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff4fc3f7[PerfScope]|r " .. tostring(msg))
end

-- Lightweight internal pub/sub callback bus between addon modules.
ns.callbacks = {}

function ns.RegisterCallback(eventName, fn)
    if not ns.callbacks[eventName] then
        ns.callbacks[eventName] = {}
    end
    table.insert(ns.callbacks[eventName], fn)
end

function ns.FireCallback(eventName, ...)
    local list = ns.callbacks[eventName]
    if not list then
        return
    end
    for i = 1, #list do
        list[i](...)
    end
end

-- Fixed-capacity ring buffer for sparklines and rolling percentiles.
function ns.NewRingBuffer(capacity)
    return {
        capacity = capacity,
        values = {},
        head = 0,
        count = 0,
        Push = function(self, value)
            self.head = (self.head % self.capacity) + 1
            self.values[self.head] = value
            if self.count < self.capacity then
                self.count = self.count + 1
            end
        end,
        Get = function(self, index)
            if index < 1 or index > self.count then
                return nil
            end
            local start = self.head - self.count + index
            if start <= 0 then
                start = start + self.capacity
            end
            return self.values[start]
        end,
        Clear = function(self)
            self.values = {}
            self.head = 0
            self.count = 0
        end,
    }
end

-- Central WoW event dispatcher frame.
local eventFrame = CreateFrame("Frame", "PerfScopeEventFrame")
ns.eventFrame = eventFrame

local eventHandlers = {}

function ns.RegisterWoWEvent(eventName, fn)
    if not eventHandlers[eventName] then
        local ok = pcall(eventFrame.RegisterEvent, eventFrame, eventName)
        if not ok then
            return
        end
        eventHandlers[eventName] = {}
    end
    table.insert(eventHandlers[eventName], fn)
end

eventFrame:SetScript("OnEvent", function(_, eventName, ...)
    local handlers = eventHandlers[eventName]
    if not handlers then
        return
    end
    for i = 1, #handlers do
        handlers[i](eventName, ...)
    end
end)

local function migrateDB(db)
    local ver = db.schemaVersion or 1
    if ver < 2 then
        db.graphs = db.graphs or {}
        if db.graphs.frametime == nil then db.graphs.frametime = true end
        if db.graphs.cpu == nil then db.graphs.cpu = true end
        if db.graphs.memory == nil then db.graphs.memory = false end
        db.probe = db.probe or {}
        db.probe.mode = "passive"
        db.probe.windowSize = 60
    end
    if ver < 3 then
        if db.compact == nil then db.compact = false end
        if db.bgAlpha == nil or db.bgAlpha < 0.8 then db.bgAlpha = 0.84 end
        db.graphs = db.graphs or {}
        if db.graphs.bandwidth == nil then db.graphs.bandwidth = false end
        db.schemaVersion = 3
    end
    if ver < 4 then
        db.graphs = db.graphs or {}
        if db.graphs.loss == nil then db.graphs.loss = false end
        if db.debug == nil then db.debug = false end
        db.schemaVersion = 4
    end
    if ver < 5 then
        db.recorder = db.recorder or {}
        if db.recorder.snapshotInterval == nil or db.recorder.snapshotInterval == 5.0 then
            db.recorder.snapshotInterval = 2.0
        end
        if db.recorder.maxSamplesPerSession == nil or db.recorder.maxSamplesPerSession == 720 then
            db.recorder.maxSamplesPerSession = 900
        end
        db.schemaVersion = 5
    end
    if ver < 6 then
        if db.longHistorySize == nil then
            db.longHistorySize = 300
        end
        db.schemaVersion = 6
    end
end

function ns.ResetConfig()
    local sessions = PerfScopeDB and PerfScopeDB.sessions or {}
    local audit = PerfScopeDB and PerfScopeDB.apiAudit or nil
    PerfScopeDB = ns.CopyDefaults(ns.DEFAULTS, {})
    PerfScopeDB.sessions = sessions
    PerfScopeDB.apiAudit = audit
    PerfScopeDB.debugStats = nil
    ns.db = PerfScopeDB
    ns.FireCallback("CONFIG_RESET")
end

-- Opt-in high-resolution internal profiler (zero overhead when ns.db.debug is false).
local getProfileMs = debugprofilestop

function ns.DebugNowMs()
    if getProfileMs then
        return getProfileMs()
    end
    return GetTime() * 1000
end

local function ensureDebugStats()
    if not ns.db then
        return nil
    end
    if type(ns.db.debugStats) ~= "table" then
        ns.db.debugStats = {
            startedAt = time(),
            phases = {},
            spikes = {},
            chartBars = { updated = 0, skipped = 0 },
        }
    end
    return ns.db.debugStats
end

function ns.DebugRecord(phase, dtMs, allocKb)
    if not (ns.db and ns.db.debug) then
        return
    end
    local ds = ensureDebugStats()
    if not ds then
        return
    end
    local p = ds.phases[phase]
    if not p then
        p = {
            count = 0,
            sumMs = 0,
            maxMs = 0,
            over1Ms = 0,
            lastMs = 0,
            allocKbSum = 0,
            allocKbMax = 0,
        }
        ds.phases[phase] = p
    end
    p.count = p.count + 1
    p.sumMs = p.sumMs + dtMs
    p.lastMs = dtMs
    if dtMs > p.maxMs then
        p.maxMs = dtMs
    end
    if dtMs >= 1.0 then
        p.over1Ms = p.over1Ms + 1
        if #ds.spikes < 100 then
            table.insert(ds.spikes, {
                t = time() - (ds.startedAt or time()),
                phase = phase,
                ms = math.floor(dtMs * 1000 + 0.5) / 1000,
                kb = allocKb and (math.floor(allocKb * 10 + 0.5) / 10) or nil,
            })
        end
    end
    if allocKb and allocKb > 0 then
        p.allocKbSum = p.allocKbSum + allocKb
        if allocKb > p.allocKbMax then
            p.allocKbMax = allocKb
        end
    end
end

function ns.DebugCountBars(updated, skipped)
    if not (ns.db and ns.db.debug) then
        return
    end
    local ds = ensureDebugStats()
    if not ds then
        return
    end
    ds.chartBars.updated = (ds.chartBars.updated or 0) + updated
    ds.chartBars.skipped = (ds.chartBars.skipped or 0) + skipped
end

function ns.DebugClear()
    if not ns.db then
        return
    end
    ns.db.debugStats = {
        startedAt = time(),
        phases = {},
        spikes = {},
        chartBars = { updated = 0, skipped = 0 },
    }
end

ns.RegisterWoWEvent("ADDON_LOADED", function(_, loadedName)
    if loadedName ~= addonName then
        return
    end

    PerfScopeDB = PerfScopeDB or {}
    migrateDB(PerfScopeDB)
    PerfScopeDB = ns.CopyDefaults(ns.DEFAULTS, PerfScopeDB)
    if type(PerfScopeDB.sessions) ~= "table" then
        PerfScopeDB.sessions = {}
    end
    ns.db = PerfScopeDB

    ns.FireCallback("ADDON_INITIALIZED")
end)

ns.RegisterWoWEvent("PLAYER_LOGIN", function()
    ns.FireCallback("PLAYER_READY")
end)

ns.RegisterWoWEvent("PLAYER_LOGOUT", function()
    ns.FireCallback("PLAYER_LEAVING")
end)
