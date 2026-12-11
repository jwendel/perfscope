local addonName, ns = ...

-- Packet-loss & network-health estimator for WoW Forever (Interface 16001).
--
-- WoW's sandboxed Lua API does not expose raw socket packet loss, and modern
-- WoW servers drop player-to-self WHISPER addon messages. This module uses:
--   1. Native 5th return value of GetNetStats(), if ever provided by the client.
--   2. A rolling 60-second passive network anomaly estimator based on:
--        - Active zero-bandwidth socket stalls (bwIn == 0 & bwOut == 0)
--        - Severe world latency jumps / spikes relative to rolling baseline
--        - Sharp world-vs-home latency divergence spikes

local Probe = {}
ns.probe = Probe

local state = {
    source = "passive", -- native | passive
    health = "Good",    -- Good | Fair | Degraded | Unstable
    lossPct = 0,        -- 0..100 (native % if available, else passive anomaly %)
    windowSamples = 0,
    anomalyTicks = 0,
    stallTicks = 0,
    spikeTicks = 0,
    divergenceTicks = 0,
    totalAnomalies = 0,
}

local window = ns.NewRingBuffer(60)

local function recomputePassive()
    local n = window.count
    state.windowSamples = n
    if n == 0 then
        state.lossPct = 0
        state.anomalyTicks = 0
        state.health = "Good"
        return
    end

    local bad = 0
    for i = 1, n do
        if window:Get(i) == true then
            bad = bad + 1
        end
    end
    state.anomalyTicks = bad
    state.lossPct = (bad / n) * 100

    if state.lossPct < 1.0 then
        state.health = "Good"
    elseif state.lossPct < 5.0 then
        state.health = "Fair"
    elseif state.lossPct < 15.0 then
        state.health = "Degraded"
    else
        state.health = "Unstable"
    end
end

function Probe.EvaluateTick(cur, stalledThisTick, spikedThisTick)
    -- Priority 1: Native packet loss if GetNetStats() returns a 5th numeric value.
    if cur.netExtraReturns and type(cur.netExtraReturns[1]) == "number" then
        local raw = cur.netExtraReturns[1]
        state.source = "native"
        state.lossPct = raw <= 1.0 and (raw * 100) or raw
        if state.lossPct < 0.5 then
            state.health = "Good"
        elseif state.lossPct < 3.0 then
            state.health = "Fair"
        elseif state.lossPct < 10.0 then
            state.health = "Degraded"
        else
            state.health = "Unstable"
        end
        return state
    end

    -- Priority 2: Passive network instability estimator over rolling 60s window.
    state.source = "passive"

    local severeDivergence = false
    if cur.worldPing > 0 and cur.homePing > 0 then
        local diff = cur.worldPing - cur.homePing
        if diff >= 120 and cur.worldPing >= 180 then
            severeDivergence = true
        end
    end

    local severeSpike = false
    if spikedThisTick and cur.worldBaseline and cur.worldPing >= math.max(150, cur.worldBaseline * 2.2) then
        severeSpike = true
    end

    local isAnomaly = false
    if stalledThisTick then
        state.stallTicks = state.stallTicks + 1
        isAnomaly = true
    end
    if severeSpike then
        state.spikeTicks = state.spikeTicks + 1
        isAnomaly = true
    end
    if severeDivergence then
        state.divergenceTicks = state.divergenceTicks + 1
        isAnomaly = true
    end

    if isAnomaly then
        state.totalAnomalies = state.totalAnomalies + 1
    end

    window:Push(isAnomaly)
    recomputePassive()
    return state
end

function Probe.GetState()
    return state
end

function Probe.Reset()
    window:Clear()
    state.windowSamples = 0
    state.anomalyTicks = 0
    state.stallTicks = 0
    state.spikeTicks = 0
    state.divergenceTicks = 0
    state.totalAnomalies = 0
    state.lossPct = 0
    state.health = "Good"
end

ns.RegisterCallback("CONFIG_RESET", function()
    local winSize = (ns.db and ns.db.probe and ns.db.probe.windowSize) or 60
    window = ns.NewRingBuffer(winSize)
    Probe.Reset()
end)
