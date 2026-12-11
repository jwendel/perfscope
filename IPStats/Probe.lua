local addonName, ns = ...

-- Loopback self-whisper probe for estimating addon-channel RTT, jitter, and
-- packet drops. WoW does not expose a native GetPacketLoss() Lua API, so this
-- sends a low-frequency whisper via C_ChatInfo.SendAddonMessage to the player
-- and measures round-trip time and timeouts.
--
-- Handles Midnight / WoW Forever (16001) Enum.SendAddonMessageResult codes
-- including AddOnMessageLockdown so locked/throttled sends are never
-- misreported as packet loss.

local Probe = {}
ns.probe = Probe

local PROBE_PREFIX = "IPStatsPing"

local state = {
    status = "idle", -- idle | ok | lockdown | throttled | unavailable | disabled
    sent = 0,
    received = 0,
    lost = 0,
    lossPct = 0,
    lastRttMs = nil,
    avgRttMs = nil,
    jitterMs = 0,
    prevRttMs = nil,
}

local seq = 0
local pending = {}
local window = nil
local probeTicker = nil
local prefixRegistered = false

local function getSelfTarget()
    local name, realm = UnitFullName("player")
    if not name or name == "" then
        return nil
    end
    if realm and realm ~= "" then
        return name .. "-" .. realm
    end
    return name
end

local function isSenderSelf(sender)
    if not sender or sender == "" then
        return false
    end
    local playerName = UnitName("player")
    if not playerName then
        return false
    end
    local shortSender = sender:match("^([^%-]+)") or sender
    return shortSender == playerName
end

local function recomputeLoss()
    if not window or window.count == 0 then
        state.lossPct = 0
        return
    end
    local lostInWindow = 0
    for i = 1, window.count do
        if window:Get(i) == false then
            lostInWindow = lostInWindow + 1
        end
    end
    state.lossPct = (lostInWindow / window.count) * 100
end

local function classifySendResult(result)
    if result == true then
        return "ok"
    end
    if Enum and Enum.SendAddonMessageResult then
        local R = Enum.SendAddonMessageResult
        if result == R.Success then
            return "ok"
        elseif R.AddOnMessageLockdown and result == R.AddOnMessageLockdown then
            return "lockdown"
        elseif (R.ThrottleLimitExceeded and result == R.ThrottleLimitExceeded)
            or (R.ChannelThrottle and result == R.ChannelThrottle)
        then
            return "throttled"
        else
            return "unavailable"
        end
    end
    return "unavailable"
end

local function clearPending()
    for id, entry in pairs(pending) do
        if entry.timer then
            entry.timer:Cancel()
        end
        pending[id] = nil
    end
end

local function sendOneProbe()
    if not ns.db or not ns.db.enabled or not ns.db.probe.enabled then
        state.status = "disabled"
        return
    end
    if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then
        state.status = "unavailable"
        return
    end

    if not prefixRegistered and C_ChatInfo.RegisterAddonMessagePrefix then
        prefixRegistered = C_ChatInfo.RegisterAddonMessagePrefix(PROBE_PREFIX) and true or false
    end

    local target = getSelfTarget()
    if not target then
        return
    end

    seq = seq + 1
    local currentSeq = seq
    local okCall, sendResult = pcall(
        C_ChatInfo.SendAddonMessage,
        PROBE_PREFIX,
        tostring(currentSeq),
        "WHISPER",
        target
    )

    if not okCall then
        state.status = "unavailable"
        return
    end

    local classified = classifySendResult(sendResult)
    if classified ~= "ok" then
        -- Never count API lockdown or throttle rejection as network packet loss.
        state.status = classified
        return
    end

    state.status = "ok"
    state.sent = state.sent + 1

    local timeoutSec = ns.db.probe.timeout or 4.0
    local sentAt = GetTime()
    local timer = C_Timer.NewTimer(timeoutSec, function()
        if pending[currentSeq] then
            pending[currentSeq] = nil
            state.lost = state.lost + 1
            window:Push(false)
            recomputeLoss()
            ns.FireCallback("PROBE_TIMEOUT", currentSeq, state.lossPct)
        end
    end)

    pending[currentSeq] = {
        sentAt = sentAt,
        timer = timer,
    }
end

ns.RegisterWoWEvent("CHAT_MSG_ADDON", function(_, prefix, message, _, sender)
    if prefix ~= PROBE_PREFIX then
        return
    end
    if not isSenderSelf(sender) then
        return
    end

    local id = tonumber(message)
    if not id then
        return
    end

    local entry = pending[id]
    if not entry then
        return
    end

    pending[id] = nil
    if entry.timer then
        entry.timer:Cancel()
    end

    local rttMs = math.max(0, (GetTime() - entry.sentAt) * 1000)
    state.received = state.received + 1
    state.lastRttMs = rttMs
    if state.avgRttMs == nil then
        state.avgRttMs = rttMs
    else
        state.avgRttMs = state.avgRttMs * 0.75 + rttMs * 0.25
    end

    if state.prevRttMs ~= nil then
        local delta = math.abs(rttMs - state.prevRttMs)
        state.jitterMs = state.jitterMs * 0.7 + delta * 0.3
    end
    state.prevRttMs = rttMs

    window:Push(true)
    recomputeLoss()
    ns.FireCallback("PROBE_RECEIVED", rttMs, state.lossPct)
end)

function Probe.GetState()
    return state
end

function Probe.Reset()
    clearPending()
    state.sent = 0
    state.received = 0
    state.lost = 0
    state.lossPct = 0
    state.lastRttMs = nil
    state.avgRttMs = nil
    state.jitterMs = 0
    state.prevRttMs = nil
    if window then
        window:Clear()
    end
end

function Probe.Stop()
    if probeTicker then
        probeTicker:Cancel()
        probeTicker = nil
    end
    clearPending()
    state.status = "disabled"
end

function Probe.Start()
    Probe.Stop()
    if not ns.db or not ns.db.probe.enabled then
        state.status = "disabled"
        return
    end

    local winSize = ns.db.probe.windowSize or 30
    window = ns.NewRingBuffer(winSize)

    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        prefixRegistered = C_ChatInfo.RegisterAddonMessagePrefix(PROBE_PREFIX) and true or false
    end

    local interval = math.max(1.5, ns.db.probe.interval or 3.0)
    state.status = "idle"
    probeTicker = C_Timer.NewTicker(interval, sendOneProbe)
end

ns.RegisterCallback("PLAYER_READY", function()
    if ns.db and ns.db.probe and ns.db.probe.enabled then
        Probe.Start()
    else
        state.status = "disabled"
    end
end)

ns.RegisterCallback("CONFIG_RESET", function()
    Probe.Reset()
    Probe.Start()
end)
