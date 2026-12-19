-- Apply only to this disposable benchmark's original entities. Keep normal
-- targeting and power consumption. An inactive tower still fails the audit.
local function extend_idle_timer(tower)
    if tower:IsActiveMode() then
        -- Match the power duration used by spawn1504.lua. The game resets
        -- active_time whenever it acquires a target, then resumes it on loss.
        tower.components.timer:SetTimeLeft("active_time", 600)
    end
end

for _, inst in ipairs(spawned) do
    if inst.prefab == "butterfly" then
        -- The world's butterfly spawner retires sleeping butterflies.
        inst.entity:SetCanSleep(false)
    elseif inst.prefab == "winona_catapult" then
        extend_idle_timer(inst)
        inst:ListenForEvent("droppedtarget", extend_idle_timer)
    end
end
