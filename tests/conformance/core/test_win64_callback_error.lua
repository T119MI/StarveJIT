-- A nested C callback must deliver its original error exactly once to
-- the protected caller. After unwinding, later C and Lua calls must work.
local marker = {}
local function fail(depth)
    if depth == 0 then error(marker, 0) end
    return string.gsub("x", "x", function() return fail(depth - 1) end)
end

local function exercise()
    for i = 1, 96 do
        local depth = i % 6 + 1
        local ok, err = pcall(fail, depth)
        assert(not ok and err == marker)
        local handled = 0
        local failed, result = xpcall(function() fail(depth) end, function(reason)
            handled = handled + 1
            assert(reason == marker)
            return "recovered"
        end)
        assert(not failed and result == "recovered" and handled == 1)
        assert((string.gsub("xyz", "y", function() return "Y" end)) == "xYz")
    end
end

exercise()
local co = coroutine.create(exercise)
local ok, err = coroutine.resume(co)
assert(ok, err)
assert(coroutine.status(co) == "dead")
print("CONFORMANCE_WIN64_CALLBACK_ERROR_OK")
