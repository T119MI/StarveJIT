-- Run first on Caves, then on Master in a disposable two-shard world.
-- The Master changes seasons. The observer prints real world state changes.
local world = TheWorld
local sequence = { "autumn", "winter", "spring", "summer", "autumn", "winter" }
local role = world.ismastershard and "Master" or "Caves"
local function report(label)
    print(string.format("[SEASON] %s %s tick=%d season=%s remaining=%s",
        role, label, GetTick(), tostring(world.state.season), tostring(world.state.remainingdaysinseason)))
end

if world.ismastershard then
    assert(next(Shard_GetConnectedShards()), "connect Caves before starting")
    local i = 0
    local function advance()
        i = i + 1
        if i > #sequence then
            report("done")
            return
        end
        world:PushEvent("ms_setseason", sequence[i])
        world:DoTaskInTime(1, function() report("step" .. i) end)
        world:DoTaskInTime(2, advance)
    end
    advance()
else
    report("initial")
    local function onseason(_, season)
        print(string.format("[SEASON] Caves observed tick=%d season=%s", GetTick(), season))
    end
    world:WatchWorldState("season", onseason)
    world:DoTaskInTime(20, function()
        world:StopWatchingWorldState("season", onseason)
        report("done")
    end)
end
