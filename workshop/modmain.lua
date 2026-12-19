-- StarveJIT Steam Workshop Companion Mod
-- Detects StarveJIT runtime status, compares the loaded engine with the companion,
-- applies optional client JIT mode toggle, and shows a clickable Main Menu status badge
-- with Workshop installation instructions and a fallback download link.

local G = GLOBAL
local rawget = G.rawget
local rawset = G.rawset
local pcall = G.pcall
local tostring = G.tostring
local type = G.type

-- BEGIN GENERATED DST PROFILES
local SUPPORTED_DST_BUILDS = { "768736", "768513", "765779" }
-- END GENERATED DST PROFILES
local TARGET_DST_BUILD = G.table.concat(SUPPORTED_DST_BUILDS, ", ")
local function IsSupportedBuild(version)
    for i = 1, #SUPPORTED_DST_BUILDS do
        if SUPPORTED_DST_BUILDS[i] == version then return true end
    end
    return false
end
local COMPANION_VER = modinfo and modinfo.version or "?"
local RELEASES_URL = "https://github.com/f1sherb0y/StarveJIT/releases/latest"
local GITHUB_URL = "https://github.com/f1sherb0y/StarveJIT"
local WORKSHOP_URL = "https://steamcommunity.com/sharedfiles/filedetails/?id=3853257361"

local function GetClientPlatformKind()
    local plat = rawget(G, "PLATFORM")
    local arch = rawget(G, "APP_ARCHITECTURE")
    if plat == "OSX_STEAM" or plat == "OSX_APP" then
        return "osx"
    end
    if arch == "x32" then
        return "x32"
    end
    if plat == "LINUX_STEAM" then
        return "linux_native"
    end
    if rawget(G, "IS_STEAM_DECK") == true then
        return "steam_deck"
    end
    return "win_or_proton"
end

local SHOW_MENU_BADGE = GetModConfigData("show_menu_badge")
if SHOW_MENU_BADGE == nil then SHOW_MENU_BADGE = true end

local JIT_ENABLED = GetModConfigData("jit_enabled")
if JIT_ENABLED == nil then JIT_ENABLED = true end

local LOG_STATUS = GetModConfigData("log_status")
if LOG_STATUS == nil then LOG_STATUS = true end

-- Detect UI language safely (EN / ZH / ZHT / KO to match modinfo.lua)
local function GetLang()
    local loc = G.LOC and G.LOC.GetLocaleCode and G.LOC.GetLocaleCode() or ""
    if loc == "" then
        loc = G.LanguageTranslator and G.LanguageTranslator.defaultlang or ""
    end
    if loc == "zh" or loc == "zhr" then
        return 2
    elseif loc == "zht" then
        return 3
    elseif loc == "ko" then
        return 4
    end
    return 1
end

local function L(en, zh, zht, ko)
    local lang = GetLang()
    if lang == 2 then return zh end
    if lang == 3 then return zht or zh end
    if lang == 4 then return ko or en end
    return en
end

local function GetStarveJIT()
    local sj = rawget(G, "starvejit")
    if type(sj) == "table" and sj.version ~= nil then
        return sj
    end
    return nil
end

local function ParseSemver(ver_str)
    if type(ver_str) ~= "string" then return nil end
    return ver_str:match("(%d+%.%d+%.%d+)")
end

-- Steam and the native installer update independently. Never offer a downgrade.
local function IsOlder(installed, target)
    if not installed or not target then return false end
    local a, b = installed:gmatch("%d+"), target:gmatch("%d+")
    for i = 1, 3 do
        local x, y = G.tonumber(a()), G.tonumber(b())
        if x ~= y then return x < y end
    end
    return false
end

