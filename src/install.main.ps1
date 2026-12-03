#Requires -Version 5.1
<#
.SYNOPSIS
  Codex 桌面版本地化安装器（开源通用版）
.DESCRIPTION
  - 自动检测 Codex 安装：
      * Microsoft Store 版（MSIX，目录受保护） -> 复制可写副本后打补丁
      * 官网安装版（EXE/MSI，目录可写）      -> 直接对安装目录打补丁（自动备份）
  - 通过补丁规则库开启官方多语言（默认中文；语言可在应用内设置切换，中英自由切换）
  - 支持自动更新适配：记录版本与补丁信息，更新后由启动器自动重新打补丁
  - 全程无需管理员权限；绝不修改 WindowsApps 原安装
.PARAMETER InstallPath  手动指定 app 目录或安装根目录（自动检测失败时使用）
.PARAMETER Language     目标语言代码，默认 zh-CN（用于快捷方式/启动参数与提示）
.PARAMETER CopyMode     强制"复制副本"模式（默认自动：受保护目录用副本，可写目录直接补丁）
.PARAMETER NoShortcut   不创建桌面快捷方式
.PARAMETER Silent       静默模式（供启动器自动调用）
.PARAMETER DryRun       只检测并报告，不执行复制/补丁
.PARAMETER Force        强制重新复制/补丁（忽略版本与哈希比较）
.PARAMETER Root         本地化副本根目录（默认 %USERPROFILE%\.codex\codex-localized；可用环境变量 CODEX_LOCALIZE_ROOT 覆盖）
#>
[CmdletBinding()]
param(
    [string]$InstallPath,
    [string]$Language = 'zh-CN',
    [switch]$CopyMode,
    [switch]$NoShortcut,
    [switch]$Silent,
    [switch]$DryRun,
    [switch]$Force,
    [switch]$FullRepack,  # 跳过快速通道，强制全量解包重打包（诊断用）
    [string]$Root   # 本地化副本根目录（默认 %USERPROFILE%\.codex\codex-localized；可用环境变量 CODEX_LOCALIZE_ROOT 覆盖）
)

$ErrorActionPreference = 'Stop'

# 注：PS 5.1 + 控制台 UTF-8 代码页(65001)下，彩色 Write-Host 输出中文在换行处
# 可能触发 conhost bug 抛 IndexOutOfRangeException——输出失败绝不应中断安装。
function Write-Info { param([string]$m) try { Write-Host "[信息] $m" -ForegroundColor Cyan } catch { try { [System.Console]::WriteLine("[信息] $m") } catch {} } }
function Write-Ok   { param([string]$m) try { Write-Host "[成功] $m" -ForegroundColor Green } catch { try { [System.Console]::WriteLine("[成功] $m") } catch {} } }
function Write-Warn { param([string]$m) try { Write-Host "[警告] $m" -ForegroundColor Yellow } catch { try { [System.Console]::WriteLine("[警告] $m") } catch {} } }
function Write-Err  { param([string]$m) try { Write-Host "[错误] $m" -ForegroundColor Red } catch { try { [System.Console]::WriteLine("[错误] $m") } catch {} } }

$userProfile = [Environment]::GetFolderPath('UserProfile')
if ([string]::IsNullOrWhiteSpace($userProfile)) { $userProfile = $env:USERPROFILE }
$localizeRoot = $Root
if ([string]::IsNullOrWhiteSpace($localizeRoot)) { $localizeRoot = $env:CODEX_LOCALIZE_ROOT }
if ([string]::IsNullOrWhiteSpace($localizeRoot)) { $localizeRoot = Join-Path $userProfile '.codex\codex-localized' }
# 默认尽量不放 C 盘：选剩余空间充足的非系统固定盘（>=8GB，取剩余最大者）。
# 仅当没有别的盘/都满，或 C 盘已有现成安装（不迁移已有安装）时才用 C。
if ([string]::IsNullOrWhiteSpace($Root) -and [string]::IsNullOrWhiteSpace($env:CODEX_LOCALIZE_ROOT)) {
    $existingDefault = Test-Path -LiteralPath (Join-Path $localizeRoot 'install.json')
    if (-not $existingDefault) {
        try {
            # 按盘符顺序选（D、E、F...），避免挑到 subst/映射等奇怪别名盘
            $candidates = @([System.IO.DriveInfo]::GetDrives() | Where-Object {
                $_.IsReady -and $_.DriveType -eq 'Fixed' -and $_.Name -ne 'C:\' -and $_.AvailableFreeSpace -ge 8GB
            } | Sort-Object -Property Name)
            # 逐盘实际试建目录：有些数据盘根目录 ACL 不允许普通用户建文件夹，
            # 光看空余空间会选到写不进去的盘。能建成就用，不行换下一个。
            foreach ($d in $candidates) {
                $tryRoot = $d.Name + 'codex-localized'
                try {
                    New-Item -ItemType Directory -Force -Path $tryRoot -ErrorAction Stop | Out-Null
                    # 再验证能真正写入：有些目录建得出来却写不进去
                    # （管理员创建的目录/受控文件夹访问，robocopy 也会被拒）
                    $probe = Join-Path $tryRoot '.write-test'
                    [System.IO.File]::WriteAllText($probe, 'x', [System.Text.Encoding]::ASCII)
                    Remove-Item -LiteralPath $probe -Force -ErrorAction Stop
                    $localizeRoot = $tryRoot
                    Write-Host ("[信息] 检测到非 C 盘可用空间，本地化副本将安装到：$localizeRoot" ) -ForegroundColor Cyan
                    break
                } catch {
                    Write-Host ("[警告] 无法在 {0} 根目录创建文件夹（权限不足），尝试其他盘..." -f $d.Name) -ForegroundColor Yellow
                }
            }
        } catch {}
    }
}
$localizeRoot = [System.IO.Path]::GetFullPath($localizeRoot)
$legacyRoot   = Join-Path $userProfile '.codex\zh-cn-patched'
$configFile   = Join-Path $localizeRoot 'install.json'
$versionFile  = Join-Path $localizeRoot 'version.txt'
$logFile      = Join-Path $localizeRoot 'install.log'
$scriptDir    = $PSScriptRoot

