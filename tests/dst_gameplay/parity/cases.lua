-- Offline Master only. This audit creates and retires its own nonpersistent entities.
-- Initial generated maps may differ. Outputs use local labels, never raw GUIDs or clock time.
local legacy, check_retired = ...
local sj = rawget(_G, "starvejit")
local mode = sj == nil and "stock" or (sj.status() and "jit" or "interpreter")
local prefix = "[P768513] "
print(prefix.."MODE="..mode)
local count, recorded = 0, {}
local function one(v)
    local t = type(v)
    if t == "number" then
        -- Keep decimal formatting under test separate from numeric comparisons.
        if v ~= v then return "nan" end
        if v == 0 then return 1/v < 0 and "-0" or "0" end
        if v == math.huge or v == -math.huge then return v > 0 and "+inf" or "-inf" end
        if v == math.floor(v) and math.abs(v) < 1e13 then return tostring(v) end
        local m,e = math.frexp(v)
        local scaled = math.abs(m) * 9007199254740992
        local high = math.floor(scaled / 67108864)
        local low = scaled - high * 67108864
        return (m < 0 and "-" or "") .. high .. ":" .. low .. "p" .. (e-53)
    end
    if t == "nil" or t == "boolean" then return tostring(v) end
    if t == "string" then
        return '"' .. (v:gsub('[%c|"]', function(c) return string.format("%%%02x", c:byte()) end)) .. '"'
    end
    if t == "table" then
        local a = {}
        for i=1,#v do a[i]=one(v[i]) end
        return "["..table.concat(a,",").."]"
    end
    error("unencoded result "..t)
end
local function pack(...)
    local a = {}
    for i=1,select("#",...) do a[i]=one(select(i,...)) end
    return select("#",...).."|"..table.concat(a,"|")
end
local function emit(id, result)
    if recorded[id] then error("duplicate "..id) end
    recorded[id] = true
    count = count + 1
    print(prefix..id.."="..result)
end
local function observe(id, ...)
    emit(id, pack(...))
end
local function section(label, task)
    print("[AUDIT] begin "..label)
    local ok, msg = pcall(task)
    if not ok then
        emit("error/"..label, "UNEXPECTED "..tostring(msg):gsub("[\r\n]"," "):sub(1,320))
    end
end
local function returns(f, ...)
    local function result(ok, ...)
        if ok then return pack(...) end
        return "rejected"
    end
    return result(pcall(f,...))
end
local function entity()
    local e=CreateEntity()
    e.entity:AddTransform()
    e.persists=false
    e.entity:SetCanSleep(false)
    return e
end
local function retire(o)
    if o and o:IsValid() then o:Remove() end
end
local function joined(x,y,z)
    return pack(x,y,z)