local function GetStatusSummary()
    local sj = GetStarveJIT()
    local app_build = rawget(G, "APP_VERSION") and tostring(rawget(G, "APP_VERSION")) or "unknown"
    local plat_kind = GetClientPlatformKind()
    if not sj then
        return {
            active = false,
            version = nil,
            semver = nil,
            update_needed = false,
            conflict_dlls = nil,
            os = nil,
            arch = nil,
            jit_on = false,
            app_build = app_build,
            build_match = IsSupportedBuild(app_build),
            plat_kind = plat_kind,
        }
    end
    local ok, jit_on = pcall(sj.status)
    local ver_str = tostring(sj.version or "StarveJIT")
    local semver = ParseSemver(ver_str)
    local update_needed = IsOlder(semver, ParseSemver(COMPANION_VER))
    local conflict_dlls = type(sj.conflict_dlls) == "string" and sj.conflict_dlls ~= "" and sj.conflict_dlls or nil
    return {
        active = true,
        version = ver_str,
        semver = semver,
        update_needed = update_needed,
        conflict_dlls = conflict_dlls,
        os = tostring(sj.os or "?"),
        arch = tostring(sj.arch or "?"),
        jit_on = ok and (jit_on == true) or false,
        app_build = app_build,
        build_match = true,
        plat_kind = plat_kind,
    }
end

-- Apply configured JIT mode when StarveJIT is active.
-- StarveJIT initializes JIT ON unless disabled via STARVEJIT_DST_JIT=0;
-- only call sj.off() when "Interpreter Only" is selected so env overrides
-- are never clobbered back on.
do
    local sj = GetStarveJIT()
    if sj and (not JIT_ENABLED) and type(sj.off) == "function" then
        pcall(sj.off)
    end

    if LOG_STATUS then
        local st = GetStatusSummary()
        if st.active then
            print(string.format(
                "[StarveJIT] Active: %s (%s/%s, JIT=%s, DST build=%s, companion=%s)%s",
                st.version, st.os, st.arch, st.jit_on and "ON" or "OFF", st.app_build, COMPANION_VER,
                st.update_needed and (" [Update available: v" .. COMPANION_VER .. "]") or ""
            ))
            if st.conflict_dlls then
                print("[StarveJIT] WARNING: Conflicting proxy DLL(s) detected in bin64: " .. st.conflict_dlls)
            end
        else
            print(string.format(
                "[StarveJIT] Not active (DST build=%s, target=%s). Download installer: %s",
                st.app_build, TARGET_DST_BUILD, RELEASES_URL
            ))
        end
    end
end

-- Expose a strict.lua-safe console helper: StarveJITStatus()
rawset(G, "StarveJITStatus", function()
    local st = GetStatusSummary()
    if st.active then
        local msg = string.format(
            "[StarveJIT] %s (%s/%s) | JIT: %s | DST Build: %s | Companion: %s",
            st.version, st.os, st.arch, st.jit_on and "ON" or "OFF", st.app_build, COMPANION_VER
        )
        print(msg)
        return msg
    else
        local msg = string.format(
            "[StarveJIT] Not installed / bypassed | DST Build: %s (target: %s)",
            st.app_build, TARGET_DST_BUILD
        )
        print(msg)
        return msg
    end
end)

-- Only the automatic prompt is dismissed. The version text stays clickable.
local HIDE_PROMPT_KEY = "starvejit_hide_install_prompt"
local promptHandled = false

local function AddStatusText(screen, st)
    local TextButton = G.require("widgets/textbutton")
    local build = screen.build_number
    local label
    if st.active then
        label = st.version
        if st.conflict_dlls then
            label = label .. L(" (DLL Conflict!)", "（DLL 冲突！）", "（DLL 衝突！）", " (DLL 충돌!)")
        elseif st.update_needed then
            label = label .. L(" (Update)", "（可更新）", "（可更新）", " (업데이트)")
        elseif not st.jit_on then
            label = label .. " (JIT OFF)"
        end
    elseif st.plat_kind == "osx" then
        label = L("StarveJIT (Unsupported OS)", "StarveJIT（不支持 macOS）",
            "StarveJIT（不支援 macOS）", "StarveJIT (macOS 미지원)")
    elseif st.plat_kind == "x32" then
        label = L("StarveJIT (Use 64-bit)", "StarveJIT（请用 64 位）",
            "StarveJIT（請用 64 位元）", "StarveJIT (64비트 필요)")
    elseif st.build_match then
        label = L("Install StarveJIT", "安装 StarveJIT", "安裝 StarveJIT", "StarveJIT 설치")
    else
        label = L("StarveJIT (Patch pending)", "StarveJIT（等待适配）",
            "StarveJIT（等待適配）", "StarveJIT (패치 대기 중)")
    end

    -- Reuse the game's localized two-line build string and its right edge.
    -- TextButton provides a transparent click target with no extra artwork.
    local btn = screen.fixed_root:AddChild(TextButton("StarveJITStatus"))
    btn:SetFont(build and build.font or G.BODYTEXTFONT)
    btn:SetTextSize(18)
    btn:SetTextColour(build and build:GetColour() or G.UICOLOURS.GOLD_UNIMPORTANT)
    btn:SetTextFocusColour(G.UICOLOURS.GOLD_SELECTED)
    btn:SetText(build and (build:GetString() .. "  ·  " .. label) or label)
    btn.text:SetHAlign(G.ANCHOR_RIGHT)
    if build then
        local x, y = build:GetPositionXYZ()
        local w, h = build:GetRegionSize()
        local width = G.math.max(w, (btn.text:GetRegionSize()))
        btn.text:SetRegionSize(width, h)
        btn.image:SetSize(width, h)
        btn:SetPosition(x + (w - width) / 2, y, 0)
        build:Hide()
    else
        btn:SetPosition(G.RESOLUTION_X / 2 - 25 - btn.text:GetRegionSize() / 2,
            -G.RESOLUTION_Y / 2 + 20, 0)
    end
    return btn
