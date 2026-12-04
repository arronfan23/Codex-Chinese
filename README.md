<div align="center">

<img src="docs/images/banner.png" alt="Codex-Chinese" width="100%">

<br>

[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/Platform-Windows%2010%2F11-0078D6.svg)]()
[![macOS](https://img.shields.io/badge/macOS-13%2B-black?logo=apple)](https://github.com/arronfan23/Codex-Chinese-macOS)
[![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE.svg)]()
[![Release](https://img.shields.io/github/v/release/arronfan23/Codex-Chinese?color=10D97E)](https://github.com/arronfan23/Codex-Chinese/releases/latest)
[![Stars](https://img.shields.io/github/stars/arronfan23/Codex-Chinese?style=social)](https://github.com/arronfan23/Codex-Chinese/stargazers)

**开启 Codex 桌面版官方内置简体中文界面，一键安装，中英自由切换**

</div>

---

## 🎬 项目介绍视频

约 78 秒了解 Codex-Chinese：内置中文界面、一键安装、中英切换，以及更新自动跟随。1080p 横屏，中文男声配音与字幕。

https://github.com/user-attachments/assets/ca00cfbd-4fa6-4249-ac17-f74320f3058d

[下载 MP4](docs/videos/codex-chinese-intro.mp4) · [下载中文字幕](docs/videos/codex-chinese-intro.zh-CN.srt)

## ✨ 特性

- 🌏 **官方语言包** — 不做第三方翻译，直接开启 Codex 自带的 60+ 语言（含完整简体中文），翻译质量官方保障
- 🖱️ **一键安装** — 双击 `install.cmd`，全程进度条可视化，无需管理员权限，不碰原版安装
- 🔄 **中英自由切换** — 设置 → General → Language，随时切回英文，原版图标/入口完全保留
- 🛡️ **完整性自适应** — 自动适配新版 Electron 的 asar 完整性校验（逐文件 SHA256 + exe 哈希同步）
- 🚀 **直接启动** — 副本开箱即用，无需注入、无需提权，Store 版 / 官网 MSIX / 官网安装版通吃
- ⚡ **秒级重打** — 外科手术式定长补丁：不解包、不重打包，版本升级后重新汉化仅需约 30 秒
- ♻️ **更新自动跟随** — Codex 升级后启动器自动检测版本变化并重新打补丁，零干预

## 📸 效果

<div align="center">
<img src="docs/images/ui-zh.png" alt="中文界面实测" width="85%">
</div>

已实测版本：**26.930.7945.0**、**26.1002.7124.0**、**26.1007.2314.0**（Microsoft Store）、
**26.915.4065.0**、**26.1029.7803.0**、**26.1120.6357.0**、**26.1123.12889.0**（官网 MSIX 安装包）。
26.1029 起字符串字面量改为双引号形态；26.1123 起 webview 拆分为独立 `webview.asar`，均已适配。

## 🚀 快速开始

```powershell
git clone https://github.com/arronfan23/Codex-Chinese.git
cd Codex-Chinese
# 双击 install.cmd，或：
powershell -NoProfile -ExecutionPolicy Bypass -File src\install.ps1
```

也可以用网页右上角 **Code → Download ZIP** 下载解压后双击 `install.cmd`。

安装完成后：

1. 用桌面新建的 **「Codex」** 快捷方式启动（指向中文副本，原版开始菜单入口不受影响）；
2. **设置 → General → Language** 选 **中文（中国）**，立即生效。

> 还没装 Codex？[Releases](https://github.com/arronfan23/Codex-Chinese/releases) 中附带了官方
> MSIX 安装包（26.915.4065.0，已实测兼容），也可从 Microsoft Store / 官网安装任意版本。

## 🍎 macOS 用户

macOS 版汉化工具已发布：**[Codex-Chinese-macOS](https://github.com/arronfan23/Codex-Chinese-macOS)** ——
图形启动器一键汉化并启动，Apple 芯片 / Intel 通用，DMG 下载即用；同样完全离线、不修改原版、可随时卸载。

## 🔧 原理

Codex 桌面版官方自带完整的多语言翻译包（`app.asar` 内含 `zh-CN.json` 等），但多语言开关
`enable_i18n` 被实验开关默认关闭，界面因此永远是英文。本工具做的事：

```
Store/MSIX 版（受保护目录）        官网安装版（可写目录）
        │                                │
        │ 复制可写副本                    │ 直接补丁（自动备份）
        ▼                                ▼
  解包 app.asar ──▶ 开启 enable_i18n ──▶ 重打包（逐文件 integrity 校验哈希）
                          │
        ┌─────────────────┼──────────────────────────┐
        ▼                 ▼                          ▼
  默认语言回退       同步 exe 内嵌的              直接启动副本
  en → zh-CN       asar 完整性哈希              （无需注入/提权）
```

补丁按**内容**匹配（不依赖带哈希的文件名），混淆变量名随版本变化也能命中；
关键补丁点未命中时会自动提取上下文片段，方便快速适配新版本。

## ⌨️ 命令行（可选）

```powershell
# 只检测，不操作
powershell -NoProfile -ExecutionPolicy Bypass -File "src\install.ps1" -DryRun

# 手动指定安装路径（自动检测失败时）
powershell -NoProfile -ExecutionPolicy Bypass -File "src\install.ps1" -InstallPath "C:\path\to\codex\app"

# 强制重新本地化后启动
powershell -NoProfile -ExecutionPolicy Bypass -File "src\launch.ps1" -ForceUpdate
```

## ❓ 常见问题

| 问题 | 解决 |
|---|---|
| 不想让副本占 C 盘 | v1.6.0+ 默认自动选择空间充足的非 C 盘（D、E...按盘符序，需 ≥8GB 剩余），没有可用盘才放 C。也可用 `setx CODEX_LOCALIZE_ROOT D:\codex-localized` 手动指定 |
| 启动报 "An Application Control policy has blocked this file" | 本机的 WDAC/Smart App Control/AppLocker 策略拦截签名失效的副本。需关闭 Smart App Control（Win11 设置→隐私和安全性）或请管理员将副本 exe 加入白名单；这是系统安全策略，工具无法绕过 |
| 启动时报 AccessViolation（Invoke-CommandInDesktopPackage） | 该原生接口在部分机器上会崩溃，v1.5.1+ 已弃用身份注入，改为直接启动 |
| 每次 Codex 自动更新都要重新汉化，太慢 | v1.4.0+ 已解决：快速通道补丁仅需约 30 秒，更新照收、等待归零。想彻底禁止更新：Win11 可用 `Set-AppxPackageAutoUpdateSettings -DisableUpdates`；Win10 可在 Microsoft Store 设置中全局关闭自动更新（会影响所有应用） |
| 启动报 "找不到 ...\chrome_elf.dll 系统错误" | 副本是上次中断留下的半成品。v1.3.6+ 会逐文件校验副本完整性，缺文件自动重拷并重打补丁，直接重跑 `install.cmd` 即可 |
| 报 "索引超出了数组界限"（Write-Host） | 控制台 UTF-8 代码页下彩色中文输出触发的 conhost bug。v1.3.5+ 已移除 cmd 的 `chcp 65001` 并为全部输出/进度条加了兜底 |
| 报 "There is not enough space on the disk" | C 盘空间不足。安装峰值约需「副本大小 + 3× asar」≈ 3~4GB。v1.3.4+ 会在开始前预检并提示缺口；也可用 `setx CODEX_LOCALIZE_ROOT D:\codex-localized` 把工作目录换到其他盘（重开终端生效） |
| 复制时报 "Access to the path ... is denied" | v1.3.3+ 已自动处理：副本后台进程会被按路径完全关闭；若仍失败，多为杀毒软件/勒索软件防护拦截 DLL 写入，放行 `powershell.exe` 后重试 |
| 启动报 "该进程没有程序包标识符" | 旧版本已知问题，使用 v1.2.0+ 重跑 `install.cmd`（自动修复旧副本） |
| 双击后进程一闪而过 | 同上，v1.2.0+ 已适配 asar 完整性校验 |
| Codex 更新后界面回到英文 | 启动器会自动重打补丁；也可手动重跑 `install.cmd` |
| 补丁点未命中 | 安装器会自动打印诊断片段，欢迎提 Issue 附上 |
| 完全卸载 | 删除 `%USERPROFILE%\.codex\codex-localized` 和桌面快捷方式即可，原版不受影响 |

## 📁 目录结构

```
├── install.cmd        # 双击安装
├── launch.cmd         # 手动启动本地化副本
├── build.ps1          # 构建：把辅助文件内联成单文件 install.ps1 / launch.ps1
├── docs/images/       # 横幅与实测截图
└── src/
    ├── install.ps1        # 生成的单文件安装器（由 build.ps1 生成，勿直接编辑）
    ├── launch.ps1         # 生成的单文件启动器（由 build.ps1 生成）
    ├── install.main.ps1   # 安装器主流程（开发改这里）
    ├── launch.main.ps1    # 启动器主流程（开发改这里）
    ├── patch-rules.ps1    # 补丁规则库（内容匹配 + 未命中自动诊断）
    ├── asar-util.ps1      # asar 解包 / 打包（纯 .NET：长路径 / 对齐 / 逐文件 integrity）
    ├── surgical-patch.ps1 # 外科手术式定长补丁（快速通道）
    └── smo-banner.ps1     # 终端像素字渐变横幅
```

> 注：install.ps1 / launch.ps1 为**单文件自包含**（内联全部辅助函数），
> 在 ConstrainedLanguage（应用控制策略）环境下也能运行，不依赖 dot-source。

## 📝 更新日志

- **v1.7.3** 启动策略：先试包身份注入（独立子进程，崩溃不拖垮启动器），未生效回退直接启动——兼容"该进程没有程序包标识符"的机器
- **v1.7.2** 适配 26.1123 的 webview.asar 拆分打包（enable_i18n 移到 webview.asar，exe 双 asar 完整性记录同步）
- **v1.7.1** 默认语言回退改为定长 en→zh（利用新版 zh→zh-CN 归一化），快速通道也能默认中文，无需手动切换
- **v1.7.0** 改为单文件自包含安装器/启动器（内联辅助函数，修复 ConstrainedLanguage 下 dot-source 被禁的问题）
- **v1.6.10** cua_node（可选 computer-use 组件）源文件不可读/不可写时跳过，不再让整个安装失败；完整性检查同步豁免
- **v1.6.9** robocopy 后逐文件完整性复核+内置引擎补齐（修复部分文件错误 5 导致副本缺 DLL 启动报错）
- **v1.6.8** robocopy 改用 /COPY:DT（不复制 EFS 加密属性，修复错误 6000 无法加密指定的文件）；补丁前校验 app.asar 存在
- **v1.6.7** 副本默认带 `--no-sandbox` 启动（修复部分机器 Chromium GPU 沙箱 0xC0000022 崩溃）；取消自动回退英文原版，崩溃时明确提示
- **v1.6.6** 实测 26.1120.6357.0 汉化正常；Release 附该版 MSIX（26.1117.4957.0 存在启动崩溃，建议直接装 26.1120）
- **v1.6.5** 启动后存活检测：副本崩溃时自动回退启动原版应用，不再"双击没反应"
- **v1.6.4** 选盘改为"建目录+试写文件"双重验证（修复目录建得出但写不进去的 ACL/CFA 场景）
- **v1.6.3** 复制改用系统 robocopy（绕过对 powershell.exe 的整进程写入封锁/受控文件夹访问），失败回退内置复制
- **v1.6.2** 选盘时实际试建目录验证可写（修复数据盘根目录 ACL 拒绝导致的创建失败），不行自动换下一盘
- **v1.6.1** 运行中 exe 复制失败时自动改名 .old 解锁再写入；进程路径查找加 CIM/WMI 双通道，提权进程不再漏杀
- **v1.5.3** 识别应用控制策略（WDAC/Smart App Control/AppLocker）拦截并给出精确处理指引
- **v1.5.2** 复制/预检/完整性检查全链路支持 \\?\ 长路径（修复 pnpm-store 深目录超 260 字符导致的 DirectoryNotFound）
- **v1.5.1** 弃用 Invoke-CommandInDesktopPackage 身份注入（部分机器原生崩溃 AccessViolation），改为直接启动
- **v1.5.0** 适配 26.1029 的双引号字面量形态（`.get("enable_i18n",!1)`），两种形态全渠道支持
- **v1.4.5** VC 运行库 DLL 被安全软件持续拦截时自动跳过并使用系统副本（不再整轮重试后中止安装）
- **v1.4.4** 同步修复安装器现场生成的 launch.cmd（桌面快捷方式实际入口）的 PowerShell 路径解析
- **v1.4.3** 启动器改用 PowerShell 完整路径，不再依赖 PATH（修复"'powershell' 不是内部或外部命令"）
- **v1.4.2** 修复复制/解包/打包逐文件新建 8MB 缓冲区导致的内存碎片 OOM；改共享缓冲区后全流程提速约 4 倍
- **v1.4.1** 复制重试窗口拉长至 ~67 秒（扛住杀毒软件扫描大文件的持锁），重试有提示；cmd 提示改纯 ASCII 修复乱码
- **v1.4.0** 外科手术式定长补丁（快速通道）：不解包/不重打包，重新汉化从 ~7 分钟降到 ~30 秒；失败自动回退全量流程
- **v1.3.10** 进程清理改为循环强杀+验证清空；复制遇文件占用按 0.5/2/5s 退避重试，修复"文件正由另一进程使用"
- **v1.3.9** 补丁幂等识别：已汉化副本显示"已是目标状态"并跳过重打包（秒过），不再误报关键补丁点未命中
- **v1.3.8** 进度条空段改用 ASCII `-`（GBK 控制台映射不出 ░ 会显示问号）
- **v1.3.7** 进度条改为光标行内自绘（`\r` 回车刷新），不再覆盖顶部 SMO 横幅
- **v1.3.6** 副本逐文件完整性校验，修复中断残留半成品导致的 chrome_elf.dll 缺失；重拷后强制重打补丁
- **v1.3.5** 修复控制台 UTF-8 代码页下彩色中文输出触发的 conhost bug（Write-Host 索引越界）
- **v1.3.4** 磁盘空间预检 + 补丁后即时清理临时目录 + `CODEX_LOCALIZE_ROOT` 换盘支持
- **v1.3.3** 修复副本后台进程占用 DLL 导致的复制 Access Denied（按路径清理进程）
- **v1.3.2** 品牌升级：README 横幅、中英双语、特性矩阵
- **v1.3.1** 桌面快捷方式统一命名为 Codex
- **v1.3.0** 全程进度条（复制 / 解包 / 校验 / 写盘）、终端横幅、README 完善
- **v1.2.0** 修复三大启动障碍：asar 完整性校验（exe 哈希同步 + 逐文件 integrity）、asar 头部对齐、
  MSIX 包身份注入启动；旧副本自动修复
- **v1.1.0** 实测适配 26.915.4065.0（MSIX），Release 附带官方安装包
- **v1.0.0** 首个版本：内容匹配补丁规则、长路径支持

---

## English

**Codex-Chinese** enables the official built-in Simplified Chinese UI of the Codex desktop app
(Microsoft Store / MSIX / EXE editions) with a one-click installer.

- Codex ships 60+ official language packs but keeps `enable_i18n` off by default — this tool flips it on
- Pure PowerShell, no third-party dependencies, no admin rights required, original install untouched
- Handles Electron asar integrity validation (per-file SHA256 + embedded exe hash sync) and MSIX
  package-identity checks automatically
- Switch between Chinese and English anytime in Settings → General → Language

```powershell
git clone https://github.com/arronfan23/Codex-Chinese.git
cd Codex-Chinese
powershell -NoProfile -ExecutionPolicy Bypass -File src\install.ps1
```

## 📄 License

[MIT](LICENSE) © Codex-Chinese contributors. 仅供学习交流，非官方方案；Codex 为 OpenAI 产品，本仓库不包含其任何代码。
