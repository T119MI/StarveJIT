-- Run on a disposable, unpaused, player-free Master.
local world = TheWorld
local function entity()
    local o = CreateEntity()
    o.entity:AddTransform()
    o.persists = false
    o.entity:SetCanSleep(false)
    return o
end

-- The second argument becomes observable only after the trace is warm.
do
    local o = entity()
    local e = o.entity
    e:AddTag("parity_z")
    local function any()
        for i = 1, 1000 do assert(e:HasAnyTag("parity_a", nil, "parity_z")) end
    end
    local function all()
        for i = 1, 1000 do assert(not e:HasAllTags("parity_a", nil)) end
    end
    local function rejects(fn)
        local ok, msg = pcall(fn)
        assert(not ok and msg:find("expected, got nil", 1, true), "expected a nil tag error")
    end
    e:AddTag("parity_a")
    any()
    e:RemoveTag("parity_a")
    rejects(any)
    all()
    e:AddTag("parity_a")
    rejects(all)
    assert(not pcall(e.HasAnyTag, e, {"parity_a"}))
    assert(not pcall(e.HasAllTags, e, {"parity_a"}))
    o:Remove()
end

local pending = {}
local function networked(make, value, flush, mutation, reset)
    local o = entity()
    o.entity:AddNetwork()
    local a = net_byte(o.GUID, "parity.a", "parity_a")
    local z = make(o.GUID, "parity.z", "parity_z")
    o._a, o._z = a, z
    local order = ""
    local function last() order = order.."z" end
    if mutation == nil then o:ListenForEvent("parity_z", last) end
    o:ListenForEvent("parity_a", function()
        order = order.."a"
        if mutation == "listen" then
            o:ListenForEvent("parity_z", last)
        elseif mutation == "override" then
            local push = o.PushEvent
            o.PushEvent = function(self, event, ...)
                if event == "parity_z" then last() end
                return push(self, event, ...)
            end
        end
    end)
    if reset then a:set(1) end
    o.entity:SetPristine()
    local function write()
        if mutation then z:set(value) end
        a:set(2)
        if not mutation then z:set(value) end
        if flush then o.entity:FlushLocalDirtyNetVars() end
    end
    if mutation then world:DoTaskInTime(4*FRAMES, write) else write() end
    pending[#pending+1] = function()
        assert(order == "az" and a:value() == 2, "NetVar event order "..order)
        o:Remove()
    end
end
for _, flush in ipairs({false, true}) do
    networked(net_string, "xyz", flush)
    networked(net_bytearray, {2}, flush)
    networked(net_smallbytearray, {2}, flush)
    networked(net_string, "after reset", flush, nil, true)
    networked(net_byte, 1, flush, "listen")
    networked(net_byte, 1, flush, "override")
end

local function body()
    local o, wakes = entity(), 0
    o.OnPhysicsWake = function() wakes = wakes + 1 end
    local p = MakeCharacterPhysics(o, 1, .5)
    p:ClearCollisionMask()
    p:Teleport(-62, 0, -44)
    return function()
        local before = wakes
        p:SetSphere(.45)
        p:SetCapsule(.55, 1)
        p:SetCylinder(.5, 1)
        assert(wakes == before + 3, "lost shape replacement wake")
        o:Remove()
    end
end
local fresh, settled = body(), body()
fresh()

local listeners, methods, burst = 0, 0, {}
local function listen() listeners = listeners + 1 end
local function method() methods = methods + 1 end
for i = 1, 200 do
    local o = CreateEntity()
    o.entity:AddTransform()
    o.persists = false
    o:ListenForEvent("entitywake", listen)
    o.OnEntityWake = method
    o.entity:SetCanSleep(false)
    burst[i] = o
end
world:DoTaskInTime(FRAMES, function()
    assert(listeners == #burst and methods == #burst, "wake callbacks before removal")
    for _, o in ipairs(burst) do o:Remove() end
end)

local function find_ground()
    for x = -100, 100, 4 do
        for z = -100, 100, 4 do
            local clear = true
            for i = 0, 5 do
                for j = 0, 10, 5 do
                    if not world.Map:IsPassableAtPoint(x+i, 0, z+j) then clear = false end
                end
                if not clear then break end
            end
            if clear and #TheSim:FindEntities(x+2.5, 0, z+5, 10, nil, nil,
                    {"blocker", "moonglass_piece"}) == 0 then return x, z end
        end
    end
    error("No clear ground for contact checks")
end
local x, z = find_ground()

-- The same sparse item slots can give the worm a different meal if table
-- growth changes. Ask the real brain for its action without pathfinding.
do
    local function choose_food(node, worm)
        if node.getactionfn then
            local action = node.getactionfn(worm)
            if action and action.action == ACTIONS.EAT then return action end
        end
        for _, child in ipairs(node.children or {}) do
            local action = choose_food(child, worm)
            if action then return action end
        end
    end
    local function meal(sparse)
        local worm = SpawnPrefab("worm")
        worm.entity:SetCanSleep(false)
        worm.Transform:SetPosition(x, 0, z)
        worm.sg:GoToState("idle")
        local inv = worm.components.inventory
        local food = {rocks=SpawnPrefab("rocks"), berries=SpawnPrefab("berries"), carrot=SpawnPrefab("carrot")}
        inv:GiveItem(food.rocks, 1)
        if sparse then
            inv:GiveItem(food.berries, 4)
            inv:GiveItem(food.carrot, 3)
        else
            inv:GiveItem(food.carrot, 2)
            inv:GiveItem(food.berries, 3)
        end
        assert(inv:GetItemInSlot(1) == food.rocks and inv:GetItemInSlot(sparse and 3 or 2) == food.carrot
            and inv:GetItemInSlot(sparse and 4 or 3) == food.berries, "wrong worm inventory")
        local action = assert(choose_food(worm.brain.bt.root, worm), "worm did not select food")
        assert(action.target == food.carrot, "wrong worm meal: "..tostring(action.target and action.target.prefab))
        assert(action:Do(), "worm could not eat")
        assert(not food.carrot:IsValid() and food.berries:IsValid(), "worm ate the wrong item")
        inv:RemoveItem(food.berries, true):Remove()
        inv:RemoveItem(food.rocks, true):Remove()
        worm:Remove()
    end
    meal(false) -- Dense control
    for i = 1, 5 do meal(true) end
    print("[PARITY] worm meals passed")
end

local dial = SpawnPrefab("moondial")
dial.Transform:SetPosition(x, 0, z)

local function moonstorm()
    -- The closest stable-order stack is full. Linux GCC std::sort picks 9 on 17
    -- equal items; Win64 MSVC std::sort 3-way partitions 33 two-tier items to 16.
    local win = package.config:sub(1, 1) == "\\"
    local count = win and 33 or 17
    local full_idx = win and 2 or 1
    local pick_idx = win and 16 or 9
    local stacks = {}
    for i = 1, count do
        stacks[i] = SpawnPrefab("moonglass")
        local dx = (win and (i % 2 == 1)) and 2 or 1
        stacks[i].Transform:SetPosition(x + dx, 0, z)
    end
    local full = stacks[full_idx].components.stackable
    full:SetStackSize(full.maxsize)
    local function glass() return TheSim:FindEntities(x, 0, z, 5, {"moonglass_piece"}) end
    assert(glass()[1] == stacks[pick_idx], "equal-distance query order")
    for _, active in ipairs({true, false}) do
        world:PushEvent("ms_stormchanged", {stormtype=STORM_TYPES.MOONSTORM, setting=active})
    end
    assert(#glass() == count and stacks[pick_idx].components.stackable:StackSize() == 2, "moonstorm drops")
    for _, o in ipairs(stacks) do o:Remove() end
    dial:Remove()
end

local function lane(offset, mask, late)
    local barrier, pawn = entity(), entity()
    MakeObstaclePhysics(barrier, .75, 2)
    barrier.Physics:Teleport(x+3, 0, z+offset)
    MakeCharacterPhysics(pawn, 1, .5)
    pawn.Physics:SetCollisionMask(mask)
    pawn.Physics:Teleport(x, 0, z+offset)
    local calls, ticks, last = 0, 0
    local function attach()
        pawn.Physics:SetCollisionCallback(function(_, target)
            if target == barrier then
                calls = calls + 1
                if last ~= GetTick() then last, ticks = GetTick(), ticks + 1 end
            end
        end)
    end
    if late then world:DoTaskInTime(13*FRAMES, attach) else attach() end
    pawn.Physics:SetMotorVel(6, 0, 0)
    return function()
        local dx = pawn.Transform:GetWorldPosition() - x
        pawn:Remove()
        barrier:Remove()
        -- Stock normally sends four callbacks per sustained contact tick.
        -- The first and last partial ticks depend on the substep phase.
        if mask == COLLISION.ITEMS then
            assert(calls == 0 and dx > 3, "masked contact or blocked control")
        else
            assert(dx > 0 and dx < 3, "obstacle did not stop pawn")
            assert(ticks >= (late and 6 or 10) and math.abs(calls - 4*ticks) <= 5,
                   "contact calls/ticks "..calls.."/"..ticks)
        end
        return calls, ticks, dx
    end
end

-- Repeat sustained contacts and keep the late callback and masked control
-- on every round. Compare the movement and callback cadence independently.
local function contacts(round)
    local early = lane(0, COLLISION.OBSTACLES, false)
    local late = lane(5, COLLISION.OBSTACLES, true)
    local masked = lane(10, COLLISION.ITEMS, false)
    local start = GetTick()
    world:DoTaskInTime(20*FRAMES, function()
        local calls, ticks, dx = early()
        local delayed = late()
        local control, _, clear = masked()
        print(string.format("[PARITY] contact %d elapsed=%d calls=%d ticks=%d dx=%.4f late=%d masked=%d clear=%.4f",
            round, GetTick()-start, calls, ticks, dx, delayed, control, clear))
        if round < 10 then
            world:DoTaskInTime(3*FRAMES, function() contacts(round+1) end)
        else
            print("[PARITY] entities passed")
        end
    end)
end

world:DoTaskInTime(.6, function()
    for _, check in ipairs(pending) do check() end
    settled()
    moonstorm()
    assert(listeners == #burst and methods == #burst, "duplicate wakes")
    world:DoTaskInTime(4*FRAMES, function() contacts(1) end)
end)