end

-- Wait for the main menu to be on top. Never cover a game dialog or interrupt
-- a player who has already moved to another screen during the preference read.
local function OfferInstall(screen, show)
    local previous = screen.OnBecomeActive
    screen.OnBecomeActive = function(self, ...)
        previous(self, ...)
        if promptHandled then return end
        self.inst:DoTaskInTime(0.5, function()
            if promptHandled or G.TheFrontEnd:GetActiveScreen() ~= self then return end
            G.TheSim:GetPersistentString(HIDE_PROMPT_KEY, function(ok, value)
                if ok and value == "1" then promptHandled = true end
                if promptHandled or G.TheFrontEnd:GetActiveScreen() ~= self then return end
                show(true)
            end)
        end)
    end
end

if SHOW_MENU_BADGE then
    AddClassPostConstruct("screens/redux/multiplayermainscreen", function(self)
        if not self or not self.fixed_root then
            return
        end

        local ok_pd, PopupDialogScreen = pcall(G.require, "screens/redux/popupdialog")
        local st = GetStatusSummary()
        local btn = AddStatusText(self, st)

        local function ShowDialog(automatic)
            if not ok_pd or not PopupDialogScreen or not G.TheFrontEnd then
                print("[StarveJIT] Menu unavailable. " .. RELEASES_URL)
                return
            end

            promptHandled = true
            local cur = GetStatusSummary()
            local title
            local body
            local primary_text
            local primary_url

            if cur.active and cur.conflict_dlls then
                title = L(
                    "StarveJIT — Conflicting DLL in bin64",
                    "StarveJIT — 检测到 bin64 冲突注入 DLL",
                    "StarveJIT — 偵測到 bin64 衝突注入 DLL",
                    "StarveJIT — bin64 충돌 DLL 감지"
                )
                body = string.format(L(
                    "Detected conflicting third-party proxy DLL(s) in <DST>/bin64/:\n%s\n\n"
                    .. "Old 240FPS / HyperSmooth (dinput8.dll) or residual LuaJIT2 (winmm.dll / Injector.dll) hooks stock Lua 5.1 internals and causes crashes.\n"
                    .. "StarveJIT bypassed colliding C++ hooks, but you MUST quit DST and remove the above DLL(s) from bin64/ for stability.\n"
                    .. "(Tip: Workshop 'DST Animation Tween' 3844633071 is supported.)",
                    "在游戏目录 bin64 下检测到冲突的第三方注入文件：\n%s\n\n"
                    .. "旧版 240 补帧 / HyperSmooth（dinput8.dll）或残留的 LuaJIT2（winmm.dll / Injector.dll）会强行读写原版 Lua 5.1 内存结构导致游戏闪退。\n"
                    .. "StarveJIT 已自动避让底层 C++ 钩子，但请先退出游戏并移走 bin64 下的上述文件以彻底消除闪退！\n"
                    .. "（提示：如需动画补帧，可搭配创意工坊《DST动画补帧》3844633071 使用。）",
                    "在遊戲目錄 bin64 下偵測到衝突的第三方注入檔案：\n%s\n\n"
                    .. "舊版 240 補幀 / HyperSmooth（dinput8.dll）或殘留的 LuaJIT2（winmm.dll / Injector.dll）會讀寫原版 Lua 5.1 記憶體結構導致閃退。\n"
                    .. "請先退出遊戲並移除 bin64 下的上述檔案以徹底消除閃退！（如需補幀可搭配工作坊《DST動畫補幀》3844633071。）",
                    "게임 폴더 bin64에서 충돌하는 프록시 DLL이 감지되었습니다:\n%s\n\n"
                    .. "구버전 240FPS / HyperSmooth (dinput8.dll) 또는 잔여 LuaJIT2 (winmm.dll / Injector.dll) 파일은 크래시를 유발합니다.\n"
                    .. "게임을 종료하고 bin64에서 위 파일을 제거한 뒤 다시 실행해 주세요."
                ), cur.conflict_dlls)
                primary_text = L("GitHub FAQ", "查看说明", "查看說明", "안내 보기")
                primary_url = GITHUB_URL
            elseif cur.active and not cur.update_needed then
                title = cur.version
                body = string.format(L(
                    "Engine active (%s / %s)\nClient JIT: %s   ·   DST build: %s\nWorkshop companion: v%s\n\nTo uninstall: quit DST and run uninstall_windows.bat (Proton: bash uninstall_proton.sh), or remove dbghelp.dll & StarveJIT/ from bin64/.",
                    "引擎已生效（%s / %s）\n客户端 JIT：%s   ·   游戏版本：%s\n创意工坊伴生模组：v%s\n\n卸载：退出游戏运行 uninstall_windows.bat（Proton 运行 bash uninstall_proton.sh），或在 Steam「浏览本地文件」进入 bin64 删除 dbghelp.dll 与 StarveJIT 文件夹。",
                    "引擎已生效（%s / %s）\n用戶端 JIT：%s   ·   遊戲版本：%s\n工作坊伴生模組：v%s\n\n移除：退出遊戲執行 uninstall_windows.bat（Proton 執行 bash uninstall_proton.sh），或於 Steam「瀏覽本機檔案」進入 bin64 刪除 dbghelp.dll 與 StarveJIT 資料夾。",
                    "엔진 활성화 (%s / %s)\n클라이언트 JIT: %s   ·   DST 빌드: %s\n창작마당 보조 모드: v%s\n\n제거: 게임 종료 후 uninstall_windows.bat (Proton: bash uninstall_proton.sh) 실행 또는 bin64에서 dbghelp.dll 및 StarveJIT 폴더 삭제."
                ), cur.os, cur.arch, cur.jit_on and "ON" or "OFF", cur.app_build, COMPANION_VER)
                primary_text = L("GitHub Page", "访问 GitHub", "前往 GitHub", "GitHub 페이지")
                primary_url = GITHUB_URL
            elseif cur.plat_kind == "osx" then
                title = L(
                    "StarveJIT — Unsupported Platform (macOS)",
                    "StarveJIT — 暂不支持 macOS 客户端",
                    "StarveJIT — 暫不支援 macOS 用戶端",
                    "StarveJIT — macOS 미지원"
                )
                body = L(
                    "StarveJIT currently supports 64-bit Windows, Linux / Steam Deck (via Steam Proton), and Linux / Windows Dedicated Servers.\n\nYour macOS client will continue running safely on stock Lua 5.1.",
                    "StarveJIT 目前支持 64 位 Windows、Linux / Steam Deck（通过 Steam Proton）客户端，以及 Linux / Windows 专用服务器，暂不支持 macOS 客户端。\n\n当前游戏将继续安全地以原版引擎运行。",
                    "StarveJIT 目前支援 64 位元 Windows、Linux / Steam Deck（透過 Steam Proton）用戶端，以及 Linux / Windows 專用伺服器，暫不支援 macOS。\n\n目前遊戲將繼續安全地以原版引擎執行。",
                    "StarveJIT는 현재 64비트 Windows, Linux / Steam Deck (Steam Proton) 및 전용 서버만 지원하며 macOS 클라이언트는 지원하지 않습니다.\n\n기본 엔진으로 안전하게 실행됩니다."
                )
                primary_text = L("GitHub Page", "访问 GitHub", "前往 GitHub", "GitHub 페이지")
                primary_url = GITHUB_URL
            elseif cur.plat_kind == "x32" then
                title = L(
                    "StarveJIT — 64-bit DST Required",
                    "StarveJIT — 请使用 64 位客户端启动",
                    "StarveJIT — 請使用 64 位元用戶端啟動",
                    "StarveJIT — 64비트 클라이언트 필요"
                )
                body = L(
                    "You are running the 32-bit DST client (bin/).\n\nStarveJIT requires 64-bit DST (bin64/). Quit the game, launch 64-bit Don't Starve Together from Steam, and run the StarveJIT installer if you haven't yet.",
                    "当前正在运行 32 位客户端（bin/）。\n\nStarveJIT 仅支持 64 位版（bin64/）：请退出游戏，在 Steam 中以默认 64 位模式启动《饥荒联机版》（若尚未安装引擎，请按安装说明执行一次安装命令）。",
                    "目前正在執行 32 位元用戶端（bin/）。\n\nStarveJIT 僅支援 64 位元版（bin64/）：請退出遊戲，於 Steam 以預設 64 位元模式啟動《Don't Starve Together》。",
                    "현재 32비트 클라이언트(bin/)로 실행 중입니다.\n\nStarveJIT는 64비트(bin64/) 전용입니다. 게임을 종료하고 Steam에서 64비트 모드로 실행해 주세요."
                )
                primary_text = L("Install Guide", "查看安装说明", "查看安裝說明", "설치 안내")
                primary_url = WORKSHOP_URL
            elseif not cur.build_match then
                title = L(
                    "StarveJIT — Waiting for Build Update",
                    "StarveJIT — 等待适配新版本",
                    "StarveJIT — 等待適配新版本",
                    "StarveJIT — 빌드 업데이트 대기 중"
                )
                body = L(
                    string.format(
                        "Your DST client is Build %s, while this StarveJIT release supports builds %s.\n\n"
                        .. "For safety, StarveJIT automatically bypassed injection and fell back to stock Lua 5.1.\n"
                        .. "Check the Releases page for an update matching Build %s.",
                        cur.app_build, TARGET_DST_BUILD, cur.app_build
                    ),
                    string.format(
                        "当前游戏版本为 Build %s，本版 StarveJIT 适配目标为 Build %s。\n\n"
                        .. "为确保稳定，StarveJIT 已自动安全跳过注入并回落至原版引擎。\n"
                        .. "请点击下方按钮查看是否已发布适配 Build %s 的新版安装包。",
                        cur.app_build, TARGET_DST_BUILD, cur.app_build
                    ),
                    string.format(
                        "目前遊戲版本為 Build %s，本版 StarveJIT 適配目標為 Build %s。\n\n"
                        .. "為確保穩定，StarveJIT 已自動安全跳過注入並回退至原版引擎。\n"
                        .. "請點擊下方按鈕查看是否已發布適配 Build %s 的新版安裝包。",
                        cur.app_build, TARGET_DST_BUILD, cur.app_build
                    ),
                    string.format(
                        "현재 DST 빌드는 %s이며, 이 StarveJIT 릴리스는 빌드 %s용입니다.\n\n"
                        .. "안전을 위해 StarveJIT가 자동으로 비활성화되고 기본 Lua 5.1로 실행되었습니다.\n"
                        .. "빌드 %s 대응 업데이트가 릴리스되었는지 확인해 주세요.",
                        cur.app_build, TARGET_DST_BUILD, cur.app_build
                    )
                )
                primary_text = L("Check Releases", "查看新版发布", "查看新版發布", "릴리스 확인")
                primary_url = RELEASES_URL
            elseif cur.plat_kind == "linux_native" then
                title = L(
                    "StarveJIT — Enable Steam Proton on Linux",
                    "StarveJIT — Linux 客户端请启用 Proton",
                    "StarveJIT — Linux 用戶端請啟用 Proton",
                    "StarveJIT — Linux Proton 활성화 필요"
                )
                body = L(
                    "You are running the native Linux client. On Linux / Steam Deck, StarveJIT runs the 64-bit client via Steam Proton:\n"
                    .. "1. Quit DST → Steam Library → Right-click DST → Properties → Compatibility → Force Steam Play (Proton), launch once & quit.\n"
                    .. "2. Click 'Install Guide' below to copy & run the 1-line Proton installer in your terminal.",
                    "当前运行的是原生 Linux 客户端。Linux / Steam Deck 客户端需通过 Steam Proton 运行 64 位版：\n"
                    .. "1. 退出游戏 → Steam 库右键饥荒 → 属性 → 兼容性 → 勾选强制使用 Proton，启动一次游戏并退出\n"
                    .. "2. 点击下方「安装说明」复制 Proton 一行安装命令在终端执行，再启动游戏即可",
                    "目前執行的是原生 Linux 用戶端。Linux / Steam Deck 需透過 Steam Proton 執行 64 位元版：\n"
                    .. "1. 退出遊戲 → Steam 右鍵遊戲 → 內容 → 相容性 → 勾選強制使用 Proton，啟動一次並退出\n"
                    .. "2. 點擊下方「安裝說明」複製 Proton 一行安裝指令於終端機執行，再啟動遊戲即可",
                    "현재 네이티브 Linux 클라이언트입니다. Linux / Steam Deck에서는 Steam Proton이 필요합니다:\n"
                    .. "1. 게임 종료 → Steam 속성 → 호환성 → Proton 강제 사용 체크 후 1회 실행 및 종료\n"
                    .. "2. 아래 '설치 안내'에서 Proton 한 줄 설치 명령어를 복사해 터미널에서 실행하세요."
                )
                primary_text = L("Install Guide", "查看安装说明", "查看安裝說明", "설치 안내")
                primary_url = WORKSHOP_URL
            else
                if cur.update_needed then
                    title = L("StarveJIT Update", "StarveJIT 可更新", "StarveJIT 可更新", "StarveJIT 업데이트")
                    body = string.format(L(
                        "Engine: %s   ·   Workshop: v%s",
                        "当前引擎：%s   ·   伴生模组：v%s",
                        "目前引擎：%s   ·   伴生模組：v%s",
                        "엔진: %s   ·   보조 모드: v%s"
                    ), cur.version, COMPANION_VER)
                else
                    title = L("StarveJIT Setup", "StarveJIT 安装 / 更新指引", "StarveJIT 安裝 / 更新指引", "StarveJIT 설치 / 업데이트 안내")
                    body = L(
                        "Companion mod is enabled, but the matching StarveJIT engine is not active (run once after subscribing or updating).",
                        "伴生模组已启用，尚未加载适配当前版本的 StarveJIT 引擎（首次安装或更新后需执行一次）。",
                        "伴生模組已啟用，尚未載入適配目前版本的 StarveJIT 引擎（首次安裝或更新後需執行一次）。",
                        "보조 모드가 켜져 있으나 현재 버전의 StarveJIT 엔진이 활성화되지 않았습니다."
                    )
                end
                if cur.plat_kind == "steam_deck" then
                    body = body .. "\n\n" .. L(
                        "Quit DST and switch to Desktop Mode:\n"
                        .. "• Recommended: Click 'Install Guide' below, copy the 1-line Proton command, and run it in Konsole.\n"
                        .. "• Or in Steam: Manage → Browse local files → step up to steamapps/workshop/content/322330/3853257361 and run bash install_proton.sh.",
                        "请退出游戏并切到桌面模式：\n"
                        .. "• 一行命令（推荐，免找目录）：点击下方「查看安装命令」复制 Proton 安装命令，在终端（Konsole）粘贴回车\n"
                        .. "• 本地脚本：Steam 右键饥荒 → 管理 → 浏览本地文件 → 退回上级 steamapps/workshop/content/322330/3853257361 运行 bash install_proton.sh",
                        "請退出遊戲並切至桌面模式：\n"
                        .. "• 一行指令（推薦，免找目錄）：點擊下方「查看安裝指令」複製 Proton 安裝指令，於終端機（Konsole）貼上執行\n"
                        .. "• 本機腳本：Steam 右鍵遊戲 → 管理 → 瀏覽本機檔案 → 上層 steamapps/workshop/content/322330/3853257361 執行 bash install_proton.sh",
                        "게임을 종료하고 데스크톱 모드로 전환하세요:\n"
                        .. "• 추천: 아래 '설치 안내'에서 Proton 한 줄 명령어를 복사해 Konsole에서 실행\n"
                        .. "• 로컬 스크립트: Steam 로컬 파일 탐색 → 상위 steamapps/workshop/content/322330/3853257361에서 bash install_proton.sh 실행"
                    )
                else
                    body = body .. "\n\n" .. L(
                        "Quit DST first, then install or update with zero path hunting:\n"
                        .. "• One-line auto installer (Recommended): Click 'Install Guide' below to copy the 1-line command for Windows PowerShell or Linux Proton terminal.\n"
                        .. "• Local script: In Steam, right-click DST → Manage → Browse local files → step up to steamapps/workshop/content/322330/3853257361 and run install_windows.bat (Proton: bash install_proton.sh).",
                        "请先退出游戏，任选一种方式完成安装或覆盖更新：\n"
                        .. "• 一行命令自动安装（推荐，免找目录）：点击下方「查看安装命令」，复制对应的一行命令到 Windows PowerShell（或 Linux Proton 终端）粘贴回车\n"
                        .. "• 从 Steam 快捷打开目录：Steam 库右键饥荒 → 管理 → 浏览本地文件 → 点地址栏 steamapps 进入 workshop/content/322330/3853257361，运行 install_windows.bat（Proton 运行 bash install_proton.sh）",
                        "請先退出遊戲，任選一種方式完成安裝或覆蓋更新：\n"
                        .. "• 一行指令自動安裝（推薦，免找目錄）：點擊下方「查看安裝指令」，複製對應指令至 Windows PowerShell（或 Linux Proton 終端機）貼上執行\n"
                        .. "• 從 Steam 快捷開啟目錄：Steam 右鍵遊戲 → 管理 → 瀏覽本機檔案 → 點網址列 steamapps 進入 workshop/content/322330/3853257361，執行 install_windows.bat（Proton 執行 bash install_proton.sh）",
                        "게임을 먼저 종료한 뒤 아래 방법 중 하나로 설치/업데이트하세요:\n"
                        .. "• 한 줄 자동 설치 (추천): 아래 '설치 안내'를 눌러 Windows PowerShell 또는 Linux Proton 터미널용 한 줄 명령어를 복사해 실행\n"
                        .. "• Steam 폴더 바로가기: Steam에서 DST 우클릭 → 관리 → 로컬 파일 탐색 → 상위 steamapps/workshop/content/322330/3853257361에서 install_windows.bat (Proton: bash install_proton.sh) 실행"
                    )
                end
                primary_text = L("Install Guide", "查看安装命令", "查看安裝指令", "설치 안내")
                primary_url = WORKSHOP_URL
            end

            local popup
            local buttons = {
                {
                    text = primary_text,
                    cb = function()
                        -- Steam may silently ignore the request if the overlay is off.
                        local ok, result = pcall(rawget(G, "VisitURL"), primary_url)
                        local hint = ok and result ~= false
                            and L("If nothing opened, visit", "若未跳转，请用浏览器打开", "若未跳轉，請用瀏覽器開啟", "열리지 않으면 브라우저에서 여세요")
                            or L("Open in your browser", "请用浏览器打开", "請用瀏覽器開啟", "브라우저에서 여세요")
                        popup.dialog.body:SetString(body .. "\n" .. hint .. "\n" .. primary_url)
                    end,
                },
            }
            if automatic then
                buttons[#buttons + 1] = {
                    text = L("Don't show again", "不再显示", "不再顯示", "다시 보지 않기"),
                    cb = function()
                        G.TheSim:SetPersistentString(HIDE_PROMPT_KEY, "1", false)
                        G.TheFrontEnd:PopScreen()
                    end,
                }
            end
            buttons[#buttons + 1] = {
                text = L("Close", "关闭", "關閉", "닫기"),
                cb = function() G.TheFrontEnd:PopScreen() end,
            }

            popup = PopupDialogScreen(title, body, buttons, automatic and 235 or nil, "bigger", "dark_wide")
            G.TheFrontEnd:PushScreen(popup)
        end

        btn:SetOnClick(function() ShowDialog(false) end)
        if st.conflict_dlls and not promptHandled then
            local previous = self.OnBecomeActive
            self.OnBecomeActive = function(scr, ...)
                previous(scr, ...)
                if promptHandled then return end
                scr.inst:DoTaskInTime(0.5, function()
                    if promptHandled or G.TheFrontEnd:GetActiveScreen() ~= scr then return end
                    ShowDialog(false)
                end)
            end
        elseif not st.active and st.plat_kind ~= "osx" and (st.build_match or st.plat_kind == "x32" or st.plat_kind == "linux_native") and not promptHandled then
            OfferInstall(self, ShowDialog)
        end
        self.starvejit_badge = btn
    end)
end
