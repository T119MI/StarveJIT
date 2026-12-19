-- Only loaded into the runner's disposable offline cluster.
local world = TheWorld
local shard = world.shard.components
local clock, saves = 0, 0
local first, test_chest
local base = world.ismastershard and 4 or 12

-- Distinct shard payloads expose a stale save even when the chest count matches.
local function payload(inst, n)
    local box = inst.components.container
    local twigs, axe, rocks = box:GetItemInSlot(1), box:GetItemInSlot(5), box:GetItemInSlot(9)
    if twigs and twigs.prefab == "twigs" and twigs.components.stackable:StackSize() == base + n
        and axe and axe.prefab == "axe" and axe.components.finiteuses:GetUses() == 40 - base - n
        and rocks and rocks.prefab == "rocks" and rocks.components.stackable:StackSize() == 21 - n
        and box:GetItemInSlot(2) == nil then
        local x, _, z = inst.Transform:GetWorldPosition()
        return string.format("%d,%d", x, z)
    end
end

local function update_inventory(n)
    local box = test_chest.components.container
    box:GetItemInSlot(1).components.stackable:SetStackSize(base + n)
    box:GetItemInSlot(5).components.finiteuses:SetUses(40 - base - n)
    box:GetItemInSlot(9).components.stackable:SetStackSize(21 - n)
    assert(payload(test_chest, n), "chest content before save")
    print("[PARITY] prepared "..n)
end

world:ListenForEvent("secondary_clockupdate", function() clock = clock + 1 end)
world:ListenForEvent("secondary_autosaverupdate", function() saves = saves + 1 end)

local function chest(create)
    local function count()
        local n = 0
        for _, v in pairs(Ents) do
            if v.prefab == "treasurechest" then n = n + 1 end
        end
        return n
    end
    first = TheNet:GetCurrentSnapshot()
    clock, saves = 0, 0
    local n = count()
    if create then
        for x = -120, 120, 4 do
            for z = -120, 120, 4 do
                if world.Map:IsPassableAtPoint(x, 0, z) and #TheSim:FindEntities(x, 0, z, 2) == 0 then
                    local inst = SpawnPrefab("treasurechest")
                    inst.Transform:SetPosition(x, 0, z)
                    assert(inst.persists and count() == n + 1)
                    test_chest = inst
                    local box = inst.components.container
                    for _, pair in ipairs({{1, "twigs"}, {5, "axe"}, {9, "rocks"}}) do
                        box:GiveItem(SpawnPrefab(pair[2]), pair[1])
                    end
                    print("[PARITY] chests "..(n + 1))
                    return
                end
            end
        end
        error("No passable chest position")
    end
    local position
    for _, v in pairs(Ents) do
        if v.prefab == "treasurechest" then
            local found = payload(v, 3)
            if found then
                assert(not position, "duplicate saved inventory")
                position = found
            end
        end
    end
    assert(position, "stock reload lost final shard inventory")
    print("[PARITY] chests "..n)
    print("[PARITY] inventory "..position)
end

local function step(n)
    assert(world.ismastershard and next(Shard_GetConnectedShards()))
    local on = n % 2 == 1
    world:PushEvent("ms_setphase", ({"night", "dusk", "day"})[n])
    world:PushEvent("master_shardbossdefeated", {bossprefab="daywalker", shardid="2"})
    if n == 1 then world:PushEvent("master_wagbossinfoupdate", {isdefeated=true}) end
    if n == 2 then world:PushEvent("master_charlieinfoupdate", {isdefeated=true}) end
    world:PushEvent("master_shardmermkingexists", {exists=on, shardid="1"})
    for _, item in ipairs({"trident", "crown", "pauldron"}) do
        world:PushEvent("master_shardmermking"..item, {pickedup=on, shardid="1"})
    end
    world:PushEvent("ms_save")
end

local function check(n)
    world:DoTaskInTime(1, function()
        local on = n % 2 == 1
        local k = shard.shard_mermkingwatcher
        assert(next(Shard_GetConnectedShards()) and TheNet:GetCurrentSnapshot() == first + n,
               "shard snapshot")
        if not world.ismastershard then
            assert(clock == n and saves == n, "secondary clock/save events")
        end
        assert(shard.shard_daywalkerspawner:GetLocationName() == (on and "forestjunkpile" or "cavejail"))
        assert(shard.shard_wagbossinfo:IsWagbossDefeated())
        assert(shard.shard_charlieinfo:IsCharlieDefeated() == (n >= 2))
        assert(k:HasMermKing() == on and k:HasTrident() == on and k:HasCrown() == on and k:HasPauldron() == on)
        local position = assert(payload(test_chest, n), "chest content after save")
        print("[PARITY] step "..n.." passed")
        if n == 3 then print("[PARITY] inventory "..position) end
    end)
end

-- PR #2. RPC delivery only proves transport. Read the actual world on
-- each shard, including the remaining day count after every transition.
local function season(expected)
    assert(next(Shard_GetConnectedShards()), "no peer for season check")
    if world.ismastershard then world:PushEvent("ms_setseason", expected) end
    world:DoTaskInTime(2, function()
        local state = world.state
        assert(state.season == expected, "expected "..expected..", got "..tostring(state.season))
        assert(type(state.remainingdaysinseason) == "number", "missing remaining days")
        print("[PARITY] season "..expected.." "..state.remainingdaysinseason)
    end)
end

rawset(_G, "ParitySeason", season)
rawset(_G, "ParityChest", chest)
rawset(_G, "ParityStep", step)
rawset(_G, "ParityInventory", update_inventory)
rawset(_G, "ParityCheck", check)
world:DoTaskInTime(3, function()
    assert(next(Shard_GetConnectedShards()))
    print("[PARITY] linked")
end)
