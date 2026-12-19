-- Run the shipped menu callback in a small offline DST UI fixture.
local entry = assert(arg[1], "expected path to modmain.lua")
local builds = {select(2, unpack(arg))}
assert(#builds > 0, "expected supported DST builds")
local unknown = "0"
for _, build in ipairs(builds) do
    assert(build ~= unknown)
end

local function noop() end
local function test(version, lang, installed, supported, expected, extra_globals, expect_auto_override)
    local label, onmenu, popup
    local globals = setmetatable({
        APP_VERSION = version,
        LOC = {GetLocaleCode = function() return lang end},
        RESOLUTION_X = 1592, RESOLUTION_Y = 866, UICOLOURS = {},
        TheFrontEnd = {PushScreen = function(_, dialog) popup = dialog end},
    }, {__index = _G})
    if extra_globals then
        for k, v in pairs(extra_globals) do globals[k] = v end
    end
    if installed then
        globals.starvejit = {
            status = function() return true end,
            version = type(installed) == "string" and installed or "StarveJIT 1.2.8",
            os = "Windows", arch = "x64",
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
            return function(title, body, buttons) return {title = title, body = body, buttons = buttons} end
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
    assert(label == expected, tostring(version) .. " " .. lang .. " unexpected badge " .. tostring(label) .. " (want " .. tostring(expected) .. ")")
    local want_auto = expect_auto_override
    if want_auto == nil then
        want_auto = supported and not installed
    end
    assert((screen.OnBecomeActive ~= noop) == want_auto, "unexpected automatic prompt for " .. tostring(expected))
    button.click()
    assert(popup and type(popup.title) == "string" and type(popup.body) == "string", "missing popup")
    if not supported and not extra_globals then
        for _, build in ipairs(builds) do assert(popup.body:find(build, 1, true), build) end
    end
    return popup
end

local labels = {
    en = {
        "Install StarveJIT", "StarveJIT (Patch pending)",
        "StarveJIT (Unsupported OS)", "StarveJIT (Use 64-bit)",
        "StarveJIT 1.2.7 (Update)",
    },
    zh = {
        "安装 StarveJIT", "StarveJIT（等待适配）",
        "StarveJIT（不支持 macOS）", "StarveJIT（请用 64 位）",
        "StarveJIT 1.2.7（可更新）",
    },
    zht = {
        "安裝 StarveJIT", "StarveJIT（等待適配）",
        "StarveJIT（不支援 macOS）", "StarveJIT（請用 64 位元）",
        "StarveJIT 1.2.7（可更新）",
    },
    ko = {
        "StarveJIT 설치", "StarveJIT (패치 대기 중)",
        "StarveJIT (macOS 미지원)", "StarveJIT (64비트 필요)",
        "StarveJIT 1.2.7 (업데이트)",
    },
}
for lang, text in pairs(labels) do
    for _, build in ipairs(builds) do
        test(tonumber(build), lang, false, true, text[1])
        local p_win = test(build, lang, false, true, text[1], {PLATFORM = "WIN32_STEAM", APP_ARCHITECTURE = "x64"})
        assert(p_win.body:find("install_windows.bat", 1, true) and p_win.body:find("install_proton.sh", 1, true), "win_or_proton body")
        local p_deck = test(build, lang, false, true, text[1], {PLATFORM = "WIN32_STEAM", IS_STEAM_DECK = true})
        assert(p_deck.body:find("Konsole", 1, true) and not p_deck.body:find("install_windows.bat", 1, true), "steam_deck body")
        local p_lin = test(build, lang, false, true, text[1], {PLATFORM = "LINUX_STEAM"}, true)
        assert(p_lin.body:find("Proton", 1, true), "linux_native body")
        local p_osx = test(build, lang, false, true, text[3], {PLATFORM = "OSX_STEAM"}, false)
        assert(p_osx.body:find("macOS", 1, true), "osx body")
        local p_x32 = test(build, lang, false, true, text[4], {PLATFORM = "WIN32_STEAM", APP_ARCHITECTURE = "x32"}, true)
        assert(p_x32.body:find("bin64", 1, true), "x32 body")
        test(build, lang, true, true, "StarveJIT 1.2.8")
        test(build, lang, "StarveJIT 1.2.7", true, text[5], nil, false)
    end
    test(unknown, lang, false, false, text[2])
end
print("WORKSHOP_STATUS_OK", #builds, "builds, 4 locales, 5 platform modes")
