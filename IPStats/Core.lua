local addonName, ns = ...

ns.name = addonName
ns.version = "0.2.0"
ns.prefix = "IPStats"

local getAddOnMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
if getAddOnMetadata then
    local metaVersion = getAddOnMetadata(addonName, "Version")
    if metaVersion and metaVersion ~= "" then
        ns.version = metaVersion
    end
end

-- Default persistent configuration stored in IPStatsDB.
ns.DEFAULTS = {
    schemaVersion = 2,
    enabled = true,
    locked = false,
    visible = true,
    scale = 1.0,
    bgAlpha = 0.78,
    sampleInterval = 1.0,      -- seconds between network/memory/graph samples
    freezeThresholdMs = 250,   -- frame delta >= this counts as a freeze
    stutterThresholdMs = 100,  -- frame delta >= this counts as a stutter
    pingSpikeDeltaMs = 80,     -- world ping jump >= this logs a spike
    pingSpikeAbsMs = 200,      -- world ping >= this logs a spike
    probe = {
        mode = "passive",      -- passive (default) | native (auto if GetNetStats returns 5th val)
        windowSize = 60,       -- rolling 60s window for passive loss/instability estimate
        timeout = 4.0,         -- timeout for manual /ipstats probe test
    },
    recorder = {
        enabled = true,
        snapshotInterval = 5.0,
        maxSessions = 20,
        maxSamplesPerSession = 720,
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
        frametime = true,
        bandwidth = true,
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
    DEFAULT_CHAT_FRAME:AddMessage("|cff4fc3f7[IPStats]|r " .. tostring(msg))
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
            -- index 1 = oldest, index self.count = newest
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
local eventFrame = CreateFrame("Frame", "IPStatsEventFrame")
ns.eventFrame = eventFrame

local eventHandlers = {}

function ns.RegisterWoWEvent(eventName, fn)
    if not eventHandlers[eventName] then
        eventHandlers[eventName] = {}
        eventFrame:RegisterEvent(eventName)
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
    if (db.schemaVersion or 1) < 2 then
        -- v0.1 -> v0.2: enable new graphs and switch probe default to passive
        db.graphs = db.graphs or {}
        if db.graphs.frametime == nil then db.graphs.frametime = true end
        if db.graphs.bandwidth == nil then db.graphs.bandwidth = true end
        if db.graphs.cpu == nil then db.graphs.cpu = true end
        if db.graphs.memory == nil then db.graphs.memory = false end
        db.probe = db.probe or {}
        db.probe.mode = "passive"
        db.probe.windowSize = 60
        db.schemaVersion = 2
    end
end

function ns.ResetConfig()
    local sessions = IPStatsDB and IPStatsDB.sessions or {}
    IPStatsDB = ns.CopyDefaults(ns.DEFAULTS, {})
    IPStatsDB.sessions = sessions
    ns.db = IPStatsDB
    ns.FireCallback("CONFIG_RESET")
end

ns.RegisterWoWEvent("ADDON_LOADED", function(_, loadedName)
    if loadedName ~= addonName then
        return
    end

    IPStatsDB = IPStatsDB or {}
    migrateDB(IPStatsDB)
    IPStatsDB = ns.CopyDefaults(ns.DEFAULTS, IPStatsDB)
    if type(IPStatsDB.sessions) ~= "table" then
        IPStatsDB.sessions = {}
    end
    ns.db = IPStatsDB

    ns.FireCallback("ADDON_INITIALIZED")
end)

ns.RegisterWoWEvent("PLAYER_LOGIN", function()
    ns.FireCallback("PLAYER_READY")
end)

ns.RegisterWoWEvent("PLAYER_LOGOUT", function()
    ns.FireCallback("PLAYER_LEAVING")
end)
