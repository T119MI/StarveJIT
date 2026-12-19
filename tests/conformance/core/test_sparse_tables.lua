-- Lua 5.1 leaves # with holes unspecified. DST 765779 observes a particular
-- boundary and node order, including through Container:FindItem.
local function order(t)
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = k end
  return table.concat(keys, ",")
end

local function append(t)
  t[#t + 1] = 4
  local after = #t
  t[#t + 1] = 9
  return after
end
local function insert(t)
  table.insert(t, 4)
  local after = #t
  table.insert(t, 9)
  return after
end
for _, f in ipairs({append, insert}) do
  for i = 1, 1200 do
    local t = {1, 2, 3, nil, nil, 6, nil, nil}
    assert(f(t) == 6 and t[5] == nil and t[7] == 9 and #t == 7)
  end
end

-- A write between computing the index and storing at it may change
-- the *prefix* of the previous search too.
for i = 1, 1200 do
  local t = {1, 2, 3, 4, 5, nil, nil, nil}
  local k = #t + 1
  t[4] = nil
  t[k] = i
  assert(#t == 3)
end

local function record(i)
  local t = {}
  t.alpha = i
  t.beta = i + 1
  t.gamma = i + 2
  t.delta = i + 3
  t.epsilon = i + 4
  return t
end
for i = 1, 300 do
  local r = record(i)
  assert(order(r) == "beta,epsilon,delta,gamma,alpha")
  assert(next(r) == "beta" and next(r, "beta") == "epsilon")
  local t = {a = 1}
  t[1] = 2
  assert(order(t) == "1,a")
  local u = {}
  u[12] = 12
  u[2] = 2
  u[3] = nil
  assert(order(u) == "2,12")
end

-- The same allocation site can omit a field after the trace gets hot.
-- The record literal also has a different initial hash size from {}.
local function optional(i)
  local t = {}
  t.alpha = i
  t.beta = "b"
  if i % 9 ~= 0 then t.gamma = i end
  t.delta = false
  t.epsilon = 2
  return t
end
for i = 1, 300 do
  local t = optional(i)
  if i % 9 == 0 then
    assert(order(t) == "epsilon,beta,alpha,delta" and not pcall(next, t, "gamma"))
    t[12] = i
    t[2] = i
    assert(order(t) == "beta,2,12,epsilon,delta,alpha")
  else
    assert(order(t) == "beta,epsilon,delta,gamma,alpha")
  end
  local r = {s145=i, s258=i, s371=i, s484=i, s56=i, s169=i, s282=i, s395=i, s508=i}
  assert(order(r) == "s371,s169,s508,s282,s258,s395,s145,s484,s56")
end

-- A full collection retires a displaced key even if the string lives on.
-- next() can still find its position. Reinsertion uses the free-node scan.
local function colliding(i)
  local t = {}
  t.b = i
  t.f = i
  t.d = i
  return t
end
for i = 1, 180 do
  local t = colliding(i)
  assert(order(t) == "d,f,b")
  if i % 18 == 0 then
    t.f = nil
    collectgarbage("collect")
    assert(next(t, "f") == "b")
    t.f = i
    assert(order(t) == "f,d,b")
  elseif i % 19 == 0 then
    local keys = {}
    for k in pairs(t) do
      keys[#keys + 1] = k
      t[k] = nil
      if #keys == 1 then collectgarbage("collect") end
    end
    assert(table.concat(keys, ",") == "d,f,b" and next(t) == nil)
  end
end

-- Fold both length and traversal for each of 5040 insertions, deletions
-- and restorations. Expected checksums were measured on stock DST 765779.
local keys = {1,2,3,4,5,6,7,8,0,"n"}
local function fold(sum, t)
  local seq = 0
  for _, v in pairs(t) do seq = seq * 11 + v end
  return (sum * 131 + #t * 32768 + seq) % 2147483629
end
local create, drop, restore = 0, 0, 0
for a = 1, #keys do
  for b = 1, #keys do if a ~= b then
    for c = 1, #keys do if c ~= a and c ~= b then
      for d = 1, #keys do if d ~= a and d ~= b and d ~= c then
        local t = {}
        t[keys[a]] = a
        t[keys[b]] = b
        t[keys[c]] = c
        t[keys[d]] = d
        create = fold(create, t)
        t[keys[b]] = nil
        drop = fold(drop, t)
        t[keys[b]] = b
        restore = fold(restore, t)
      end end
    end end
  end end
end
assert(create == 1589641344 and drop == 1073785650 and restore == create)
print("SPARSE_TABLES_OK")