# 简单日志
function Write-Log { param([string]$m) try { Add-Content -LiteralPath $logFile -Value ("[{0}] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding UTF8 } catch {} }

# 注意：本文件为 install.main.ps1（主流程）。最终 install.ps1 由 build.ps1 生成：
# 内联全部辅助函数，不点引入（dot-source 在受限语言模式下会被拒绝）。

# 优先用 robocopy 复制：它是微软系统程序，受控文件夹访问/杀软默认信任，
# 可避开对 powershell.exe 的整进程写入封锁（本机多文件连续被拦的根因）。
# 失败时回退到 PowerShell 字节复制（带重试/改名解锁）。
function Copy-AppTreeRobocopy {
    param([string]$Src, [string]$Dst, [long]$TotalBytes)
    # 路径必须带引号：Start-Process 拼接参数时含空格的路径会被拆开
    # /COPY:DT 只带数据+时间戳，不带属性：默认 /COPY:DAT 会连 EFS 加密属性一起复制，
    # 目标盘不支持 EFS 时报错误 6000（无法加密指定的文件）
    $argList = @('"' + $Src + '"', '"' + $Dst + '"', '/E', '/NFL', '/NDL', '/NJH', '/NJS', '/R:1', '/W:1', '/MT:4', '/256', '/COPY:DT', '/DCOPY:T')
    $proc = Start-Process -FilePath 'robocopy.exe' -ArgumentList $argList -PassThru -NoNewWindow
    $script:copyBytes = [long]0
    while (-not $proc.HasExited) {
        Start-Sleep -Milliseconds 800
        try {
            $sum = [long]0
            foreach ($f in [System.IO.Directory]::EnumerateFiles((ConvertTo-LongPath $Dst), '*', [System.IO.SearchOption]::AllDirectories)) {
                $sum += (New-Object System.IO.FileInfo($f)).Length
            }
            $script:copyBytes = $sum
            Write-ThrottledProgress -Activity '复制 Codex 副本' -Status ("{0:N0}/{1:N0} MB" -f ($sum/1MB), ($TotalBytes/1MB)) -Percent (100.0 * $sum / [Math]::Max([long]1, $TotalBytes))
        } catch {}
    }
    $proc.WaitForExit()
    return ($proc.ExitCode -lt 8)  # robocopy 退出码 0-7 为成功
}

# ---------- 带重试的封装 ----------
function Invoke-WithRetry {
    param([scriptblock]$Action, [int]$Retries = 3, [int]$DelaySec = 3, [string]$What = '操作')
    for ($i = 1; $i -le $Retries; $i++) {
        try { return (& $Action) }
        catch {
            Write-Warn "$What 第 $i/$Retries 次失败：$($_.Exception.Message)"
            if ($i -lt $Retries) { Write-Info "$DelaySec 秒后重试..."; Start-Sleep -Seconds $DelaySec }
            else { throw }
        }
    }
}

# ---------- 查找 Codex 安装 ----------
function Find-CodexInstall {
    param([string]$Override)
    $candidates = @()
    if ($Override) {
        foreach ($p in @($Override, (Join-Path $Override 'app'))) {
            if ((Test-Path -LiteralPath (Join-Path $p 'resources\app.asar')) -and ((Test-Path -LiteralPath (Join-Path $p 'ChatGPT.exe')) -or (Test-Path -LiteralPath (Join-Path $p 'codex.exe')))) {
                $full = (Get-Item -LiteralPath $p).FullName
                $kind = if ($full -like '*\WindowsApps\*') { 'store' } else { 'exe' }
                return @{ AppDir = $full; Kind = $kind }
            }
        }
    }
    # 1) Store 版（MSIX）
    try {
        $pkg = Get-AppxPackage -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'OpenAI.*Codex|^Codex$' } | Select-Object -First 1
        if (-not $pkg) { try { $pkg = Get-AppxPackage -AllUsers -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'OpenAI.*Codex|^Codex$' } | Select-Object -First 1 } catch {} }
        if ($pkg -and $pkg.InstallLocation) {
            foreach ($p in @((Join-Path $pkg.InstallLocation 'app'), $pkg.InstallLocation)) {
                if ((Test-Path -LiteralPath (Join-Path $p 'resources\app.asar')) -and (Test-Path -LiteralPath (Join-Path $p 'ChatGPT.exe'))) {
                    return @{ AppDir = (Get-Item -LiteralPath $p).FullName; Kind = 'store' }
                }
            }
        }
    } catch {}
    try {
        $dirs = Get-ChildItem -LiteralPath "$env:ProgramFiles\WindowsApps" -Directory -Filter 'OpenAI.Codex*' -ErrorAction SilentlyContinue
        foreach ($d in $dirs) {
            foreach ($p in @((Join-Path $d.FullName 'app'), $d.FullName)) {
                if ((Test-Path -LiteralPath (Join-Path $p 'resources\app.asar')) -and (Test-Path -LiteralPath (Join-Path $p 'ChatGPT.exe'))) {
                    return @{ AppDir = (Get-Item -LiteralPath $p).FullName; Kind = 'store' }
                }
            }
        }
    } catch {}
    # 2) 官网安装版（EXE/MSI，卸载注册表）
    try {
        $uninst = @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
                    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
                    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*')
        foreach ($root in $uninst) {
            Get-ItemProperty $root -ErrorAction SilentlyContinue | Where-Object { ($_.DisplayName -match 'Codex') -and ($_.InstallLocation -or $_.DisplayIcon) } | ForEach-Object {
                $base = $null
                if ($_.InstallLocation) { $base = $_.InstallLocation }
                elseif ($_.DisplayIcon -and (Test-Path -LiteralPath $_.DisplayIcon)) { $base = Split-Path $_.DisplayIcon -Parent }
                if ($base) {
                    foreach ($p in @($base, (Join-Path $base 'app'), (Join-Path $base 'resources'))) {
                        if ((Test-Path -LiteralPath (Join-Path $p 'resources\app.asar')) -and (Test-Path -LiteralPath (Join-Path $p 'ChatGPT.exe'))) {
                            return @{ AppDir = (Get-Item -LiteralPath $p).FullName; Kind = 'exe' }
                        }
                    }
                }
            }
        }
    } catch {}
    return $null
}

function Get-CodexVersion {
    param([string]$AppDir)
    $leaf = Split-Path (Split-Path $AppDir -Parent) -Leaf
    if ($leaf -match 'OpenAI\.Codex_([0-9][0-9.]*)') { return $Matches[1] }
    $pkg = Get-AppxPackage -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'OpenAI.*Codex|^Codex$' } | Select-Object -First 1
    if ($pkg -and $pkg.Version) { return $pkg.Version }
    return 'unknown'
}

