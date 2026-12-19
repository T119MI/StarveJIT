-- These cases were observed in an unmodified 765779 dedicated server.
-- Keep the file runnable with PUC-Rio Lua 5.1 as well as the two JIT tiers.
local function rejects(f, ...)
  local ok, message = pcall(f, ...)
  assert(not ok and type(message) == "string", tostring(message))
  return message
end

-- Escapes must survive both buffer and byte-at-a-time reader paths.
local cases = {
  {[[\xxx]], "xxx"}, {[[\x41]], "x41"}, {[[\u{41}]], "u{41}"},
  {[[\z A]], "z A"}, {[[\79\126\x4f\x7e]], "O~x4fx7e"},
  {[[\\x41]], [[\x41]]}, {[[\255]], "\255"},
}
for _, c in ipairs(cases) do
  local src = 'return "' .. c[1] .. '"'
  local pos = 0
  local function bytes()
    pos = pos+1
    if pos <= #src then return src:sub(pos,pos) end
  end
  assert(assert(loadstring(src))() == c[2])
  assert(assert(load(bytes))() == c[2])
end

local invalid = {
  [[return "\256"]], "const x=1", "for i=1,2 do continue end",
  "return x?.y", "return x ?? 2", "return 1 << 3", "return 4 >> 1",
  "return 2 ~>> 1", "return 1 & 2", "return 1 | 2", "return 1 ~ 2",
  "return ~2", "return !false", "return true && false", "return x != y",
  "return 1 || 2", "goto l ::l::", "::a:: return 1", "return 0b11",
  "return 0x1.fp2", "return 1_000", "local \195\164=1", ";return 2",
  "return 1;;", "#!lua\nreturn 2", "\239\187\191return 3",
}
for _, src in ipairs(invalid) do
  assert(not loadstring(src), src)
end
assert(assert(loadstring("local goto, const, continue=1,2,3;return goto+const+continue"))() == 6)
assert(assert(loadstring("return 1", "chunk", "b", {}))() == 1)
assert(assert(loadstring("return 12\0x"))() == 12)
rejects(load, "return 3")
rejects(loadstring, function() return nil end)
local first = true
local env = assert(load(function()
  if first then first = false return "return type" end
end, "chunk", "t", {type = 321}))
assert(env() == type)
local function named() local visible_local = 3 return visible_local end
assert(string.dump(named, true) == string.dump(named))
assert(string.dump(named, "s"):find("visible_local",1,true))

assert(debug.upvalueid == nil and debug.upvaluejoin == nil)
assert(coroutine.isyieldable == nil and table.move == nil)
for _, fn in ipairs({type, math.random, math.randomseed}) do
  assert(debug.getinfo(fn, "u").nups == 0)
  assert(select("#", debug.getupvalue(fn, 1)) == 0)
end
assert(debug.getinfo(pairs, "u").nups == 1)
assert(debug.getinfo(ipairs, "u").nups == 1)
assert(debug.getinfo(newproxy, "u").nups == 1)
local info = debug.getinfo(named, "u")
assert(info.nups == 0 and info.nparams == nil and info.isvararg == nil)
rejects(debug.getlocal, named, 1)
rejects(collectgarbage, "isrunning")
for _, fn in ipairs({math.abs, table.foreach, table.foreachi, string.len}) do
  rejects(coroutine.create, fn)
  rejects(coroutine.wrap, fn)
end
assert(rejects(assert, false, nil):find("assertion failed!", 1, true))
assert(rejects(assert, false, {}, "tail"):find("string expected, got table", 1, true))
assert(rejects(assert, false, true):find("string expected, got boolean", 1, true))
assert(rejects(assert, false, 23, 32):find("23", 1, true))
local function argc(...) return select("#", ...) end
for i = 1, 300 do
  local ok, n = xpcall(argc, tostring, 1, 2, 3)
  assert(ok and n == 0)
end
local ok, n = xpcall(named, false)
assert(ok and n == 3)
ok, n = xpcall(function() error("bad") end, 7)
assert(not ok and n == "error in error handling")

local function bounded(start, limit, step)
  local n = 0
  for i = start, limit, step do
    n = n + 1
    if n == 4 then break end
  end
  return n
end
for i = 1, 1200 do
  assert(bounded(1, 2, 1) == 2 and bounded(2, 1, -1) == 2)
  assert(bounded(1, 2, 0) == 0 and bounded(2, 1, 0) == 4)
  assert(bounded(2, 2, 0) == 4 and bounded(1, 2, -0.0) == 0)
end

if not debug.gethook() then
  local events = {}
  local function tail() return named() end
  debug.sethook(function(ev) events[#events+1] = ev end, "cr")
  local v = tail()
  debug.sethook()
  assert(v == 3)
  assert(table.concat(events,",") == "return,call,call,return,tail return,call")
end

assert(tonumber("12\0x") == 12 and "1\0x" + 10 == 11)
assert(tonumber("0b11") == nil)
assert(tonumber("0xff", 16) == 255)
assert(tonumber("-1", 16) == 2^64 or tonumber("-1", 16) == 2^32-1)
assert(not string.match("a","%g") and not string.match(" ","%G"))
assert(string.match("g","%g") == "g" and string.match("G","%G") == "G")
assert(string.rep("ab",3,false) == "ababab")
for _, fmt in ipairs({"%a", "%A", "%F", "%p", "%------d", "%103s"}) do
  rejects(string.format, fmt, 2)
end

local function fmt(s, c)
  return string.format("%s",s), string.format("a%cb", c), string.format("%q",s)
end
local function convert(start, count, char)
  return string.sub("abc", start), string.rep("A",count,"-"), string.char(char)
end
for i = 1, 1200 do
  local special = i%11 == 0
  local text = special and "a\0b" or "abc"
  local s, c, q = fmt(text, special and 0 or 65)
  assert(s == (special and "a" or "abc") and c == (special and "ab" or "aAb"))
  assert(q == (special and [["a\000b"]] or [["abc"]]))
  local offset = special and 4294967296 or 0
  local sub, rep, ch = convert(1+offset, 2+offset, 65+offset)
  assert(sub == (special and "" or "abc") and rep == "AA" and ch == "A")
end
assert(string.sub("abc",2147483648) == "" and string.sub("abc",1,2147483648) == "abc")
assert(string.sub("abc",-4294967297) == "abc")
assert(select("#", string.byte("abc",4294967297)) == 0)
assert(string.format("%q","\1\r\127\n") == '"\1\\r\127\\\n"')
assert(string.format("%5s","a\0b") == "    a")
local long = ("a"):rep(99).."\0b"
assert(string.format("%s",long) == long and string.format("%.4s",long) == "aaaa")
print("DST_LUA51_SURFACE_OK")
