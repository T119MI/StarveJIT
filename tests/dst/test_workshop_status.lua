-- Run the shipped menu callback in a small offline DST UI fixture.
local entry = assert(arg[1], "expected path to modmain.lua")
local builds = {select(2, unpack(arg))}
assert(#builds > 0, "expected supported DST builds")
local unknown = "0"
for _, build in ipairs(builds) do
    assert(build ~= unknown)
end

local function noop() end
local function test(version, lang, installed, supported, expected)
    local label, onmenu, popup
    local globals = setmetatable({
        APP_VERSION = version,
        LOC = {GetLocaleCode = function() return lang end},
        RESOLUTION_X = 1592, RESOLUTION_Y = 866, UICOLOURS = {},
        TheFrontEnd = {PushScreen = function(_, dialog) popup = dialog end},
    }, {__index = _G})
    if installed then
        globals.starvejit = {
            status = function() return true end,
            version = "StarveJIT 1.2.8", os = "Windows", arch = "x64",
        }
    end
    local button = {
        SetText = function(_, text) label = text end,
        SetFont = noop, SetTextSize = noop, SetTextColour = noop,
        SetTextFocusColour = noop, SetPosition = noop,
        text = {SetHAlign = noop, GetRegionSize = function() return 81, 20 end},
        SetOnClick = function(self, click) self.click = click end,
    }
    globals.require = function(module)
        if module == "widgets/textbutton" then return function() return button end end
        if module == "screens/redux/popupdialog" then
            return function(title, body) return {title = title, body = body} end
        end
        error("Unexpected UI module " .. module)
    end
    local env = setmetatable({
        GLOBAL = globals, modinfo = {version = "1.2.8"},
        GetModConfigData = function(key) return key ~= "log_status" end,
        AddClassPostConstruct = function(_, fn) onmenu = fn end,
    }, {__index = _G})
    setfenv(assert(loadfile(entry)), env)()
    local screen = {fixed_root = {AddChild = function(_, b) return b end}, OnBecomeActive = noop}
    onmenu(screen)
    assert(label == expected, tostring(version) .. " " .. lang .. " unexpected badge " .. tostring(label))
    assert((screen.OnBecomeActive ~= noop) == (supported and not installed), "unexpected automatic prompt")
    button.click()
    if not supported then
        for _, build in ipairs(builds) do assert(popup.body:find(build, 1, true), build) end
    end
end

local labels = {
    en = {"Install StarveJIT", "StarveJIT (Patch pending)"},
    zh = {"安装 StarveJIT", "StarveJIT（等待适配）"},
    zht = {"安裝 StarveJIT", "StarveJIT（等待適配）"},
    ko = {"StarveJIT 설치", "StarveJIT (패치 대기 중)"},
}
for lang, text in pairs(labels) do
    for _, build in ipairs(builds) do
        test(tonumber(build), lang, false, true, text[1])
        test(build, lang, false, true, text[1])
        test(build, lang, true, true, "StarveJIT 1.2.8")
    end
    test(unknown, lang, false, false, text[2])
end
print("WORKSHOP_STATUS_OK", #builds, "builds, 4 locales")
