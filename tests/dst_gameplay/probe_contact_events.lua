-- Compare sustained contacts in disposable, running DST test worlds.
-- Use the same save, position and settings on each server. Choose two clear
-- lanes of level ground. Output is observational: time stepping can vary.
return function(x, z, trials)
    assert(TheWorld.ismastersim and type(x) == "number" and type(z) == "number")
    trials = trials or 10
    assert(trials > 0 and trials == math.floor(trials))
    for _, offset in ipairs({0, 5}) do
        for i = 0, 5 do
            assert(TheWorld.Map:IsPassableAtPoint(x + i, 0, z + offset), "lane not passable")
        end
    end

    local round = 0
    local function run()
        round = round + 1
        local entities = {}
        local function entity()
            local inst = CreateEntity()
            entities[#entities + 1] = inst
            inst.entity:AddTransform()
            inst.entity:SetCanSleep(false)
            inst.persists = false
            return inst
        end

        local function lane(at_z, mask)
            local obstacle = entity()
            MakeObstaclePhysics(obstacle, 0.75, 2)
            obstacle.Physics:Teleport(x + 3, 0, at_z)
            local body = entity()
            MakeCharacterPhysics(body, 1, 0.5)
            body.Physics:SetCollisionMask(mask)
            body.Physics:Teleport(x, 0, at_z)
            local info = { body = body, calls = 0, ticks = 0 }
            body.Physics:SetCollisionCallback(function(_, other)
                if other == obstacle then
                    info.calls = info.calls + 1
                    local tick = GetTick()
                    if tick ~= info.last_tick then
                        info.ticks = info.ticks + 1
                        info.last_tick = tick
                    end
                end
            end)
            body.Physics:SetMotorVel(6, 0, 0)
            return info
        end

        local start = GetTick()
        local hit = lane(z, COLLISION.OBSTACLES)
        local clear = lane(z + 5, COLLISION.ITEMS)
        TheWorld:DoTaskInTime(20 * FRAMES, function()
            local function displacement(info)
                return info.body.Transform:GetWorldPosition() - x
            end
            local dx, control = displacement(hit), displacement(clear)
            print(string.format("[CONTACT] trial=%d elapsed=%d calls=%d ticks=%d dx=%.6f control_calls=%d control_dx=%.6f",
                round, GetTick() - start, hit.calls, hit.ticks, dx, clear.calls, control))
            for _, inst in ipairs(entities) do
                inst:Remove()
            end
            assert(dx > 0 and dx < 3 and hit.calls > 0, "contact lane did not stop")
            assert(control > 3 and clear.calls == 0, "masked control hit an obstacle")
            if round < trials then
                TheWorld:DoTaskInTime(3 * FRAMES, run)
            else
                print("[CONTACT] done")
            end
        end)
    end
    run()
end
