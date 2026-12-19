-- Run in the dedicated server console, once in stock DST and once with StarveJIT.
-- Unary minus in Lua source is separate from a leading '-' inside a string.
local function number(n)
    if n == nil then return "nil" end
    return string.format("%.0f", n)
end
local function row(s)
    local f = loadstring("return " .. s)
    local ok, value = pcall(function() return s + 0 end)
    local hot
    for i = 1, 1024 do hot = tonumber(s) end
    print(table.concat({
        "[SJ-NUM]", s, number(tonumber(s)), number(hot),
        number(tonumber(s, 16)), ok and number(value) or "error",
        f and number(f()) or "error"
    }, " "))
end
print("[SJ-NUM] input default hot base16 arithmetic source")
for _, s in ipairs({
    "0x7fffffff", "0x80000000", "0xffffffff", "0x100000000",
    "0x100000001", "0xffffffffffff", "-0x1", "-0x81", "-0x100000000",
    "0x1p0", "0x1.fp3"
}) do row(s) end
local values = { "0", "1", "a", "7ffffffe", "7fffffff", "80000000", "80000001",
    "fffffffe", "ffffffff", "100000000", "100000001", "10000000000000000",
    "abcABC", "7FFFFFFFf", "FFFFFFFFFFFFFFFF", string.rep("f", 415) }
local index = 0
for _, digits in ipairs(values) do
    for _, sign in ipairs({"", "-", "+"}) do
        for _, prefix in ipairs({"0x", "0X", "0x00000000", "0X00000000"}) do
            for _, space in ipairs({"", " "}) do
                local s = space .. sign .. prefix .. digits .. space
                local v = tonumber(s)
                local a = tonumber(s, 16)
                local ar = s + 0
                local asource = loadstring("return " .. s)
                index = index + 1
                print("[HXGRID] " .. index .. " " .. number(v) .. " " .. number(a) .. " " .. number(ar) .. " " .. (asource and number(asource()) or "error"))
            end
        end
    end
end
print("[HXGRID] ALL_DONE " .. index)
