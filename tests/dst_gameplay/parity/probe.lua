-- Run once in each disposable Master after world initialization.
-- The same closures run forward and backward to expose order dependence.
local cases = {
    {"tag_string", function() return TheWorld.entity:HasAnyTag("CLASSIFIED") end},
    {"tag_array", function() return TheWorld.entity:HasAnyTag({"CLASSIFIED"}) end},
    {"tag_empty", function() return TheWorld.entity:HasAllTags({}) end},
    {"tag_metatable", function()
        return TheWorld.entity:HasAnyTag(setmetatable({"CLASSIFIED"}, {}))
    end},
    {"dense", function() return #{"a", "b", "c"} end},
    {"sparse", function()
        local t, keys = {}, {}
        t[1] = 1
        t[4] = 4
        t[3] = 3
        for key in pairs(t) do keys[#keys + 1] = key end
        return table.concat(keys, ","), #t
    end},
    {"quote", function() return string.format("%q", "a\000b") end},
    {"none", function() end},
    {"one_nil", function() return nil end},
}

local function encode(value)
    local kind = type(value)
    if kind == "string" then
        return "s:" .. value:gsub("[%%|%c\128-\255]", function(c)
            return string.format("%%%02X", string.byte(c))
        end)
    end
    if kind == "number" then
        if value == 0 then return 1 / value < 0 and "-0" or "0" end
        return string.format("%.17g", value)
    end
    assert(kind == "boolean" or kind == "nil", "expected scalar probe result")
    return tostring(value)
end

local function emit(name, ok, ...)
    local fields = {"SJPARITY", name, ok and "ok" or "error"}
    for i = 1, select("#", ...) do
        fields[#fields + 1] = encode((select(i, ...)))
    end
    print(table.concat(fields, "|"))
end

print("SJPARITY|begin")
for i = 1, #cases do emit(cases[i][1], pcall(cases[i][2])) end
for i = #cases, 1, -1 do emit(cases[i][1], pcall(cases[i][2])) end
print("SJPARITY|end")
