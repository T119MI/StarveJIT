# 已实测支持的加密与混淆模组清单

[English Version Below](#verified-encrypted--obfuscated-mods-english)

StarveJIT 以《饥荒联机版》自带的官方 **PUC-Rio Lua 5.1** 行为为唯一兼容基准，**无需开启任何特殊环境变量或兼容模式**即可直接加载并 JIT 加速各类加密、混淆与自定义虚拟机（VM）保护模组。

## 已实测加密 / 混淆模组列表

以下包含加密字节码、自定义虚拟机保护、反调试探测或代码混淆的创意工坊模组均已在 StarveJIT 下通过实机或专项回归测试：

| 模组名称 | 创意工坊 ID / 链接 | 作用范围 | 加密 / 混淆与环境探测特征 | 验证方式 |
| --- | --- | --- | --- | --- |
| **【登仙】** (*Dengxian*) | [`3235319974`](https://steamcommunity.com/sharedfiles/filedetails/?id=3235319974) | 服务端 + 客户端 | 自定义字节码虚拟机 + 外部二进制加密数据块（`modmain0.lua` / `modworldgenmain0.lua` 及加密生物 AI 脚本，共注册 1,437 个 `xd_*` 对象） | Linux 专服 + Windows / Proton 64 位客户端实机联机（含与《行为排队论》混装测试） |
| **能力勋章** (*Functional Medal*) | [`1909182187`](https://steamcommunity.com/sharedfiles/filedetails/?id=1909182187) | 服务端 + 客户端 | 核心神秘模块（单行 743 KB `medal_mysterious.lua`）与皮肤/兑换模块采用十进制转义字节流 `loadstring` + 常量表混淆虚拟机 | 服务端 + 客户端实机加载与运行时一致性验证 |
| **【璇儿】Xuaner** | [`3014076942`](https://steamcommunity.com/sharedfiles/filedetails/?id=3014076942) | 服务端 + 客户端 | 流式分块 `load(reader)` 动态解密器 + 空流前瞻读取次数校验（`STARVEJIT-3J`）+ 自定义虚拟机混淆（角色 `moyuxuanli` 及 208 个 Prefab） | Linux 专服 + Windows 64 位专服 + Steam 64 位客户端实机联机 + 自动化回归测试 |
| **信息卡片** (*Info Card*) | [`3783735406`](https://steamcommunity.com/sharedfiles/filedetails/?id=3783735406) | 服务端 + 客户端 | Chilla-VM 反篡改虚拟机，含深度尾调用栈探测（`LUAI_MAXCALLS` `cx:s0101`）与 `debug.sethook` 调用钩子反调试校验（`cx:d`） | 尾调用深度与调用钩子热编译抑制回归测试 + 实机加载验证 |
| **五彩助手** (*Colorful Helper*) | [`2845329337`](https://steamcommunity.com/sharedfiles/filedetails/?id=2845329337) | 客户端 | Prometheus 虚拟机混淆，强校验 Windows `MSVCR90` 超长十进制浮点字面量舍入结果（`STARVEJIT-62`）与原版无符号 `_G.bit` 环境 | 原生 Windows 11 64 位 Steam 客户端实机进世界验证（Tier-1 MJIT 编译 1,138 个函数，0 报错） |
| **丰饶秘境** (*Harvest Mysterious Realm*) | 创意工坊加密内容模组 | 服务端 + 客户端 | 多项式分块动态解密虚拟机（`poly_block` 64 位常量池运算，对 Win64 `> 2 GiB` 高地址 JIT 常量融合零容忍） | Win64 高地址 JIT 代码生成与运行时解密验证 |
| **更多物品堆叠** (*More Items Stack*) | [`3007715893`](https://steamcommunity.com/sharedfiles/filedetails/?id=3007715893) | 服务端 + 客户端 | 内置自实现 `bit32` 位运算与虚拟机混淆模块（`main/lantu.lua`） | 服务端 + 客户端加载与功能验证 |
| **冰冰羊的模组运行库** (*BBGOAT Utils*) | [`3750536829`](https://steamcommunity.com/sharedfiles/filedetails/?id=3750536829) | 客户端 / 前置库 | 单行 120 KB 字符串编码混淆库（`BBGOAT_util.lua`）及 `debug.getupvalue` / LuaJIT 环境探测 | Lua 5.1 隐身环境与 Upvalue 探测一致性回归测试 + 客户端加载验证 |
| **Simple Health Bar DST**（简易血条） | [`1207269058`](https://steamcommunity.com/sharedfiles/filedetails/?id=1207269058) | 服务端 + 客户端 | 全量标识符混淆与单行压缩脚本（`dycguis.lua` / `dychealthbar.lua`），高频跨 C/Lua 侧迹（Side-Trace）调用 | 战斗 HUD 实机渲染与 Trace JIT 侧迹槽位回归验证 |

> **遇到尚未收录或无法正常加载的加密模组？**  
> 欢迎在 [GitHub Issues](https://github.com/f1sherb0y/StarveJIT/issues) 提交模组的创意工坊链接或报错日志。StarveJIT 将任何与饥荒原版 Lua 5.1 的行为差异（包括混淆器与反篡改脚本探测的底层细节）均视为需要修复的兼容性问题。

## 为什么 StarveJIT 能直接兼容各类加密方案？

除上述已实测清单外，采用同类保护技术的其他加密模组通常也可开箱即用：

1. **原生 PUC-Rio Lua 5.1 `\x1bLuaQ` 字节码与反反编译支持**：内置完整的 `.luac` 转译器与 `string.dump()` 发射器（`vm/src/sj_luac51.c`），支持 32/64 位 `size_t`、剥离调试符号、超长跳转岛（Jump-Island）及常见反反编译器变形字节码，同时在 DST 进程内严格遵循 Klei 默认的预编译块沙箱策略。
2. **零 LuaJIT 特征泄漏（隐身模式）**：`_VERSION == "Lua 5.1"`，全局 `_G`、`package.loaded` 与 `package.preload` 中**零 `jit` / `jit.*` / `ffi` / LuaJIT 有符号 `bit` 泄漏**（保留饥荒原版无符号 `Luna<Bit>`），不会触发模组的反 LuaJIT 环境报错或分支误判。
3. **反篡改探针级运行时对齐**：严格对齐原版 Lua 5.1 的 `load(reader)` 空流前瞻读取次数、`debug.sethook` 调用钩子计数、`LUAI_MAXCALLS = 20,000` 尾调用深度、`LUAI_MAXCCALLS = 200` C 调用栈溢出保护、250 寄存器满帧、222 万+ 扩展常量池以及未知 `\c` 转义字符语义。
4. **Windows `MSVCR90` 字面量与 Klei VFS 虚拟路径完全一致**：纯 C 自包含复现 VS2008 `MSVCR90` `strtod` 超长十进制浮点舍入（消除 Prometheus 等混淆器常量解码偏差），并将 `dofile` / `loadfile` / `package.loaders` 完整接入 Klei 原生 VFS 虚拟文件系统。

---

## Verified Encrypted & Obfuscated Mods (English)

StarveJIT treats DST's shipped **PUC-Rio Lua 5.1** engine as its behavioral oracle and runs encrypted, VM-obfuscated, and anti-tamper Workshop mods **out of the box with no extra flags required**.

### Tested Encrypted & Obfuscated Workshop Mods

| Mod Name | Workshop ID / Link | Scope | Encryption / Obfuscation & Anti-Tamper Profile | Verification Coverage |
| --- | --- | --- | --- | --- |
| **Dengxian (【登仙】)** | [`3235319974`](https://steamcommunity.com/sharedfiles/filedetails/?id=3235319974) | Server + Client | Custom bytecode VM + external binary-encrypted payloads (`modmain0.lua`, `modworldgenmain0.lua`, encrypted AI brains; registers 1,437 `xd_*` prefabs/objects) | Live Linux Dedicated Server + Win64 / Proton Client multiplayer (co-loaded with *ActionQueue Neo*) |
| **Functional Medal (能力勋章)** | [`1909182187`](https://steamcommunity.com/sharedfiles/filedetails/?id=1909182187) | Server + Client | Decimal-escaped byte-stream `loadstring` + constant-table VM obfuscation across mysterious/skin/CDK modules (`743 KB` single-line `medal_mysterious.lua`) | Live Server + Client loading & runtime parity verification |
| **Xuan'er (【璇儿】)** | [`3014076942`](https://steamcommunity.com/sharedfiles/filedetails/?id=3014076942) | Server + Client | Chunked streaming `load(reader)` decryptor + empty-stream lookahead call-count probe (`STARVEJIT-3J`) + custom VM obfuscator (character `moyuxuanli` + 208 prefabs) | Live Linux Server + Win64 Server + Steam x64 Client multiplayer & automated regression suite |
| **Info Card (信息卡片)** | [`3783735406`](https://steamcommunity.com/sharedfiles/filedetails/?id=3783735406) | Server + Client | Chilla-VM anti-tamper dispatcher probing `LUAI_MAXCALLS` tail-call depth (`cx:s0101`) and `debug.sethook` call-hook execution counts (`cx:d`) | Conformance regression suite (`test_encrypted_mod_quirks.lua`) + live mod loading |
| **Colorful Helper (五彩助手)** | [`2845329337`](https://steamcommunity.com/sharedfiles/filedetails/?id=2845329337) | Client | Prometheus VM obfuscation sensitive to Win64 `MSVCR90` `>= 16`-digit decimal float tie-breaking (`STARVEJIT-62`) and unsigned `_G.bit` parity | Native Windows 11 x64 Steam Client live in-world verification (1,138 Tier-1 MJIT functions compiled, `0` errors) |
| **Harvest Mysterious Realm (丰饶秘境)** | Workshop encrypted content mod | Server + Client | Polynomial block decryptor (`poly_block` 64-bit constant-pool arithmetic sensitive to Win64 `> 2 GiB` high-VA JIT constant fusion) | Win64 high-VA JIT codegen & live runtime decryption verification |
| **More Items Stack (更多物品堆叠)** | [`3007715893`](https://steamcommunity.com/sharedfiles/filedetails/?id=3007715893) | Server + Client | Custom `bit32` arithmetic & VM-obfuscated module (`main/lantu.lua`) | Server + Client loading & gameplay verification |
| **BBGOAT Utils (冰冰羊的模组运行库)** | [`3750536829`](https://steamcommunity.com/sharedfiles/filedetails/?id=3750536829) | Client / Shared Lib | 120 KB single-line string-encoded VM utility (`BBGOAT_util.lua`) + `debug.getupvalue` / runtime environment probing | Stealth Lua 5.1 surface & upvalue parity suite + client verification |
| **Simple Health Bar DST** | [`1207269058`](https://steamcommunity.com/sharedfiles/filedetails/?id=1207269058) | Server + Client | Full identifier-mangled & minified scripts (`dycguis.lua` / `dychealthbar.lua`) exercising hot cross-C/Lua side-trace slot materialization (`STARVEJIT-3C`) | Combat HUD live rendering & Trace JIT side-trace regression tests |

If you encounter any encrypted or obfuscated Workshop mod that behaves differently from Vanilla DST, please open an issue at [GitHub Issues](https://github.com/f1sherb0y/StarveJIT/issues) with the Workshop ID and error log.