# ---------- 目录是否可写 ----------
function Test-DirWritable {
    param([string]$Dir)
    try {
        $probe = Join-Path $Dir ('.wtest-' + [guid]::NewGuid().ToString('N'))
        [System.IO.File]::WriteAllText($probe, 'x')
        Remove-Item -LiteralPath $probe -Force
        return $true
    } catch { return $false }
}

# ---------- 字节流递归复制（EFS 安全）----------
function Copy-TreeBytes {
    param([string]$Src, [string]$Dst)
    # 全程 \\?\ 长路径形式：WindowsApps 内 pnpm-store 等深层目录会超过 260 字符
    $Src = ConvertTo-LongPath $Src
    $Dst = ConvertTo-LongPath $Dst
    if (-not [System.IO.Directory]::Exists($Dst)) { [System.IO.Directory]::CreateDirectory($Dst) | Out-Null }
    foreach ($dir in [System.IO.Directory]::EnumerateDirectories($Src)) {
        # 注意用字符串拼接而非 Join-Path：\\?\ 前缀不是合法 PowerShell 驱动器
        Copy-TreeBytes -Src $dir -Dst ($Dst + '\' + [System.IO.Path]::GetFileName($dir))
    }
    foreach ($file in [System.IO.Directory]::EnumerateFiles($Src)) {
        $name = [System.IO.Path]::GetFileName($file)
        $target = $Dst + '\' + $name
        Copy-FileRobust -Src $file -Dst $target
    }
}

# 单文件复制（带退避重试）：目标只读/被占用（含杀毒软件瞬时扫描锁）时，
# 清属性后按 0.5s/2s/5s 退避重试；仍失败记入 $script:copyFailed 统一报错
$script:copyFailed = @()
$script:copySkipped = @()
function Copy-FileRobust {
    param([string]$Src, [string]$Dst)
    $Src = ConvertTo-LongPath $Src
    $Dst = ConvertTo-LongPath $Dst
    # 退避重试：杀毒软件扫描数百 MB 的新文件可能持锁 10~30 秒，总窗口约 67 秒
    $delays = @(500, 2000, 5000, 10000, 20000, 30000)
    for ($attempt = 0; $attempt -le $delays.Count; $attempt++) {
        try {
            if ($attempt -gt 0 -and [System.IO.File]::Exists($Dst)) {
                try { [System.IO.File]::SetAttributes($Dst, [System.IO.FileAttributes]::Normal) } catch {}
            }
            if ($attempt -gt 0) {
                Write-Warn ("文件被占用或拦截，等待重试（第 {0} 次）：{1}" -f $attempt, ([System.IO.Path]::GetFileName($Dst)))
            }
            # 源读取放宽共享：允许杀毒软件等同时读，避免扫描互斥（FileShare = ReadWrite|Delete）
            $in = New-Object System.IO.FileStream($Src, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, ([System.IO.FileShare]'ReadWrite, Delete'))
            try {
                $out = [System.IO.File]::Create($Dst)
                try {
                    $buf = Get-IoBuffer
                    while (($r = $in.Read($buf, 0, $buf.Length)) -gt 0) {
                        $out.Write($buf, 0, $r)
                        $script:copyBytes += $r
                        Write-ThrottledProgress -Activity '复制 Codex 副本' -Status ("{0:N0}/{1:N0} MB" -f ($script:copyBytes/1MB), ($script:copyTotalBytes/1MB)) -Percent (100.0 * $script:copyBytes / [Math]::Max([long]1, $script:copyTotalBytes))
                    }
                } finally { $out.Dispose() }
            } finally { $in.Dispose() }
            return
        } catch [System.UnauthorizedAccessException], [System.IO.IOException] {
            # 运行中的 exe 不能直接覆盖，但可以改名（Windows 允许重命名在用的映像文件）：
            # 把旧文件挪成 .old，下次重试就能写入新文件
            if ($attempt -ge 1 -and [System.IO.File]::Exists($Dst)) {
                try {
                    $oldPath = $Dst + '.old'
                    if ([System.IO.File]::Exists($oldPath)) { try { [System.IO.File]::Delete($oldPath) } catch {} }
                    [System.IO.File]::Move($Dst, $oldPath)
                } catch {}
            }
            if ($attempt -eq $delays.Count) {
                # cua_node 是可选的 computer-use 组件：部分机器上其源文件 ACL 拒绝读取，
                # robocopy 和内置引擎都复制不了。跳过不影响主程序（聊天/编程）。
                if ($Src -match '\\cua_node\\') {
                    Write-Warn ("可选组件 computer-use 文件无法读取/写入，跳过（不影响主程序）：{0}" -f ([System.IO.Path]::GetFileName($Dst)))
                    $script:copySkipped += $Dst
                    return
                }
                # VC 运行库被安全软件（DLL 劫持防护类策略）持续拦截时：
                # System32 已有同名运行库则跳过，应用会自动回退加载系统副本
                $leaf = [System.IO.Path]::GetFileName($Dst).ToLowerInvariant()
                if ($leaf -in @('msvcp140.dll', 'msvcp140_1.dll', 'msvcp140_2.dll', 'vcruntime140.dll', 'vcruntime140_1.dll', 'concrt140.dll')) {
                    $sysDll = Join-Path $env:SystemRoot ("System32\" + $leaf)
                    if (Test-Path -LiteralPath $sysDll) {
                        # 失败时可能留下 0 字节占位文件，必须删掉，否则会挡住 System32 回退加载
                        if ([System.IO.File]::Exists($Dst) -and (New-Object System.IO.FileInfo($Dst)).Length -eq 0) {
                            try { [System.IO.File]::SetAttributes($Dst, [System.IO.FileAttributes]::Normal); [System.IO.File]::Delete($Dst) } catch {}
                        }
                        Write-Warn ("{0} 被拦截无法写入，系统已有同名运行库，跳过（将使用系统副本）。" -f $leaf)
                        $script:copySkipped += $Dst
                        return
                    }
                }
                $script:copyFailed += $Src
                return
            }
            Start-Sleep -Milliseconds $delays[$attempt]
        }
    }
}

function Copy-FileBytes {
    param([string]$Src, [string]$Dst)
    $in = [System.IO.File]::OpenRead($Src)
    try {
        $out = [System.IO.File]::Create($Dst)
        try {
            $buf = Get-IoBuffer
            while (($r = $in.Read($buf, 0, $buf.Length)) -gt 0) { $out.Write($buf, 0, $r) }
        } finally { $out.Dispose() }
    } finally { $in.Dispose() }
}

# ---------- 关闭目标目录下的 Codex 进程（路径校验后）----------
# 按路径找进程（.NET + CIM 双通道：提权进程的 .Path 常读不到，Win32_Process 能补上）
function Get-ProcessesUnderRoots {
    param([string[]]$Roots)
    $result = @()
    $seen = @{}
    foreach ($p in (Get-Process -ErrorAction SilentlyContinue)) {
        $pp = $null
        try { $pp = $p.Path } catch {}
        if (-not $pp) { continue }
        foreach ($r in $Roots) {
            if ($pp.StartsWith($r, [System.StringComparison]::OrdinalIgnoreCase)) { $result += $p; $seen[$p.Id] = $true; break }
        }
    }
    try {
        $cim = Get-CimInstance Win32_Process -Filter "Name='ChatGPT.exe' OR Name='Codex.exe' OR Name='node.exe'" -ErrorAction SilentlyContinue
        foreach ($c in $cim) {
            if ($seen.ContainsKey([int]$c.ProcessId)) { continue }
            $pp = $c.ExecutablePath
            if (-not $pp) { continue }
            foreach ($r in $Roots) {
                if ($pp.StartsWith($r, [System.StringComparison]::OrdinalIgnoreCase)) {
                    $p = Get-Process -Id $c.ProcessId -ErrorAction SilentlyContinue
                    if ($p) { $result += $p }
                    break
                }
            }
        }
    } catch {}
    return $result
}

function Stop-CodexProcesses {
    param([string[]]$Roots)
    # 按可执行文件路径匹配（不按进程名）：副本目录下的 node.exe / codex-computer-use.exe
    # 等子进程也加载着副本的 DLL，进程名过滤杀不到它们，复制时会因文件被占用而 Access Denied
    $victims = @(Get-ProcessesUnderRoots -Roots $Roots)
    if ($victims.Count -eq 0) { return }
    Write-Info ("检测到 {0} 个 Codex 进程，准备关闭..." -f $victims.Count)
    foreach ($p in $victims) { try { $p.CloseMainWindow() | Out-Null } catch {} }
    Start-Sleep -Seconds 3
    # 循环强杀并验证清空：句柄释放有延迟，覆盖前必须确保目录下没有活进程
    $deadline = (Get-Date).AddSeconds(15)
    do {
        foreach ($p in $victims) {
            try { if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue } } catch {}
        }
        Start-Sleep -Seconds 2
        $alive = @(Get-ProcessesUnderRoots -Roots $Roots)
    } while ($alive.Count -gt 0 -and (Get-Date) -lt $deadline)
    if ($alive.Count -gt 0) {
        Write-Warn ("仍有 {0} 个进程未能结束（可能以管理员身份运行）。" -f $alive.Count)
    }
}

# ---------- 补丁（解包 -> 规则库 -> 重打包(重试) -> 原子替换）----------

# 同步 exe 内嵌的 asar 完整性哈希。
# 新版 Electron 开启 EnableEmbeddedAsarIntegrityValidation：启动时计算 app.asar
# 头部 JSON 的 SHA256，与 exe 内嵌记录比对，不一致直接 FATAL 退出（进程秒退、无任何窗口）。
# 修改过 app.asar 后必须把新哈希写回 exe（定长 64 字符十六进制，原地替换）。
function Sync-ExeAsarIntegrity {
    param([string]$AppDir, [string]$AsarPath)
    $exe = Join-Path $AppDir 'ChatGPT.exe'
    if (-not (Test-Path -LiteralPath $exe)) { return }
    # 1) 新头部哈希（offset 16 起的 jsonLen 字节）
    $fs = [System.IO.File]::OpenRead($AsarPath)
    try {
        $br = New-Object System.IO.BinaryReader($fs)
        $fs.Seek(12, [System.IO.SeekOrigin]::Begin) | Out-Null
        $jsonLen = [int]$br.ReadUInt32()
        $fs.Seek(16, [System.IO.SeekOrigin]::Begin) | Out-Null
        $jsonBytes = $br.ReadBytes($jsonLen)
    } finally { $fs.Dispose() }
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { $newHash = -join ($sha.ComputeHash($jsonBytes) | ForEach-Object { $_.ToString('x2') }) } finally { $sha.Dispose() }

    # 2) 定位 exe 内嵌记录并替换（按 asar 文件名定位：新版有 app.asar + webview.asar 两条记录）
    $bytes = [System.IO.File]::ReadAllBytes($exe)
    $text = [System.Text.Encoding]::ASCII.GetString($bytes)
    $leafName = [System.IO.Path]::GetFileName($AsarPath)
    $needle = '"file":"resources\\' + $leafName + '","alg":"SHA256","value":"'
    $idx = $text.IndexOf($needle)
    if ($idx -lt 0) { Write-Info "exe 内未发现 $leafName 的完整性记录（该版本未启用校验或结构不同），跳过。"; return }
    $hashStart = $idx + $needle.Length
    $oldHash = $text.Substring($hashStart, 64)
    if ($oldHash -notmatch '^[0-9a-f]{64}$') { Write-Warn "asar 完整性记录格式异常，跳过（可能导致无法启动）。"; return }
    if ($oldHash -eq $newHash) { Write-Info "exe 完整性记录已一致。"; return }
    $bak = $exe + '.bak'
    if (-not (Test-Path -LiteralPath $bak)) { Copy-FileBytes -Src $exe -Dst $bak }
    $newBytes = [System.Text.Encoding]::ASCII.GetBytes($newHash)
    $fs2 = [System.IO.File]::OpenWrite($exe)
    try {
        $fs2.Seek($hashStart, [System.IO.SeekOrigin]::Begin) | Out-Null
        $fs2.Write($newBytes, 0, 64)
    } finally { $fs2.Dispose() }
    Write-Ok ("已同步 exe 内嵌 asar 完整性哈希（{0}... -> {1}...）" -f $oldHash.Substring(0, 12), $newHash.Substring(0, 12))
}

function Patch-App {
    param([string]$AppDir, [string]$Work, [switch]$NoSurgical, [string]$AsarName = 'app.asar')
    # 新版 Codex 把 webview 拆成独立的 webview.asar（enable_i18n 在其中），需分别打补丁
    $asar = Join-Path $AppDir ('resources\' + $AsarName)
    $bak = $asar + '.bak'
    if (-not (Test-Path -LiteralPath $asar)) {
        throw "未找到 $asar（复制未完成）。请重新运行本安装器。"
    }

    # 快速通道：外科手术式定长补丁（不解包、不重打包，秒级）。
    # 版本升级后的重装从 ~7 分钟降到 ~30 秒；不适用时回退全量流程。
    if (-not (Test-Path -LiteralPath $bak)) { Copy-FileBytes -Src $asar -Dst $bak }
    if (-not $NoSurgical) {
        Write-Info "尝试快速通道（外科手术式定长补丁）..."
        $sgSw = [System.Diagnostics.Stopwatch]::StartNew()
        $sg = Invoke-SurgicalPatch -AsarPath $asar
        $sgSw.Stop()
        if ($sg.Success) {
            $script:patchCritOk = $true
            Write-Ok ("快速补丁完成，耗时 {0:N1} 秒" -f $sgSw.Elapsed.TotalSeconds)
            Sync-ExeAsarIntegrity -AppDir $AppDir -AsarPath $asar
            try { Remove-TreeLong -Path $Work } catch {}
            return
        }
        if ($sg.Already) {
            $script:patchCritOk = $true
            Write-Ok "副本已是中文补丁状态，仅校验 exe 完整性记录。"
            Sync-ExeAsarIntegrity -AppDir $AppDir -AsarPath $asar
            try { Remove-TreeLong -Path $Work } catch {}
            return
        }
        Write-Info ("快速通道不适用（{0}），回退全量解包重打包 ..." -f $sg.Reason)
        # 外科若在提交阶段异常可能留下半成品：与备份不一致先还原
        try {
            $h1 = (Get-FileHash -LiteralPath $asar -Algorithm SHA256).Hash
            $h2 = (Get-FileHash -LiteralPath $bak -Algorithm SHA256).Hash
            if ($h1 -ne $h2) { Copy-FileBytes -Src $bak -Dst $asar }
        } catch {}
    }

    $extracted = Join-Path $Work ($AsarName + '-extracted')
    Write-Info "解包 $AsarName ..."
    Expand-Asar -AsarPath $asar -OutDir $extracted -Force | Out-Null

    Write-Info "应用补丁规则 ..."
    $summary = Invoke-CodexAllPatches -ExtractedDir $extracted -Apply
    $totalHits = ($summary | Measure-Object -Property Hits -Sum).Sum
    $critAlready = @($summary | Where-Object { $_.Critical -and $_.AlreadyHits -gt 0 }).Count -gt 0
    # 幂等识别：找不到 !1 但发现 !0，说明副本此前已打过补丁（常见于上次安装
    # 打完补丁后、写配置前中断）——不报警、不重打包，只需同步 exe 哈希并更新配置
    $alreadyDone = ($totalHits -eq 0 -and $critAlready)
    # 关键规则按"组"判定：任一形态命中/已开启即视为成功（反引号与双引号形态并存）
    $critOk = @($summary | Where-Object { $_.Critical -and ($_.Hits -gt 0 -or $_.AlreadyHits -gt 0) }).Count -gt 0
    if ($critOk -or $alreadyDone) { $script:patchCritOk = $true }
    foreach ($s in $summary) {
        $mark = if ($s.Hits -gt 0) { '命中' } elseif ($s.AlreadyHits -gt 0) { '已是目标状态' } else { '未命中' }
        Write-Info ("补丁[{0}] {1}（{2}）" -f $mark, $s.Desc, $s.Scope)
        if ($s.Hits -gt 0 -and $s.Files) { Write-Info ("    文件: " + $s.Files) }
    }
    if ($alreadyDone) {
        Write-Ok "副本已是中文补丁状态，跳过重打包，仅校验 exe 完整性记录。"
        Sync-ExeAsarIntegrity -AppDir $AppDir -AsarPath $asar
        try { Remove-TreeLong -Path $Work } catch {}
        return
    }
    if (-not $critOk -and -not $alreadyDone) {
        Write-Warn "$AsarName 未找到关键补丁点（可能由另一组件承担），上下文片段供诊断："
        foreach ($snip in (Find-LocaleContext -ExtractedDir $extracted)) {
            Write-Warn "    $snip"
        }
    }

    $newAsar = Join-Path $Work ($AsarName + '.new')
    Write-Info "重新打包 $AsarName（失败自动重试）..."
    Invoke-WithRetry -What '重打包' -Action {
        New-Asar -InDir $extracted -OutPath $newAsar -OriginalAsar $asar -Force | Out-Null
    }
    $fi = Get-Item -LiteralPath $newAsar
    if ($fi.Length -le 0) { throw "重打包产物为空：$newAsar" }
    Write-Ok ("重打包完成：{0:N1} MB" -f ($fi.Length / 1MB))

    # 原子替换：先写 .tmp，校验头部，再 Move 覆盖
    $resDir = Join-Path $AppDir 'resources'
    $tmpAsar = Join-Path $resDir ($AsarName + '.tmp')
    Copy-FileBytes -Src $newAsar -Dst $tmpAsar
    $hdr = Read-AsarHeader -AsarPath $tmpAsar   # 校验
    try {
        Move-Item -LiteralPath $tmpAsar -Destination $asar -Force
    } catch {
        Write-Err "替换 app.asar 失败：$($_.Exception.Message)"
        if (Test-Path -LiteralPath $tmpAsar) { Remove-Item -LiteralPath $tmpAsar -Force -ErrorAction SilentlyContinue }
        throw "请确认 Codex（含本地化副本）已完全退出后重试。"
    }
    Write-Ok "补丁完成并已替换 app.asar"
    Sync-ExeAsarIntegrity -AppDir $AppDir -AsarPath $asar
    # 立即清理本次工作目录（解包文件 + 中间 asar，动辄数百 MB），别等下次运行
    try { Remove-TreeLong -Path $Work } catch {}
}

# ---------- 磁盘空间预检 ----------
# 峰值占用 ≈ 副本本身 + 解包文件 + 新 asar + 替换用 tmp ≈ 副本大小 + 3× asar 大小
function Test-DiskSpace {
    param([string]$RootDir, [long]$NeedBytes)
    try {
        $driveLetter = [System.IO.Path]::GetPathRoot($RootDir).TrimEnd('\')
        $free = (New-Object System.IO.DriveInfo($driveLetter)).AvailableFreeSpace
    } catch { return }  # 取不到就放行，失败时按磁盘错误提示
    if ($free -lt $NeedBytes) {
        Write-Err ("磁盘空间不足：{0} 盘剩余 {1:N1} GB，本次安装约需 {2:N1} GB（副本 + 临时解包/重打包文件）。" -f $driveLetter, ($free/1GB), ($NeedBytes/1GB))
        Write-Warn "解决办法：1) 清理该盘空间后重试；2) 用其他盘的目录作为工作目录，例如："
        Write-Warn "    setx CODEX_LOCALIZE_ROOT D:\codex-localized   （设置后重开终端再运行）"
        exit 1
    }
    Write-Info ("磁盘空间检查通过：{0} 盘剩余 {1:N1} GB，预计需 {2:N1} GB" -f $driveLetter, ($free/1GB), ($NeedBytes/1GB))
}

# ---------- 写/读配置 ----------
function Write-InstallConfig {
    param([hashtable]$Config)
    $json = $Config | ConvertTo-Json -Depth 5
    [System.IO.File]::WriteAllText($configFile, $json, (New-Object System.Text.UTF8Encoding($false)))
}

function Read-InstallConfig {
    if (-not (Test-Path -LiteralPath $configFile)) { return $null }
    try { return (Get-Content -LiteralPath $configFile -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { return $null }
}

# ---------- 主流程 ----------
try { Show-SmoBanner } catch {}
Write-Info "Codex 中文本地化工具  |  arronfan23/Codex-Chinese"
Write-Log "启动安装器"
New-Item -ItemType Directory -Force -Path $localizeRoot | Out-Null

$found = Find-CodexInstall -Override $InstallPath
if (-not $found) {
    Write-Err "未找到 Codex。请确认已安装（Microsoft Store 或官网版），或用 -InstallPath 手动指定 app 目录。"
    Write-Log "未找到 Codex 安装"
    exit 1
}
$appDir = $found.AppDir
$kind = $found.Kind
$version = Get-CodexVersion -AppDir $appDir
Write-Ok "检测到 Codex：$appDir（形态：$(if($kind -eq 'store'){'Store/MSIX 受保护'}else{'官网版/可写'})，版本 $version）"
Write-Log "检测到 $appDir kind=$kind version=$version"

# 决定补丁目标目录
$writable = Test-DirWritable -Dir $appDir
$useCopy = $CopyMode -or (-not $writable)
if ($useCopy) {
    $targetApp = Join-Path $localizeRoot 'app'
    # 平滑迁移：若旧副本 zh-cn-patched\app 存在且版本一致，直接复用
    if (-not (Test-Path -LiteralPath (Join-Path $targetApp 'ChatGPT.exe'))) {
        $legacyApp = Join-Path $legacyRoot 'app'
        if ((Test-Path -LiteralPath (Join-Path $legacyApp 'ChatGPT.exe')) -and (Test-Path -LiteralPath (Join-Path $legacyApp 'resources\app.asar'))) {
            $lv = Get-CodexVersion -AppDir $legacyApp
            if ($lv -eq $version) {
                Write-Info "检测到旧版汉化副本（$legacyRoot），版本一致，将复用并迁移。"
                New-Item -ItemType Directory -Force -Path $localizeRoot | Out-Null
                Move-Item -LiteralPath $legacyApp -Destination $targetApp -Force
            }
        }
    }
    $mode = 'store-copy'
} else {
    $targetApp = $appDir
    $mode = 'direct'
}
Write-Info ("补丁模式：{0}" -f $(if($mode -eq 'store-copy'){'复制副本（推荐，不影响原版）'}else{'直接补丁安装目录（目录可写）'}))
Write-Info "目标目录：$targetApp"
Write-Log "模式=$mode 目标=$targetApp"

if ($DryRun) {
    $need = -not ((Test-Path -LiteralPath (Join-Path $targetApp 'ChatGPT.exe')) -and (Test-Path -LiteralPath (Join-Path $targetApp 'resources\app.asar')))
    Write-Info ("DryRun：{0}" -f $(if($need){'需要安装/更新'}else{'副本已存在'}))
    exit 0
}

# 关闭补丁目标目录下的进程。注意：副本模式下只关副本，绝不动正在运行的原版；
# 直补模式下 targetApp 即安装目录本身，此时才需要关闭原版进程。
Stop-CodexProcesses -Roots @($targetApp)

# 是否需要复制（仅 copy 模式）
$needCopy = $false
$asarSizeBytes = [long](Get-Item -LiteralPath (Join-Path $appDir 'resources\app.asar')).Length
if ($mode -eq 'store-copy') {
    $storeAsar = Join-Path $appDir 'resources\app.asar'
    $copyAsar  = Join-Path $targetApp 'resources\app.asar'
    $bakAsar   = Join-Path $targetApp 'resources\app.asar.bak'
    $needCopy = $Force -or (-not (Test-Path -LiteralPath (Join-Path $targetApp 'ChatGPT.exe')))
    if (-not $needCopy) {
        $ref = $null
        if (Test-Path -LiteralPath $bakAsar) { $ref = $bakAsar }
        elseif (Test-Path -LiteralPath $copyAsar) { $ref = $copyAsar }
        if ($ref) {
            try {
                $h1 = (Get-FileHash -LiteralPath $storeAsar -Algorithm SHA256).Hash
                $h2 = (Get-FileHash -LiteralPath $ref -Algorithm SHA256).Hash
                if ($h1 -ne $h2) { $needCopy = $true }
            } catch { $needCopy = $true }
        }
    }
    if (-not $needCopy) {
        # 副本完整性校验：asar 一致不代表副本完整（上次复制被中断会留下半成品，
        # 缺 DLL 时启动报"找不到 chrome_elf.dll 系统错误"）。逐文件比对：源里有的，
        # 副本里必须存在且大小一致（app.asar 除外——补丁后大小会变，由上面的哈希逻辑负责）。
        Write-Info "校验副本完整性 ..."
        try {
            $dstMap = @{}
            foreach ($f in [System.IO.Directory]::EnumerateFiles((ConvertTo-LongPath $targetApp), '*', [System.IO.SearchOption]::AllDirectories)) {
                $fi = New-Object System.IO.FileInfo($f)
                $fp = $fi.FullName
                if ($fp.StartsWith('\\?\')) { $fp = $fp.Substring(4) }
                $dstMap[$fp.Substring($targetApp.Length).TrimStart('\')] = $fi.Length
            }
            foreach ($f in [System.IO.Directory]::EnumerateFiles((ConvertTo-LongPath $appDir), '*', [System.IO.SearchOption]::AllDirectories)) {
                $fi = New-Object System.IO.FileInfo($f)
                $fp = $fi.FullName
                if ($fp.StartsWith('\\?\')) { $fp = $fp.Substring(4) }
                $rel = $fp.Substring($appDir.Length).TrimStart('\')
                if ($rel -ieq 'resources\app.asar') { continue }
                # VC 运行库若被安全软件拦截跳过（System32 有系统副本），不算缺失
                $leafName = $fi.Name.ToLowerInvariant()
                if ($leafName -in @('msvcp140.dll', 'msvcp140_1.dll', 'msvcp140_2.dll', 'vcruntime140.dll', 'vcruntime140_1.dll', 'concrt140.dll')) {
                    if (Test-Path -LiteralPath (Join-Path $env:SystemRoot ("System32\" + $leafName))) { continue }
                }
                # 可选 computer-use 组件源文件不可读时，跳过不算缺失（不影响主程序）
                if ($rel -match '^resources\\cua_node\\') {
                    try {
                        $probe = [System.IO.File]::Open($f, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
                        $probe.Dispose()
                    } catch { continue }
                }
                if (-not $dstMap.ContainsKey($rel) -or $dstMap[$rel] -ne $fi.Length) {
                    Write-Warn "副本不完整：$rel"
                    $needCopy = $true
                    break
                }
            }
            if (-not $needCopy) { Write-Info "副本完整性校验通过（$($dstMap.Count) 个文件）。" }
        } catch { $needCopy = $true }
        if ($needCopy) { Write-Info "副本缺失或被截断，将重新复制。" }
    }
    if ($needCopy) {
        # 磁盘空间预检：峰值 ≈ 副本大小 + 3× asar 临时文件（解包/重打包/替换）
        $script:copyTotalBytes = [long]0
        try {
            foreach ($f in [System.IO.Directory]::EnumerateFiles((ConvertTo-LongPath $appDir), '*', [System.IO.SearchOption]::AllDirectories)) {
                $script:copyTotalBytes += (New-Object System.IO.FileInfo($f)).Length
            }
        } catch {}
        Test-DiskSpace -RootDir $targetApp -NeedBytes ($script:copyTotalBytes + ($asarSizeBytes * 3) + 200MB)
        if (-not $Silent) {
            $ans = Read-Host "将复制 Codex 到 $targetApp（约 1-2GB，仅首次），继续？[y/N]"
            if ($ans -notmatch '^[yY]') { Write-Warn "已取消"; exit 0 }
        }
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        Write-Info "复制 Codex 到 $targetApp ..."
        $script:copyBytes = [long]0
        # 清理上次改名留下的 .old 文件（仍在使用的会跳过）
        try {
            foreach ($f in [System.IO.Directory]::EnumerateFiles((ConvertTo-LongPath $targetApp), '*.old', [System.IO.SearchOption]::AllDirectories)) {
                try { [System.IO.File]::Delete($f) } catch {}
            }
        } catch {}
        Copy-AppTreeRobocopy -Src $appDir -Dst $targetApp -TotalBytes $script:copyTotalBytes | Out-Null
        # 逐文件完整性复核：robocopy 的退出码不可靠（部分文件错误 5 也可能"完成"），
        # 必须逐文件比对源与目标，缺什么补什么，补齐不了才中止
        $gaps = @()
        try {
            $dstMap = @{}
            foreach ($f in [System.IO.Directory]::EnumerateFiles((ConvertTo-LongPath $targetApp), '*', [System.IO.SearchOption]::AllDirectories)) {
                $fi = New-Object System.IO.FileInfo($f)
                $fp = $fi.FullName; if ($fp.StartsWith('\\?\')) { $fp = $fp.Substring(4) }
                $dstMap[$fp.Substring($targetApp.Length).TrimStart('\')] = $fi.Length
            }
            foreach ($f in [System.IO.Directory]::EnumerateFiles((ConvertTo-LongPath $appDir), '*', [System.IO.SearchOption]::AllDirectories)) {
                $fi = New-Object System.IO.FileInfo($f)
                $fp = $fi.FullName; if ($fp.StartsWith('\\?\')) { $fp = $fp.Substring(4) }
                $rel = $fp.Substring($appDir.Length).TrimStart('\')
                # 可选 computer-use 组件源不可读时跳过，不列入待补齐缺口
                if ($rel -match '^resources\\cua_node\\') {
                    try {
                        $probe = [System.IO.File]::Open($f, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
                        $probe.Dispose()
                    } catch { continue }
                }
                if (-not $dstMap.ContainsKey($rel) -or $dstMap[$rel] -ne $fi.Length) { $gaps += $f }
            }
        } catch { $gaps = @() }
        if ($gaps.Count -gt 0) {
            Write-Warn ("robocopy 有 {0} 个文件未复制完整，使用内置引擎补齐 ..." -f $gaps.Count)
            foreach ($g in $gaps) {
                $gp = $g
                if ($gp.StartsWith('\\?\')) { $gp = $gp.Substring(4) }
                $rel = $gp.Substring($appDir.Length).TrimStart('\')
                Copy-FileRobust -Src $g -Dst ($targetApp + '\' + $rel)
            }
        }
        Complete-UtilProgress -Activity '复制 Codex 副本'
        $sw.Stop()
        Write-Ok ("复制完成，耗时 {0:N1} 秒" -f $sw.Elapsed.TotalSeconds)
        if ($script:copySkipped.Count -gt 0) {
            Write-Warn ("其中 {0} 个 VC 运行库文件被安全软件拦截，已跳过（将使用 System32 的系统副本）。" -f $script:copySkipped.Count)
        }
        $script:didCopy = $true
        if ($script:copyFailed.Count -gt 0) {
            Write-Err ("有 {0} 个文件复制失败：" -f $script:copyFailed.Count)
            $script:copyFailed | Select-Object -First 10 | ForEach-Object { Write-Err "    $_" }
            Write-Warn "常见原因：1) 本地化副本仍在后台运行（含托盘/管理员身份的进程），请在任务管理器结束相关进程后重试；2) 杀毒软件或 Windows『受控文件夹访问』拦截了写入——可在 Windows 安全中心 → 病毒和威胁防护 → 勒索软件防护 → 受控文件夹访问 中允许 powershell.exe 通过（或临时关闭该功能）；3) 杀软的 DLL 劫持防护拦截，请将 powershell.exe 加入白名单。"
            throw "复制不完整，已中止。处理上述原因后重新运行本安装器即可。"
        }
    } else {
        Write-Info "副本与 Store 版一致，跳过复制。"
    }
}

# 是否需要补丁
$asarPath = Join-Path $targetApp 'resources\app.asar'
$needPatch = $Force -or (-not (Test-Path -LiteralPath $asarPath))
# 重新复制后副本是原版（未打补丁），必须重打，不能凭旧配置跳过
if ($script:didCopy) { $needPatch = $true }
$cfg = Read-InstallConfig
if (-not $needPatch) {
    # schemaVersion < 3 的副本是旧版工具打的（asar 对齐/完整性有 bug），必须重打
    $needPatch = -not ($cfg -and $cfg.schemaVersion -ge 3 -and $cfg.version -eq $version -and (Test-Path -LiteralPath (Join-Path $targetApp 'ChatGPT.exe')))
}
if ($needPatch -and -not $needCopy) {
    # 不复制但需要重打补丁：仍需 3× asar 的临时空间
    Test-DiskSpace -RootDir $targetApp -NeedBytes (($asarSizeBytes * 3) + 200MB)
}
if ($needPatch -and $cfg -and $cfg.version -eq $version -and $cfg.schemaVersion -lt 3) {
    # 旧版工具打过的副本：当前 asar/exe 已损坏，先从备份还原原版再重新打补丁
    $bakAsar = Join-Path $targetApp 'resources\app.asar.bak'
    if (Test-Path -LiteralPath $bakAsar) {
        Write-Info "检测到旧版工具的补丁副本，先从备份还原原始 app.asar ..."
        Copy-FileBytes -Src $bakAsar -Dst $asarPath
    }
    $exeBak = Join-Path $targetApp 'ChatGPT.exe.bak'
    $exeCur = Join-Path $targetApp 'ChatGPT.exe'
    if ((Test-Path -LiteralPath $exeBak) -and (Test-Path -LiteralPath $exeCur)) {
        Copy-FileBytes -Src $exeBak -Dst $exeCur
    }
}
if ($needPatch) {
    $workDir = Join-Path $localizeRoot ("work-" + (Get-Date -Format 'yyyyMMddHHmmss'))
    New-Item -ItemType Directory -Force -Path $workDir | Out-Null
    # 新版 Codex 把 webview 拆成独立的 webview.asar，需要分别打补丁
    $script:patchCritOk = $false
    $asarNames = @('app.asar')
    if (Test-Path -LiteralPath (Join-Path $targetApp 'resources\webview.asar')) { $asarNames += 'webview.asar' }
    try {
        foreach ($an in $asarNames) {
            Patch-App -AppDir $targetApp -Work $workDir -NoSurgical:$FullRepack -AsarName $an
        }
    } catch {
        if ($_.Exception.Message -match 'space|空间|磁盘') {
            Write-Err "磁盘空间不足，补丁写入失败。清理空间后重试，或用 setx CODEX_LOCALIZE_ROOT D:\codex-localized 把工作目录换到其他盘（重开终端生效）。"
        }
        throw
    }
    if (-not $script:patchCritOk) {
        Write-Warn "关键补丁点未命中，当前 Codex 版本可能已变更语言机制，界面可能仍为英文（功能不受影响）。请反馈维护者。"
    }
    # 清理旧的 work-*（只清本工具生成的）
    Get-ChildItem -LiteralPath $localizeRoot -Directory -Filter 'work*' -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -ne $workDir } |
        ForEach-Object { try { Remove-TreeLong -Path $_.FullName } catch {} }
} else {
    Write-Info "已是最新，跳过补丁。"
}

# 写配置与版本
Write-InstallConfig -Config @{
    schemaVersion = 3
    mode          = $mode
    sourcePath    = $appDir
    installPath   = $targetApp
    version       = $version
    language      = $Language
    patchedAt     = (Get-Date).ToString('s')
}
Set-Content -LiteralPath $versionFile -Value $version -Encoding UTF8
Write-Log "安装完成 version=$version"

# 复制启动脚本到 localizeRoot（自包含）
foreach ($f in @('install.ps1', 'launch.ps1')) {  # 单文件版已内联全部辅助函数，只需这两个
    $srcF = Join-Path $scriptDir $f
    if (Test-Path -LiteralPath $srcF) {
        Copy-Item -LiteralPath $srcF -Destination (Join-Path $localizeRoot $f) -Force -ErrorAction SilentlyContinue
    }
}
# 生成的 launch.cmd 与仓库版一致：优先完整路径，不依赖 PATH
$cmdContent = "@echo off`r`nsetlocal`r`nset `"PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe`"`r`nif not exist `"%PS%`" set `"PS=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe`"`r`nif not exist `"%PS%`" set `"PS=powershell.exe`"`r`n`"%PS%`" -NoProfile -ExecutionPolicy Bypass -File `"%~dp0launch.ps1`"`r`nif errorlevel 1 pause`r`n"
Set-Content -LiteralPath (Join-Path $localizeRoot 'launch.cmd') -Value $cmdContent -Encoding ASCII

# 桌面快捷方式（新建，不替换原有）
if (-not $NoShortcut) {
    $desktop = [Environment]::GetFolderPath('Desktop')
    $exePath = Join-Path $targetApp 'ChatGPT.exe'
    $lnkPath = Join-Path $desktop 'Codex.lnk'
    if (-not (Test-Path -LiteralPath $exePath)) {
        $codexExe = Join-Path $targetApp 'resources\codex.exe'
        if (Test-Path -LiteralPath $codexExe) { $exePath = $codexExe }
    }
    if (Test-Path -LiteralPath $exePath) {
        $ws = New-Object -ComObject WScript.Shell
        $sc = $ws.CreateShortcut($lnkPath)
        $sc.TargetPath = Join-Path $localizeRoot 'launch.cmd'
        $sc.IconLocation = ($exePath + ',0')
        $sc.Description = '启动 Codex（中文本地化副本，原版保留，自动适配更新）'
        $sc.Save()
        Write-Ok "已创建桌面快捷方式：$lnkPath"
    }
}

Write-Ok "安装完成！以后请通过桌面『Codex』快捷方式启动（会自动适配更新）。"
Write-Ok "语言切换：启动后在 设置→General→Language 选择中文或 English 即可自由切换。"
if (-not $Silent) {
    $r = Read-Host "现在立即启动本地化版 Codex？[y/N]"
    if ($r -match '^[yY]') { & (Join-Path $localizeRoot 'launch.cmd') }
}
exit 0