end
local late={}
local function after(name,fn) late[#late+1] = {name,fn} end

section("entities", function()
    local o=entity()
    local e=o.entity
    observe("entity/guid", e:GetGUID()==o.GUID, Ents[o.GUID]==o, e:IsValid(),o:IsValid())
    for i,n in ipairs({1,7,14,15,16,17,23,24,31,32,33,63,64,95,128}) do
        local s=string.rep(string.char(96+i),n)
        o:SetPrefabName(s)
        observe("entity/name"..n, e:GetPrefabName(),o.prefab,e:GetGUID()==o.GUID)
    end
    for i,s in ipairs({"a","A","aB","ab","audit_space here","audit_dash-tag","雪","snow.ice","123","hello_world",string.rep("a",17),string.rep("b",64)}) do
        e:AddTag(s)
        e:AddTag(s)
        observe("tags/add"..i,e:HasTag(s),e:HasTag(s:upper()),o:HasTag(s),e:HasTag(s.."x"))
        e:RemoveTag(s)
        observe("tags/remove"..i,e:HasTag(s),o:HasTag(s))
    end
    local a,b,c="audit_alpha","audit_beta","audit_gamma"
    local function check(id)
        observe("tags/any"..id,e:HasAnyTag(a,b,c),e:HasAnyTag(c,a),o:HasAnyTag({b,c}))
        observe("tags/all"..id,e:HasAllTags(a,b,c),e:HasAllTags(a,a),o:HasAllTags({a,b}))
    end
    check(0)
    e:AddTag(a); check(1)
    e:AddTag(b); check(2)
    e:AddTag(c); check(3)
    e:RemoveTag(b); check(4)
    for _,method in ipairs({"HasAllTags","HasAnyTag"}) do
        local f=e[method]
        emit("tags/"..method.."_table",returns(f,e,{a,b}))
        emit("tags/"..method.."_empty",returns(f,e))
        emit("tags/"..method.."_nilafterhit",returns(f,e,a,nil))
        emit("tags/"..method.."_nilaftermiss",returns(f,e,b,nil))
        emit("tags/"..method.."_nilfirst",returns(f,e,nil,a))
    end
    local function match() return e:HasAnyTag(a,nil,c) end
    for i=1,512 do match() end
    emit("tags/hot_match",returns(match))
    e:RemoveTag(a)
    emit("tags/hot_fallback",returns(match))
    local function seen(state)
        observe("entity/"..state,e:IsVisible(),o:IsInLimbo(),e:IsValid(),o:HasTag("INLIMBO"))
    end
    seen("initial")
    e:Hide();seen("hidden")
    e:Show();seen("shown")
    o:RemoveFromScene();seen("removed_from_scene")
    o:ReturnToScene();seen("returned")
    local guid=o.GUID
    o:Remove()
    observe("entity/remove_now",o:IsValid(),Ents[guid]==o)
    after("retire",function() observe("entity/remove_later",o:IsValid(),Ents[guid]==o) end)
end)

section("transform", function()
    local parent,child=entity(),entity()
    local function state(e)
        local t=e.Transform
        return joined(t:GetWorldPosition()),joined(t:GetLocalPosition()),t:GetRotation(),joined(t:GetScale())
    end
    local t=parent.Transform
    for i,p in ipairs({{0,0,0},{1,2,3},{-2.5,.125,7},{11.75,0,-19.25},{-.125,-.5,-.75},{.1,0,-.3}}) do
        t:SetPosition(unpack(p))
        observe("transform/position"..i,state(parent))
        t:OffsetPosition(.25,.5,-1.75)
        observe("transform/offset"..i,state(parent))
    end
    for i,s in ipairs({{1,1,1},{1.25,.5,2},{-.5,1,-.5},{.01,2,.125},{2.5,3.25,1.5}}) do
        t:SetScale(unpack(s));observe("transform/scale"..i,t:GetScale())
    end
    t:SetScale(1,1,1)
    for _,fac in ipairs({"No","Two","Four","Six","Eight"}) do
        t["Set"..fac.."Faced"](t)
        for i,r in ipairs({-720,-361,-270,-181,-180,-135,-90,-45,-.25,0,.25,22.5,30,45,60,89.99,90,135,179.99,180,225,270,359.99,360,451}) do
            t:SetRotation(r)
            observe("facing/"..fac..i,t:GetRotation(),t:GetFacing(),t:GetFacingRotation())
        end
    end
    for i,r in ipairs({-90,0,45,90,180,330,721}) do
        t:LoadRotation(r)
        t:SetPosition(i,0,-i)
        child.entity:SetParent(parent.entity)
        child.Transform:SetPosition(1,2,3)
        observe("transform/child"..i,child.entity:GetParent()==parent,state(child))
        observe("transform/world_to_local"..i,parent.entity:WorldToLocalSpace(4,1,-2))
        observe("transform/local_to_world"..i,parent.entity:LocalToWorldSpace(4,1,-2))
        child.entity:SetParent(nil)
        observe("transform/detach"..i,child.entity:GetParent()==nil,state(child))
    end
    retire(child);retire(parent)
end)

section("spatial",function()
    local x,z=12,24
    local tag="sj_review_spatial_768513"
    local ids,items={},{}
    local function listing(radius,include,exclude,any)
        local list=TheSim:FindEntities(x,0,z,radius,include,exclude,any)
        local a={}
        for j,v in ipairs(list) do
            local id=ids[v]
            if not id then error("unexpected query result") end
            a[j]=tostring(id)
        end
        return #list,table.concat(a,",")
    end
    for i=1,129 do
        local o=entity()
        ids[o]=i;items[i]=o
        o:AddTag(tag)
        if i%2==0 then o:AddTag("qa_even") end
        if i%3==0 then o:AddTag("qa_third") end
        if i%5==0 then o:AddTag("qa_fifth") end
    end
    local limits={1,2,3,7,8,9,15,16,17,18,23,30,31,32,33,34,39,40,41,47,63,64,65,95,96,97,127,128,129}
    for _,n in ipairs(limits) do
        for i=1,n do items[i]:AddTag("qa_limit"..n) end
    end
    for pattern=1,5 do
        for i,o in ipairs(items) do
            local dx,dz
            if pattern==1 then dx,dz=1,0
            elseif pattern==2 then dx,dz=1+i%2,0
            elseif pattern==3 then dx,dz=i%7-3,math.floor(i/7)%5-2
            elseif pattern==4 then dx,dz=(i%2==0 and -1 or 1)*(i%11),0
            else dx,dz=(i*13%37-18)*.25,(i*17%47-23)*.125 end
            o.Transform:SetPosition(x+dx,0,z+dz)
        end
        for _,n in ipairs(limits) do
            observe("order/p"..pattern.."_n"..n,listing(15,{tag,"qa_limit"..n}))
        end
        for j,r in ipairs({0,.25,.5,.999,1,1.001,1.5,2,3,4,8,15}) do
            observe("query/p"..pattern.."_radius"..j,listing(r,{tag}))
        end
        local a,b,c="qa_even","qa_third","qa_fifth"
        observe("query/all"..pattern,listing(15,{tag,a,b}))
        observe("query/none"..pattern,listing(15,{tag},{a,b}))
        observe("query/any"..pattern,listing(15,{tag},nil,{a,c}))
        observe("query/mixed"..pattern,listing(15,{tag},{a},{b,c}))
        observe("query/absent"..pattern,listing(15,{tag,"qa_absent"}))
        observe("query/conflict"..pattern,listing(15,{tag,a},{a}))
        observe("query/duplicate"..pattern,listing(15,{tag,b,b}))
    end
    local a=items[64]
    a:RemoveFromScene();observe("query/limbo",listing(15,{tag}))
    a:ReturnToScene();observe("query/restore",listing(15,{tag}))
    a:Remove();observe("query/retire",listing(15,{tag}))
    for _,o in ipairs(items) do retire(o) end
    observe("query/cleared",listing(15,{tag}))
end)

section("cell",function()
    local x,z=12,24
    local other=entity()
    other.Transform:SetPosition(80,0,z)
    local probe=TheSim:FindEntities(80,0,z,1)
    local function trial(name,n,idx,removal)
        local tag="auditcell_"..name
        local items,ids={},{}
        for i=1,n do
            local o=entity()
            items[i],ids[o]=o,i
            o.Transform:SetPosition(x,0,z)
            o:AddTag(tag)
        end
        local function listing()
            local ids_out={}
            for _,v in ipairs(TheSim:FindEntities(x,0,z,2,{tag})) do
                ids_out[#ids_out+1]=ids[v]
            end
            return table.concat(ids_out,",")
        end
        observe("cell/"..name.."_initial",listing())
        if removal then items[idx]:Remove() else items[idx].Transform:SetPosition(80,0,z) end
        observe("cell/"..name.."_away",listing())
        if not removal then
            items[idx].Transform:SetPosition(x,0,z)
            observe("cell/"..name.."_back",listing())
        end
        for _,o in ipairs(items) do retire(o) end
    end
    for _,n in ipairs({4,8,16,17,32,33,64,65}) do
        for _,i in ipairs({1,math.floor(n/2),n}) do
            trial("move"..n.."_"..i,n,i,false)
            trial("retire"..n.."_"..i,n,i,true)
        end
    end
    retire(other)
end)
-- Exercise every NetVar class shipped in DST 768513.
local function netowner()
    local o=entity()
    o.entity:AddNetwork()
    return o
end
local function filled(n,top)
    local a={}
    for i=1,n do a[i]=i%2==1 and top or i end
    return a
end
local nettypes={
    {"bool",{false,true,false,true}},
    {"tinybyte",{0,1,3,4,6,7,0}},
    {"smallbyte",{0,1,7,8,31,32,62,63,1}},
    {"byte",{0,1,63,64,127,128,254,255,0}},
    {"shortint",{0,-1,-32767,-129,-128,127,128,32766,32767,0}},
    {"ushortint",{0,1,255,256,32767,32768,65534,65535,1}},
    {"int",{0,-1,-2147483647,-65536,65535,65536,2147483646,2147483647,0}},
    {"uint",{0,1,65535,65536,2147483647,2147483648,4294967294,4294967295,0}},
    {"float",{0,1,-.5,.1,1/3,1/1048576,16777215,16777216,16777217,0}},
    {"hash",{"","wood","Wood","snowman","冬天",12345,"wood"}},
    {"string",{"","a","night","冬天",string.rep("x",15),string.rep("z",16),string.rep("v",64),""}},
    {"bytearray",{{},{0},{0,1,128,255},filled(15,255),filled(16,255),filled(31,255),{1,2},{}}},
    {"smallbytearray",{{},{1},{0,1,32,63},filled(15,63),filled(16,63),filled(31,63),{3,4},{}}},
    {"ushortarray",{{},{7},{1,255,256,65535},filled(15,65535),filled(16,65535),filled(31,65535),{17,2000},{}}},
    {"entity",{}}
}
local function print_net_value(o,peer,v)
    if v==o then return "owner" end
    if v==peer then return "peer" end
    return v
end
for _,spec in ipairs(nettypes) do
    local name,values=spec[1],spec[2]
    section("net_"..name,function()
        local o=netowner()
        local peer=SpawnPrefab("twigs")
        peer.persists=false
        local net=rawget(_G,"net_"..name)(o.GUID,"audit."..name,"changed")
        o._audit=net
        if name=="entity" then values={peer,o,peer,o} end
        local signals,access=0,nil
        local function value() return print_net_value(o,peer,net:value()) end
        o:ListenForEvent("changed",function()
            signals=signals+1
            access=one(value())
        end)
        o.entity:SetPristine()
        observe("net/"..name.."_initial",value(),signals)
        local function snapshot(phase)
            local before=signals
            o.entity:FlushLocalDirtyNetVars()
            observe("net/"..name.."_"..phase,value(),signals-before,signals,access)
        end
        for i,v in ipairs(values) do
            net:set(v);snapshot("write"..i)
            net:set(v);snapshot("repeat"..i)
        end
        local v=values[2]
        net:set_local(v);snapshot("local")
        net:set(v);snapshot("rearm")
        net:set(values[3]);net:set(values[2]);snapshot("coalesce")
        net:set(values[1]);net:set_local(v);snapshot("set_then_local")
        net:set(v);snapshot("same_after_local")
        if name=="entity" then net:set(nil);snapshot("clear") end
        if name:find("array",1,true) then
            local a={1,2,3}
            net:set(a);a[2]=4
            local copy=net:value()
            copy[3]=5
            snapshot("copy_semantics")
        end
        -- Repeated get/set loop exercises the same call sites after trace compilation.
        for i=1,256 do
            net:set(values[i%#values+1])
            local read=net:value()
            if read==nil and name~="entity" then error("missing live NetVar") end
        end
        snapshot("hot")
        local before=signals
        net:set(values[1])
        after("net_"..name,function()
            observe("net/"..name.."_deferred",value(),signals-before,signals)
            if name=="entity" then
                net:set(peer)
                snapshot("real_peer")
                retire(peer)
                snapshot("removed_peer")
            end
            retire(o);retire(peer)
        end)
    end)
end
section("net_order",function()
    for _,n in ipairs({2,4,8,15,16,17,31,32,33,63,64,65}) do
        local o=netowner()
        local vars,events={},{}
        for i=1,n do
            local index=i
            vars[i]=net_byte(o.GUID,"audit.index"..i,"evt"..i)
            o:ListenForEvent("evt"..i,function()
                events[#events+1]=index
            end)
        end
        o._audit=vars
        o.entity:SetPristine()
        for i=n,1,-1 do vars[i]:set(i) end
        o.entity:FlushLocalDirtyNetVars()
        observe("dirty/reverse"..n,#events,table.concat(events,","))
        events={}
        for i=2,n,2 do vars[i]:set_local(1);vars[i]:set(1) end
        for i=1,n,2 do vars[i]:set(i) end
        o.entity:FlushLocalDirtyNetVars()
        observe("dirty/rearm"..n,#events,table.concat(events,","))
        events={}
        for i=n,1,-1 do vars[i]:set(i+1) end
        after("dirty"..n,function()
            observe("dirty/deferred"..n,#events,table.concat(events,","))
            retire(o)
        end)
    end
end)
section("listener",function()
    for _,change in ipairs({"listen","detach","override"}) do
        local o=netowner()
        local a=net_byte(o.GUID,"audit.a","audit_a")
        local z=net_byte(o.GUID,"audit.z","audit_z")
        o._audit={a,z}
        local order=""
        local function last() order=order.."z" end
        if change=="detach" then o:ListenForEvent("audit_z",last) end
        o:ListenForEvent("audit_a",function()
            order=order.."a"
            if change=="listen" then o:ListenForEvent("audit_z",last)
            elseif change=="detach" then o:RemoveEventCallback("audit_z",last)
            else
                local push=o.PushEvent
                o.PushEvent=function(self,event,...)
                    if event=="audit_z" then last() end
                    return push(self,event,...)
                end
            end
        end)
        o.entity:SetPristine()
        z:set(1);a:set(1)
        o.entity:FlushLocalDirtyNetVars()
        observe("dirty/"..change,order,a:value(),z:value())
        retire(o)
    end
end)

local function body()
    local o=entity()
    local state={wakes=0, sleeps=0}
    o.OnPhysicsWake=function() state.wakes=state.wakes+1 end
    o.OnPhysicsSleep=function() state.sleeps=state.sleeps+1 end
    local p=MakeCharacterPhysics(o,10,.5)
    p:ClearCollisionMask()
    p:Teleport(-64,0,-40)
    return o,p,state
end
local function shape(p,s)
    return p:GetRadius(),p:GetHeight(),p:GetMass(),p:IsActive(),p:GetCollisionGroup(),p:GetCollisionMask(),s.wakes,s.sleeps
end
local function shapes(prefixid,p,s)
    for i,sz in ipairs({{.25,1},{.75,1.5},{.5,2},{.1,1.4}}) do
        p:SetSphere(sz[1])
        observe("shape/"..prefixid.."_sphere"..i,shape(p,s))
        p:SetSphere(sz[1])
        observe("shape/"..prefixid.."_sphere_repeat"..i,shape(p,s))
        p:SetCapsule(sz[1],sz[2])
        observe("shape/"..prefixid.."_capsule"..i,shape(p,s))
        p:SetCapsule(sz[1],sz[2])
        observe("shape/"..prefixid.."_capsule_repeat"..i,shape(p,s))
        p:SetCylinder(sz[1],sz[2])
        observe("shape/"..prefixid.."_cylinder"..i,shape(p,s))
        p:SetCylinder(sz[1],sz[2])
        observe("shape/"..prefixid.."_cylinder_repeat"..i,shape(p,s))
    end
end
section("shapes",function()
    local o,p,s=body()
    shapes("fresh",p,s)
    p:SetActive(false)
    shapes("inactive",p,s)
    p:SetActive(true)
    shapes("reactivated",p,s)
    retire(o)
    local parent,pp,ps=body()
    local child,cp,cs=body()
    child.entity:SetParent(parent.entity)
    shapes("parent",pp,ps)
    shapes("child",cp,cs)
    child.entity:SetParent(nil)
    retire(child);retire(parent)
    local settled,q,t=body()
    after("shapes",function()
        shapes("settled",q,t)
        retire(settled)
    end)
end)
section("velocities",function()
    local o,p,s=body()
    local function state()
        return joined(p:GetMotorVel()),joined(p:GetVelocity()),p:GetMotorSpeed(),s.wakes,s.sleeps
    end
    for i,v in ipairs({{0,0,0},{1,0,0},{0,0,3},{0,-.25,0},{-.5,0,.125},{3.5,2.25,-1.5},{-10,1,5},{.0001,0,-.0004}}) do
        p:SetMotorVel(unpack(v))
        observe("motor/set"..i,state())
        p:SetMotorVelOverride(3,0,-1)
        observe("motor/override"..i,state())
        p:ClearMotorVelOverride()
        observe("motor/clear"..i,state())
        p:SetVel(unpack(v))
        observe("motor/velocity"..i,state())
        p:Stop()
        observe("motor/stop"..i,state())
        p:Teleport(unpack(v))
        observe("motor/teleport"..i,o.Transform:GetWorldPosition())
    end
    for i=1,400 do
        p:SetMotorVel(i%4+.25,0,-i%3)
        p:SetMass(5+i%4)
        local _=p:GetMotorVel()
    end
    observe("motor/hot",state())
    observe("motor/hot_shape",shape(p,s))
    retire(o)
end)
section("physics_flags",function()
    local o,p,s=body()
    for i,m in ipairs({1,5,50,.25,.1,1000,75}) do
        p:SetMass(m)
        observe("body/mass"..i,shape(p,s))
    end
    for i,g in ipairs({COLLISION.WORLD,COLLISION.ITEMS,COLLISION.OBSTACLES,COLLISION.CHARACTERS,COLLISION.FLYERS}) do
        p:SetCollisionGroup(g)
        p:SetCollisionMask(COLLISION.WORLD,COLLISION.OBSTACLES)
        observe("body/group"..i,shape(p,s))
        p:CollidesWith(g)
        observe("body/add"..i,shape(p,s))
        p:ClearCollidesWith(g)
        observe("body/remove"..i,shape(p,s))
        p:SetLocalCollisionMask(COLLISION.ITEMS)
        observe("body/local"..i,shape(p,s))
        p:ClearLocalCollisionMask()
        observe("body/clear_local"..i,shape(p,s))
        p:ClearCollisionMask()
        observe("body/clear"..i,shape(p,s))
    end
    for i,b in ipairs({true,false,false,true,true,false,true}) do
        p:SetDontRemoveOnSleep(b)
        p:SetActive(b)
        observe("body/active"..i,shape(p,s))
    end
    retire(o)
end)

section("light",function()
    local o=entity()
    local l=o.entity:AddLight()
    local function readlight()
        return l:IsEnabled(), l:GetRadius(), l:GetIntensity(), l:GetFalloff(), joined(l:GetColour()), l:GetDisableOnSceneRemoval()
    end
    for i,v in ipairs({0,.05,.25,.5,.75,.95,1}) do
        l:Enable(i%2==1)
        l:SetRadius(1+v*3)
        l:SetIntensity(v)
        l:SetFalloff(1-v*.75)
        l:SetColour(v,.5,1-v)
        l:SetDisableOnSceneRemoval(i%2==0)
        observe("light/level"..i,readlight())
    end
    l:Enable(true)
    o:RemoveFromScene();observe("light/removed",readlight())
    o:ReturnToScene();observe("light/restored",readlight())
    retire(o)
end)

local function actor()
    local o=entity()
    local a=o.entity:AddAnimState()
    a:SetBank("wilson");a:SetBuild("wilson");a:PlayAnimation("idle",true)
    return o,a
end
section("animation",function()
    local o,a=actor()
    local function state()
        return a:GetBuild(),a:GetCurrentBankName(),a:IsCurrentAnimation("idle"),a:AnimDone(),
            a:GetCurrentAnimationFrame(),a:GetCurrentAnimationNumFrames(),a:GetCurrentAnimationLength(),a:GetCurrentAnimationTime()
    end
    observe("anim/initial",state())
    a:Pause();observe("anim/paused",state())
    for i,v in ipairs({0,.1,.25,.33,.5,.75,.99,1}) do
        a:SetPercent("idle",v);observe("anim/percent"..i,state())
    end
    for i,v in ipairs({0,1,2,5,12,17,25}) do
        a:SetFrame(v);observe("anim/frame"..i,state())
    end
    a:Resume();observe("anim/resumed",state())
    for i,k in ipairs({"idle","run_loop","walk_loop","idle","run_pre","idle"}) do
        a:PlayAnimation(k,true)
        observe("anim/switch"..i,a:IsCurrentAnimation(k),state())
    end
    for i=-9,9 do
        a:SetSortOrder(i)
        a:SetInheritsSortKey(i%2==0)
        observe("anim/order"..(i+10),a:GetSortOrder(),a:GetInheritsSortKey(),a:GetLayer())
    end
    for i,c in ipairs({0,.05,.25,.5,.75,.95,1}) do
        a:SetAddColour(c,0,.5,c);a:SetMultColour(c,1-c,.5,1)
        observe("colour/add"..i,a:GetAddColour())
        observe("colour/mult"..i,a:GetMultColour())
        a:SetHue(c);a:SetSaturation(c);a:SetBrightness(c)
        observe("colour/hsb"..i,a:GetHue(),a:GetSaturation(),a:GetBrightness())
    end
    retire(o)
end)
section("symbols",function()
    local o,a=actor()
    local layers={"ARM_carry","ARM_normal","hat","HAIR_HAT","HEAD_HAT","HEAD_HAT_NOHELM","HEAD_HAT_HELM","skirt","torso","leg","foot","hand_a","hand_b","hand_c","arm_upper","arm_lower","swap_object"}
    for rep=1,120 do
        for _,key in ipairs(layers) do a:Hide(key);a:Hide(key) end
        for i=#layers,1,-1 do a:Show(layers[i]);a:Show(layers[i]) end
    end
    for i,key in ipairs(layers) do
        a:Hide(key);a:Show(key)
        observe("symbols/lookup"..i,a:BuildHasSymbol(key),a:GetBuild(),a:GetCurrentAnimationHash())
    end
    for i=1,16 do
        local val=i/16
        a:SetSymbolAddColour("arm_upper",val,0,1-val,.25)
        a:SetSymbolMultColour("arm_upper",1,val,0,.5)
        observe("symbols/add"..i,a:GetSymbolAddColour("arm_upper"))
        observe("symbols/mult"..i,a:GetSymbolMultColour("arm_upper"))
    end
    retire(o)
end)

-- A platform-relative save rounds each local coordinate to the nearest 0.001.
section("matrices",function()
    local parent,child=entity(),entity()
    local function mm(v) return math.floor(v*1000+.5) end
    child.entity:SetParent(parent.entity)
    child.Transform:SetPosition(1,2,3)
    child.Transform:SetRotation(90)
    for i,scale in ipairs({{1,1,1},{2,.5,3},{.125,1,2},{-1,1,.75}}) do
        parent.Transform:SetScale(unpack(scale))
        for j,r in ipairs({0,30,45,60,90,135,180,225,270,330,359.8,-.2}) do
            for k,d in ipairs({1,32,384}) do
                local id=i.."_"..j.."_"..k
                parent.Transform:SetPosition(d,0,-d)
                parent.Transform:SetRotation(r)
                local x,y,z=parent.entity:LocalToWorldSpace(2.125,0,-.875)
                local u,v,w=parent.entity:WorldToLocalSpace(x,y,z)
                observe("matrix/forward"..id,x,y,z)
                observe("matrix/inverse"..id,u,v,w)
                local cx,cy,cz=child.Transform:GetWorldPosition()
                observe("matrix/child"..id,cx,cy,cz)
                -- Use the same absolute input across runtimes for classification.
                local lx,ly,lz=parent.entity:WorldToLocalSpace(d+1.3275,0,-d+.5625)
                observe("rounded/local"..id,mm(lx),mm(ly),mm(lz))
                observe("matrix/parent_local"..id,child.entity:WorldToLocalSpace(d-1,1,-d+1))
            end
        end
    end
    child.entity:SetParent(nil)
    retire(child);retire(parent)
end)

section("platformsave",function()
    local owner=entity()
    owner:AddComponent("petleash")
    local leash=owner.components.petleash
    local boat=SpawnPrefab("boat")
    boat.persists=false
    boat.entity:SetCanSleep(false)
    local pet=leash:SpawnPetAt(0,0,0,"critter_puppy")
    pet.entity:SetCanSleep(false)
    for i,p in ipairs({{384,60,2,3},{384,330,2,3},{64,45,1,1},{128,30,1,1},{128,45,1,1},{128,60,1,1},{256,330,1,1},{384,315,1,1}}) do
        local d=p[1]
        if pet:GetCurrentPlatform() then pet:GetCurrentPlatform():RemovePlatformFollower(pet) end
        boat.Transform:SetScale(p[3],1,p[4])
        boat.Transform:SetPosition(d,0,-d)
        boat.Transform:SetRotation(p[2])
        local obj=boat.components.walkableplatform
        for j,pos in ipairs({{1.3275,.5625},{.433,.25},{.5,.5},{1.56,.056},{-1.125,.99}}) do
            pet.Transform:SetPosition(d+pos[1],0,-d+pos[2])
            obj:AddEntityToPlatform(pet)
            if pet:GetCurrentPlatform()~=boat then error("pet was not attached to its boat") end
            local data = leash:OnSave().pets[1]
            if data.puid~=obj:GetUID() or data.rx==nil or data.rz==nil then error("missing platform data") end
            observe("petsave/boat"..i.."_"..j,data.prefab,data.rx,data.ry,data.rz)
        end
    end
    boat:RemovePlatformFollower(pet)
    retire(pet);retire(boat);retire(owner)
end)

section("followers",function()
    local a=actor()
    local b=actor()
    for j,n in ipairs({1,4,15,16,17,31,32,33,60}) do
        local attached,switched,stopped=0,0,0
        local all={}
        for i=1,n do
            local o=entity()
            if legacy then o.entity:AddFollower() else AddFollowerComponentFromSim(o.GUID) end
            o.Follower:FollowSymbol(a.GUID,"swap_object",i,0,0)
            if o.Follower:IsFollowing() then attached=attached+1 end
            o.Follower:SetOffset(.25,i,-.5)
            all[i]=o
        end
        observe("follow/start"..n,attached)
        for i,o in ipairs(all) do
            if i%2==1 then
                o.Follower:FollowSymbol(b.GUID,"swap_object",i,0,0)
                if o.Follower:IsFollowing() then switched=switched+1 end
            else
                o.Follower:StopFollowing()
                if not o.Follower:IsFollowing() then stopped=stopped+1 end
            end
        end
        observe("follow/split"..n,switched,stopped)
        for i=#all,1,-1 do
            local o=all[i]
            o.Follower:StopFollowing()
            o:Remove()
        end
        local alive=0
        for _,o in ipairs(all) do if o:IsValid() then alive=alive+1 end end
        observe("follow/remove"..n,alive,a:IsValid(),b:IsValid())
    end
    retire(a);retire(b)
end)

section("pools",function()
    if legacy then return end
    require("util/pool")
    local host=actor()
    for idx,cls in ipairs({EntityPool,ClientSleepableEntityPool}) do
        local create,restart,recycle,remove=0,0,0,0
        local pool=cls(function()
                local obj=entity()
                obj.entity:AddFollower()
                create=create+1
                return obj
            end,
            function()restart=restart+1 end,nil,
            function()recycle=recycle+1 end,
            function()remove=remove+1 end)
        for _,n in ipairs({1,2,4,7,8,9,15,16,17,32,33,64}) do
            local objs,keys={},{}
            for i=1,n do
                local o=pool:Get()
                objs[i]=o
                keys[o.GUID]=i
                o.entity:SetParent(host.entity)
                o.Follower:FollowSymbol(host.GUID,"swap_object",i,0,0)
                o:SetPrefabName(i%2==0 and "ice" or "long_pool_label_for_768513")
            end
            observe("pool/get"..idx.."_"..n,pool:GetSize(),create,restart)
            for _,o in ipairs(objs) do pool:Recycle(o) end
            observe("pool/recycle"..idx.."_"..n,pool:GetSize(),recycle)
            local seen,clean={},0
            for i=1,n do
                local o=pool:Get()
                objs[i]=o
                seen[i]=keys[o.GUID] or 0
                if o.entity:GetParent()==nil and not o:IsInLimbo() and not o.Follower:IsFollowing() and Ents[o.GUID]==o then
                    clean=clean+1
                end
            end
            observe("pool/reuse"..idx.."_"..n,clean,table.concat(seen,","),create)
            for i=n,1,-1 do pool:Recycle(objs[i]) end
        end
        pool:Clear()
        observe("pool/clear"..idx,pool:GetSize(),create,restart,recycle,remove)
    end
    retire(host)
end)

section("containers",function()
    local function inventory(c)
        local list={}
        for slot=1,9 do
            local v=c:GetItemInSlot(slot)
            if v then
                local stack=v.components.stackable and v.components.stackable:StackSize()
                local uses=v.components.finiteuses and v.components.finiteuses:GetUses()
                list[#list+1]=slot.."-"..v.prefab.."-"..tostring(stack or uses)
            end
        end
        return table.concat(list,","),c:IsEmpty()
    end
    for _,n in ipairs({1,15,16,17,20,31,32,33}) do
        local all,filled,valid={},0,0
        for i=1,n do
            local ch=SpawnPrefab("treasurechest")
            ch.Transform:SetPosition(-30+(i%10),0,-20+math.floor(i/10))
            local box=ch.components.container
            local v=SpawnPrefab(i%2==0 and "twigs" or "rocks")
            v.components.stackable:SetStackSize(1+i%17)
            box:GiveItem(v,1+i%9)
            if not box:IsEmpty() then filled=filled+1 end
            all[i]=ch
        end
        observe("chest/burst"..n,filled,inventory(all[n].components.container))
        for i,ch in ipairs(all) do
            local box=ch.components.container
            local v=box:RemoveItemBySlot(1+i%9)
            if v and box:IsEmpty() and v.components.stackable:StackSize()==1+i%17 then valid=valid+1 end
            retire(v);retire(ch)
        end
        observe("chest/withdraw"..n,valid)
    end
    for _,slot in ipairs({1,2,4,5,6,8,9}) do
        local ch=SpawnPrefab("treasurechest")
        ch.Transform:SetPosition(-28,0,-18)
        local c=ch.components.container
        local axe=SpawnPrefab("axe")
        axe.components.finiteuses:SetUses(9+slot)
        local gold=SpawnPrefab("goldnugget")
        gold.components.stackable:SetStackSize(slot+1)
        c:GiveItem(axe,slot);c:GiveItem(gold,slot%9+1)
        observe("save/before"..slot,inventory(c))
        local data=ch:GetSaveRecord()
        retire(ch)
        local restored=SpawnSaveRecord(data,{})
        observe("save/after"..slot,inventory(restored.components.container))
        retire(restored)
    end
end)

section("stale",function()
    if not check_retired then return end
    local victim=entity()
    local t=victim.Transform
    local function read(v) return v:GetRotation() end
    local function mut(v,i)
        v:SetPosition(i,0,-i)
        v:OffsetPosition(.125,0,-.125)
        v:SetScale(2,2,2)
        v:SetRotation(i)
        v:LoadRotation(-i)
    end
    for i=1,512 do mut(t,i%30);local _=read(t) end
    victim:Remove()
    after("stale",function()
        local keep={}
        for i=1,64 do
            local o=entity()
            o.Transform:SetPosition(i,0,-i)
            o.Transform:SetScale(.5,.5,.5)
            o.Transform:SetRotation(25)
            keep[i]=o
        end
        observe("retired/rotation",read(t))
        observe("retired/scale",t:GetScale())
        observe("retired/position",t:GetWorldPosition())
        mut(t,17)
        local changed=0
        for i,o in ipairs(keep) do
            local x,y,z=o.Transform:GetWorldPosition()
            local s=o.Transform:GetScale()
            if x~=i or y~=0 or z~=-i or s~=.5 or math.abs(o.Transform:GetRotation()-25)>.0001 then changed=changed+1 end
            retire(o)
        end
        observe("retired/damaged",changed)
    end)
end)
section("builtin_info",function()
    local groups={
        {"global",_G,"assert collectgarbage error getfenv getmetatable ipairs load loadfile loadstring next pairs pcall print rawequal rawget rawset select setfenv setmetatable tonumber tostring type unpack xpcall"},
        {"string",string,"byte char dump find format gmatch gsub len lower match rep reverse sub upper"},
        {"table",table,"concat foreach foreachi getn insert maxn remove sort"},
        {"math",math,"abs acos asin atan atan2 ceil cos cosh deg exp floor fmod frexp ldexp log log10 max min mod modf pow rad random randomseed sin sinh sqrt tan tanh"},
        {"coroutine",coroutine,"create resume running status wrap yield"},
        {"debug",debug,"getinfo getlocal getmetatable getupvalue setlocal setmetatable setupvalue traceback gethook sethook"}
    }
    for _,group in ipairs(groups) do
        for name in group[3]:gmatch("%S+") do
            local f=rawget(group[2],name)
            local id="info/"..group[1].."_"..name
            if type(f)=="function" then
                local d=debug.getinfo(f,"Su")
                observe(id,d.what,d.source=="=[C]",d.nups,d.linedefined,d.lastlinedefined,select("#",debug.getupvalue(f,1)))
            else observe(id,type(f)) end
        end
    end
    local x,y=1,2
    local funcs={function()return x,y end,string.gmatch("ab","."),coroutine.wrap(function()return 3 end),(ipairs({1}))}
    for i,f in ipairs(funcs) do
        local d=debug.getinfo(f,"Su")
        observe("info/closure"..i,d.what,d.nups,select("#",debug.getupvalue(f,1)))
    end
end)

section("numeric",function()
    local samples={
        "0","1"," -0 "," -0.5","1e-20"," 1.25e+2  ","1.3663645140947707e16","3e-324","0e+0",
        "0x0","0x7fffffff","0x80000000","0xffffffff","0x100000000","0x100000001","0xffffffffffff",
        "-0x1","-0x81","-0x100000000","0x1p0","0x1.fp3","0b110","07","3\0extra","1e","0x",
        "NaN","inf","-infinity","1e309","0x7fffffffF","  +0Xfffffffff  ","0xff\0end","1\t",""
    }
    for i,s in ipairs(samples) do
        local ok,n = pcall(function() return s+0 end)
        local f=loadstring("return "..s)
        local value
        if f then
            local passed,v=pcall(f)
            if passed then value=v end
        end
        observe("numeric/parse"..i,tonumber(s),tonumber(s,10),ok,n and ok and n or nil,f~=nil,value)
    end
    for _,base in ipairs({2,8,10,16,36}) do
        for i,s in ipairs({"123","0xff","-1","-0x1","0x100000000","100000000","ffffffff"," 11 ","z","01\0rest"}) do
            observe("numeric/base"..base.."_"..i,tonumber(s,base))
        end
    end
    local set={"0x100000000","-0x1","-0x100000000","0xffffffff","-0x81","3.5"}
    local results={}
    for i=1,2048 do
        local j=(i-1)%#set+1
        local x=set[j]
        results[j]=pack(tonumber(x),x+0)
    end
    for i,v in ipairs(results) do emit("numeric/hot"..i,v) end
end)

section("format",function()
    local samples={0,.5,-.5,1.5,2.5,-2.5,3.5,4.5,1.25,-1.25,2.25,2.75,.125,-.125,.625,1.0625,123.25,
        1/3,1/10,1/128,9.995,123.5,-125.5,100000,1e-8,-8e15,1.23456789012345,-2.90192413330078125}
    local formats={"%.0f","%.1f","%.2f","%.3f","%.6f","%.0e","%.1e","%.3e","%.1g","%.2g","%.6g","%.14g","%.17g","%+07.0f"}
    for j,n in ipairs(samples) do
        for k,fmt in ipairs(formats) do
            observe("format/value"..j.."_fmt"..k,string.format(fmt,n))
        end
        observe("format/tostring"..j,tostring(n),n.."")
    end
    for _,f in ipairs({"d","i","u","o","x","X"}) do
        for j,n in ipairs({0,1,-1,127,255,65535,2147483647,2147483648,4294967295,1.75,-2.75}) do
            emit("integer/"..f..j,returns(string.format,"%"..f,n))
        end
    end
    for j,s in ipairs({"a","hello\0world","x\ny\rz","\t\\\"","冬","",string.rep("x",99).."\0z",string.rep("a",100).."\0z"}) do
        for k,f in ipairs({"%s","%q","%10s","%-6.2s","%.12s"}) do
            emit("string/format"..j.."_"..k,returns(string.format,f,s))
        end
        observe("string/reverse"..j,s:reverse(),s:sub(2,-2),s:len())
        observe("string/repl"..j,s:gsub("([a-z]+)","[%1]"))
    end
    for i,f in ipairs({"%a","%p","%F","%+000000f","%100f","%.120f","%0","%Q","%z"}) do
        emit("string/invalid"..i,returns(string.format,f,23))
    end
end)

section("tables",function()
    local function order(t)
        local a={}
        for k,v in pairs(t) do a[#a+1]=one(k)..":"..one(v) end
        return #t,table.concat(a,",")
    end
    for i,n in ipairs({1,2,3,4,7,8,9,15,16,17,31,32,33,63,64,65,127,128,129}) do
        local t={ [0]="z", [n]="last", a=5, b=6, c=7, [n+2]="far" }
        observe("table/literal"..i,order(t))
        for _,k in ipairs({1,3,2,6,10,17,5,4,9,8,7,14,12}) do t[k]=k end
        observe("table/grow"..i,order(t))
        t.a=nil;t[n]=nil;t[3]=nil;t.c=nil
        observe("table/delete"..i,order(t))
        t.c=6;t.a="a";t[n]=n;t[3]=3;t.d=4
        observe("table/reinsert"..i,order(t))
        local q={}
        for j=1,n do q[j]=(j*17+3)%11 end
        table.sort(q)
        observe("table/sort"..i,#q,table.concat(q,","))
    end
    local t={x=2,y=3}
    local events=""
    setmetatable(t,{__index=function(_,k)events=events.."r" return k.."-default" end,
        __newindex=function(o,k,v)events=events.."w" rawset(o,k,v+1) end})
    for i=1,400 do local _=t.x;t.y=i end
    observe("table/metatable_existing",t.y,events)
    t.z=4
    observe("table/metatable_missing",t.z,t.w,events)
    setmetatable(t,{__index=function() return -1 end})
    observe("table/metatable_changed",t.w,rawget(t,"w"))
end)

section("runtime",function()
    observe("lua/identity",_VERSION,type(rawget(_G,"jit")),type(rawget(_G,"ffi")),type(package.loaded.ffi),type(package.loaded.jit))
    local sources={
        "return 17, nil, 3", "return 2^3^2", "return -2^2", "return 010", "return 0x2p2",
        "return .25", "return 0b101", "return 2_000", "return 2LL", "return 1//2",
        "return 3 & 1", "return 4 << 2", "return nil ?? 1", "local const x=1; return x",
        "local continue=2;return continue", "return '\\c'", "return '\\x41'", "return '\\255'",
        "return ('a'..'b')", "return ...", "local x=1;return function() return x end",
        "return 1 .. 2", "return 1..2", "return [[abc]]", "return [=[a]=]", "return 1\0x"
    }
    for i,src in ipairs(sources) do
        local f=loadstring(src,"=compat")
        if f then
            local ok,v=pcall(f,12)
            if type(v)=="function" then v=v() end
            observe("lua/source"..i,true,ok,v)
        else observe("lua/source"..i,false) end
    end
    for i,parts in ipairs({{"return ","1"},{"return ","","2"},{"","return 3"},{"return 4",""},{"ret","u","rn 5"}}) do
        local reads=0
        local f=load(function() reads=reads+1 return parts[reads] end,"=reader")
        local v
        if f then v=f() end
        observe("lua/reader"..i,reads,f~=nil,v)
    end
    for i=1,8 do
        local calls=0
        local function nested(k)
            if k==0 then error("caught_in_gsub",0) end
            return string.gsub("x","x",function()calls=calls+1 return nested(k-1) end)
        end
        local ok,e=pcall(nested,i)
        local good,answer=pcall(function()return i+5 end)
        observe("callback/gsub"..i,ok,e=="caught_in_gsub",calls,good,answer)
        local hit=0
        local x,msg=xpcall(function()return nested(i)end,function(reason)hit=hit+1 return reason end)
        observe("callback/xpcall"..i,x,msg=="caught_in_gsub",hit)
    end
    local co=coroutine.create(function(a) local b=coroutine.yield(a,nil,4);return b*2 end)
    observe("callback/yield",coroutine.resume(co,3))
    observe("callback/resume",coroutine.resume(co,5))
    observe("callback/dead",coroutine.status(co))
    local function foo(x) return x*7+5 end
    local d=debug.getinfo(foo,"Su")
    observe("debug/lua",d.what,d.nups,d.lastlinedefined-d.linedefined)
    for i,f in ipairs({tonumber,type,string.find,string.gsub,table.insert,math.floor}) do
        local info=debug.getinfo(f,"Su")
        observe("debug/native"..i,info.what,info.source,info.nups)
    end
end)

-- PR #2 (bgColorGray). Run the same closures in both directions under
-- the same source label. Preserve pcall status, error text and return arity.
section("bidirectional", function()
    local function chest_pick()
        local chest = SpawnPrefab("treasurechest")
        chest.persists = false
        local box = chest.components.container
        for _, item in ipairs({{1,"rocks"}, {4,"berries"}, {3,"carrot"}}) do
            box:GiveItem(SpawnPrefab(item[2]), item[1])
        end
        local pick = box:FindItem(function(item) return item.prefab ~= "rocks" end)
        local result = assert(pick, "missing food").prefab
        for _, slot in ipairs({1,3,4}) do box:RemoveItemBySlot(slot):Remove() end
        chest:Remove()
        return result
    end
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
        {"chest", chest_pick},
    }
    local function sample(case)
        local function capture(ok, ...)
            if case[1] == "tag_string" then
                assert(ok and (...) == true, "expected a CLASSIFIED world entity")
            elseif case[1] == "chest" then
                assert(ok, (...))
            end
            return pack(ok, ...)
        end
        return capture(pcall(case[2]))
    end
    local first = {}
    for i, case in ipairs(cases) do first[i] = sample(case) end
    for i = #cases, 1, -1 do
        local case = cases[i]
        local again = sample(case)
        assert(first[i] == again, "order-sensitive result for "..case[1])
        emit("bidirectional/"..case[1], again)
    end
end)

TheWorld:DoTaskInTime(1.5, function()
    for _,pair in ipairs(late) do section("late_"..pair[1],pair[2]) end
    print(prefix.."AUDIT_COUNT="..count)
    print(prefix.."ALL_DONE")
end)
