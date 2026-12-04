# 本文件由 build.ps1 自动生成，请勿直接编辑；修改 src\*.main.ps1 或辅助文件后重新生成。
#Requires -Version 5.1

param(
    [switch]$ForceUpdate,
    [string]$Language
)

# ==================== smo-banner.ps1 ====================
<#
.SYNOPSIS
  SMO 像素字终端横幅（MiniMax 风格：像素块大字 + 纵向真彩渐变 + 同位置暗化错位投影）
.DESCRIPTION
  两种用法：
    1) 直接运行:  powershell -File smo-banner.ps1
    2) 作为模块:  . .\smo-banner.ps1 ; Show-SmoBanner [-TopRgb '16,217,126'] [-BottomRgb '51,102,255']
  自动尝试开启控制台 ANSI 真彩色（Win10+ conhost / Windows Terminal），
  无控制台（管道/重定向）或开启失败时回退 16 色方案，不会输出乱码。
.NOTES
  需要 PowerShell 5.1+。文件必须保存为 UTF-8 with BOM（PS 5.1 才能正确读中文）。
#>

function Show-SmoBanner {
    param(
        [string]$TopRgb = '16,217,126',    # 顶部颜色 R,G,B（默认鲜绿）
        [string]$BottomRgb = '51,102,255'  # 底部颜色 R,G,B（默认亮蓝）
    )

    $smoRows = @(
        ' ██████   ███     ███   ██████ ',
        '██    ██  ████   ████  ██    ██',
        '██        ██ ██ ██ ██  ██    ██',
        ' ██████   ██  ███  ██  ██    ██',
        '      ██  ██   █   ██  ██    ██',
        '██    ██  ██       ██  ██    ██',
        ' ██████   ██       ██   ██████ '
    )

    # 尝试启用 ANSI 真彩色（ENABLE_VIRTUAL_TERMINAL_PROCESSING）
    $ansi = $false
    try {
        Add-Type -Namespace SmoBannerConsole -Name Native -ErrorAction Stop -MemberDefinition @"
[System.Runtime.InteropServices.DllImport("kernel32.dll")] public static extern System.IntPtr GetStdHandle(int h);
[System.Runtime.InteropServices.DllImport("kernel32.dll")] public static extern bool GetConsoleMode(System.IntPtr h, out int m);
[System.Runtime.InteropServices.DllImport("kernel32.dll")] public static extern bool SetConsoleMode(System.IntPtr h, int m);
"@
        $stdOut = [SmoBannerConsole.Native]::GetStdHandle(-11)
        $mode = 0
        if ([SmoBannerConsole.Native]::GetConsoleMode($stdOut, [ref]$mode)) {
            $ansi = [SmoBannerConsole.Native]::SetConsoleMode($stdOut, $mode -bor 0x4)
        }
    } catch {}

    $top = $TopRgb -split ','    | ForEach-Object { [int]$_ }
    $bot = $BottomRgb -split ',' | ForEach-Object { [int]$_ }
    $esc = [char]27
    $fallback16 = 'Green', 'Green', 'DarkCyan', 'Cyan', 'Cyan', 'Blue', 'Blue'

    Write-Host ''
    for ($r = 0; $r -le $smoRows.Count; $r++) {
        # 合并本行方块与上一行的错位投影：B=方块 E=投影
        $block = if ($r -lt $smoRows.Count) { $smoRows[$r] } else { '' }
        $echo  = if ($r -ge 1) { $smoRows[$r - 1] } else { '' }
        $cells = @()
        for ($c = 0; $c -le $smoRows[0].Length; $c++) {
            if ($c -lt $block.Length -and $block[$c] -eq [char]0x2588) { $cells += 'B' }
            elseif ($c -ge 1 -and ($c - 1) -lt $echo.Length -and $echo[$c - 1] -eq [char]0x2588) { $cells += 'E' }
            else { $cells += ' ' }
        }

        $rr = [Math]::Min($r, 6)
        $gR = [int]($top[0] + ($bot[0] - $top[0]) * $rr / 6)
        $gG = [int]($top[1] + ($bot[1] - $top[1]) * $rr / 6)
        $gB = [int]($top[2] + ($bot[2] - $top[2]) * $rr / 6)

        if ($ansi) {
            $eR = [int]($gR * 0.38); $eG = [int]($gG * 0.38); $eB = [int]($gB * 0.38)
            $line = '   '; $prev = ' '
            foreach ($cell in $cells) {
                if ($cell -ne $prev) {
                    if ($cell -eq 'B') { $line += "$esc[38;2;${gR};${gG};${gB}m" }
                    elseif ($cell -eq 'E') { $line += "$esc[38;2;${eR};${eG};${eB}m" }
                    $prev = $cell
                }
                if ($cell -eq ' ' ) { $line += ' ' } else { $line += [char]0x2588 }
            }
            Write-Host ($line + "$esc[0m")
        } else {
            $curText = '   '; $curColor = $null
            foreach ($cell in $cells) {
                if ($cell -eq 'B') { $ch = [char]0x2588; $co = $fallback16[$rr] }
                elseif ($cell -eq 'E') { $ch = [char]0x2588; $co = 'DarkBlue' }
                else { $ch = ' '; $co = $null }
                if ($co -ne $curColor) {
                    if ($curColor) { Write-Host $curText -NoNewline -ForegroundColor $curColor }
                    else { Write-Host $curText -NoNewline }
                    $curText = ''; $curColor = $co
                }
                $curText += $ch
            }
            if ($curColor) { Write-Host $curText -ForegroundColor $curColor }
            else { Write-Host $curText }
        }
    }
    Write-Host ''
}

# 直接作为脚本运行时自动展示；被 . 引入时只定义函数
if ($MyInvocation.InvocationName -ne '.') { Show-SmoBanner @args }


# ==================== asar-util.ps1 ====================
#Requires -Version 5.1
# asar 解包/打包工具（纯 .NET，PowerShell 5.1 兼容，无第三方依赖）

function Get-AsarProp {
    param($Obj, [string]$Name)
    if ($null -eq $Obj) { return $null }
    $p = $Obj.PSObject.Properties[$Name]
    if ($p) { return $p.Value }
    return $null
}

# 长路径支持：Windows 传统 API 限 260 字符，asar 内 node_modules 嵌套很深，需 \\?\ 前缀
function ConvertTo-LongPath {
    param([string]$Path)
    $full = [System.IO.Path]::GetFullPath($Path)
    if ($full.StartsWith('\\?\')) { return $full }
    return '\\?\' + $full
}

# 进度条节流：每 150ms 最多刷新一次
$script:progressSw = $null

# 共享 IO 缓冲区：逐文件新建 8MB 数组会导致大对象堆碎片化，
# 在内存紧张/32 位进程里直接 OutOfMemoryException。全局共享一个，失败自动降级。
# 注意：返回时必须用 , 前缀防 PowerShell 把 byte[] 在管道里拆成 800 万个元素。
$script:sharedBuf8 = $null
function Get-IoBuffer {
    if ($null -eq $script:sharedBuf8) {
        try { $script:sharedBuf8 = New-Object byte[] (8MB) }
        catch {
            try { $script:sharedBuf8 = New-Object byte[] (1MB) }
            catch { $script:sharedBuf8 = New-Object byte[] (64KB) }
        }
    }
    return ,$script:sharedBuf8
}

# CJK 字符在控制台占 2 格，按显示宽度截断，避免行尾换行把画面搞花
function Get-DisplayWidth {
    param([string]$s)
    $w = 0
    foreach ($ch in $s.ToCharArray()) { $w += $(if ([int]$ch -gt 0x2E7F) { 2 } else { 1 }) }
    return $w
}

function Write-ThrottledProgress {
    param([string]$Activity, [string]$Status, [double]$Percent)
    if ($null -eq $script:progressSw) { $script:progressSw = [System.Diagnostics.Stopwatch]::StartNew() }
    if ($script:progressSw.ElapsedMilliseconds -lt 150) { return }
    $script:progressSw.Restart()
    if ($Percent -lt 0) { $Percent = 0 }; if ($Percent -gt 100) { $Percent = 100 }
    if ([Console]::IsOutputRedirected) {
        # 无控制台（管道/重定向）：用进度流，不影响画面
        try { Write-Progress -Activity $Activity -Status $Status -PercentComplete $Percent } catch {}
        return
    }
    # 有控制台：在光标当前行用 \r 自绘进度条。
    # 不用 Write-Progress——PS 5.1 会把它画在控制台顶部，覆盖之前输出的横幅。
    try {
        $winW = [Console]::WindowWidth
        $barWidth = 20
        $filled = [int]($barWidth * $Percent / 100)
        # 空段用 ASCII '-'：GBK 控制台映射不出 ░ 会显示成问号（█ 在 GBK 中可用）
        $bar = ([string][char]0x2588) * $filled + '-' * ($barWidth - $filled)
        $line = ("  {0} [{1}] {2,5:N1}%  {3}" -f $Activity, $bar, $Percent, $Status)
        # 按显示宽度截断到窗口宽以内（防换行）
        $maxW = $winW - 2
        while ((Get-DisplayWidth $line) -gt $maxW -and $line.Length -gt 0) { $line = $line.Substring(0, $line.Length - 1) }
        $tail = $maxW - (Get-DisplayWidth $line)
        if ($tail -gt 0) { $line += ' ' * $tail }
        [Console]::Write("`r" + $line)
    } catch {}
}

function Complete-UtilProgress {
    param([string]$Activity)
    if ([Console]::IsOutputRedirected) {
        try { Write-Progress -Activity $Activity -Completed } catch {}
        return
    }
    # 清掉进度行，把光标还给下一行
    try {
        $blank = ' ' * ([Math]::Max(10, [Console]::WindowWidth - 2))
        [Console]::Write("`r" + $blank + "`r`n")
    } catch {}
}

# 长路径安全删除目录（Remove-Item 对 >260 字符路径会失败）
function Remove-TreeLong {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return }
    $p = ConvertTo-LongPath $Path
    & cmd.exe /c "rd /s /q `"$p`"" 2>$null | Out-Null
    if (Test-Path -LiteralPath $Path) {
        Remove-Item -LiteralPath $Path -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Read-AsarHeader {
    param([string]$AsarPath)
    $fs = [System.IO.File]::OpenRead($AsarPath)
    try {
        $br = New-Object System.IO.BinaryReader($fs)
        $u0 = $br.ReadUInt32(); $u1 = $br.ReadUInt32(); $u2 = $br.ReadUInt32(); $u3 = $br.ReadUInt32()
        foreach ($len in @($u3, $u2, $u1)) {
            if ($len -le 0 -or $len -gt 256MB) { continue }
            $fs.Seek(16, [System.IO.SeekOrigin]::Begin) | Out-Null
            $jsonBytes = $br.ReadBytes([int]$len)
            $json = [System.Text.Encoding]::UTF8.GetString($jsonBytes)
            try {
                $obj = $json | ConvertFrom-Json
                # chromium pickle 会把头部 JSON 补零到 4 字节对齐，数据区起点 = 16 + jsonLen + pad
                $pad = 0
                if ($len -eq $u3) { $pad = [int]($u2 - $u3 - 4); if ($pad -lt 0 -or $pad -gt 3) { $pad = 0 } }
                return @{ JsonLen = [long]$len; Json = $obj; DataOffset = [long](16 + $len + $pad); Pad = $pad }
            } catch { }
        }
        throw "无法解析 asar 头部: $AsarPath"
    } finally { $fs.Dispose() }
}

# 计算单个文件的 asar integrity（整文件 SHA256 + 每 4MB 块 SHA256）
function Get-FileIntegrity {
    param([string]$Path)
    $blockSize = 4194304
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $fs = [System.IO.File]::OpenRead((ConvertTo-LongPath $Path))
    try {
        $blocks = New-Object System.Collections.ArrayList
        # 共享 4MB 块缓冲，避免逐文件分配导致 LOH 碎片化
        if ($null -eq $script:sharedBuf4) { $script:sharedBuf4 = New-Object byte[] ($blockSize) }
        $buf = $script:sharedBuf4
        $bsha = [System.Security.Cryptography.SHA256]::Create()
        while (($r = $fs.Read($buf, 0, $buf.Length)) -gt 0) {
            $sha.TransformBlock($buf, 0, $r, $buf, 0) | Out-Null
            $bsha.Initialize() | Out-Null
            $bh = $bsha.ComputeHash($buf, 0, $r)
            [void]$blocks.Add((-join ($bh | ForEach-Object { $_.ToString('x2') })))
        }
        $sha.TransformFinalBlock((New-Object byte[] 0), 0, 0) | Out-Null
        $whole = -join ($sha.Hash | ForEach-Object { $_.ToString('x2') })
        $bsha.Dispose()
    } finally { $fs.Dispose(); $sha.Dispose() }
    return [ordered]@{ algorithm = 'SHA256'; hash = $whole; blockSize = $blockSize; blocks = @($blocks.ToArray()) }
}

function Expand-Asar {
    param([string]$AsarPath, [string]$OutDir, [switch]$Force)
    if (Test-Path -LiteralPath $OutDir) {
        if ($Force) {
            $full = [System.IO.Path]::GetFullPath($OutDir).TrimEnd('\')
            $root = [System.IO.Path]::GetPathRoot($full).TrimEnd('\')
            if ([string]::IsNullOrWhiteSpace($full) -or $full -eq $root -or $full -ieq $env:USERPROFILE -or $full -like '*\WindowsApps\*') {
                throw "拒绝删除危险路径: $full"
            }
            Remove-TreeLong -Path $full
        } else {
            throw "目标已存在: $OutDir（用 -Force 覆盖）"
        }
    }
    New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
    $hdr = Read-AsarHeader -AsarPath $AsarPath
    # 预统计文件总数用于进度条（只走头部 JSON，不读数据区）
    $script:expandTotal = 0
    function Measure-Node { param($Node)
        $files = Get-AsarProp $Node 'files'
        if ($null -ne $files) { foreach ($p in $files.PSObject.Properties) { Measure-Node $p.Value }; return }
        if (-not (Get-AsarProp $Node 'unpacked')) { $script:expandTotal++ }
    }
    Measure-Node $hdr.Json
    $fs = [System.IO.File]::OpenRead($AsarPath)
    try {
        $script:expandedFiles = 0
        $script:expandedBytes = [long]0
        $script:expandedUnpacked = 0

        function Walk-Node {
            param($Node, [string]$Rel, $Stream, [long]$DataOffset, [string]$OutRoot)
            $files = Get-AsarProp $Node 'files'
            if ($null -ne $files) {
                foreach ($p in $files.PSObject.Properties) {
                    Walk-Node -Node $p.Value -Rel $(if ([string]::IsNullOrEmpty($Rel)) { $p.Name } else { Join-Path $Rel $p.Name }) -Stream $Stream -DataOffset $DataOffset -OutRoot $OutRoot
                }
                return
            }
            $unpacked = Get-AsarProp $Node 'unpacked'
            if ($unpacked) { $script:expandedUnpacked++; return }
            $offset = [long](Get-AsarProp $Node 'offset')
            $size = [long](Get-AsarProp $Node 'size')
            $outPath = Join-Path $OutRoot $Rel
            $dir = Split-Path $outPath
            if (-not [System.IO.Directory]::Exists($dir)) { [System.IO.Directory]::CreateDirectory((ConvertTo-LongPath $dir)) | Out-Null }
            $Stream.Seek($DataOffset + $offset, [System.IO.SeekOrigin]::Begin) | Out-Null
            $out = [System.IO.File]::Create((ConvertTo-LongPath $outPath))
            try {
                $buf = Get-IoBuffer
                $remaining = $size
                while ($remaining -gt 0) {
                    $toRead = [int][Math]::Min($remaining, $buf.Length)
                    $r = $Stream.Read($buf, 0, $toRead)
                    if ($r -le 0) { throw "读取失败 @ $Rel" }
                    $out.Write($buf, 0, $r)
                    $remaining -= $r
                    $script:expandedBytes += $r
                }
                $script:expandedFiles++
            } finally { $out.Dispose() }
            Write-ThrottledProgress -Activity '解包 app.asar' -Status ("{0}/{1} 个文件" -f $script:expandedFiles, $script:expandTotal) -Percent (100.0 * $script:expandedFiles / [Math]::Max(1, $script:expandTotal))
        }

        Walk-Node -Node $hdr.Json -Rel '' -Stream $fs -DataOffset $hdr.DataOffset -OutRoot $OutDir
        Complete-UtilProgress -Activity '解包 app.asar'
        Write-Output ("解包完成: 文件 {0} 个, 字节 {1:N1} MB, unpacked 标记 {2} 个" -f $script:expandedFiles, ($script:expandedBytes/1MB), $script:expandedUnpacked)
    } finally { $fs.Dispose() }
}

function New-Asar {
    param([string]$InDir, [string]$OutPath, [string]$OriginalAsar, [switch]$Force)
    if ((Test-Path -LiteralPath $OutPath) -and -not $Force) { throw "输出已存在: $OutPath" }

    # 收集原 asar 中 unpacked 标记的相对路径
    $script:unpackedSet = @{}
    if ($OriginalAsar) {
        $ohdr = Read-AsarHeader -AsarPath $OriginalAsar
        function Collect-Unpacked {
            param($Node, [string]$Rel)
            $files = Get-AsarProp $Node 'files'
            if ($null -ne $files) {
                foreach ($p in $files.PSObject.Properties) {
                    $childRel = if ([string]::IsNullOrEmpty($Rel)) { $p.Name } else { Join-Path $Rel $p.Name }
                    Collect-Unpacked -Node $p.Value -Rel $childRel
                }
                return
            }
            if (Get-AsarProp $Node 'unpacked') {
                $sz = Get-AsarProp $Node 'size'
                # 保留原始 integrity（unpacked 文件内容不变，哈希依旧有效）
                $ig = Get-AsarProp $Node 'integrity'
                $script:unpackedSet[$Rel] = @{ Size = $(if ($null -ne $sz) { [long]$sz } else { 0 }); Integrity = $ig }
            }
        }
        Collect-Unpacked -Node $ohdr.Json -Rel ''
        Write-Output ("unpacked 条目: " + $script:unpackedSet.Count)
    }

    $script:packedFiles = 0
    $script:packedBytes = [long]0
    $script:hashedFiles = 0
    # 预统计文件总数用于进度条
    $script:hashTotal = 0
    try {
        foreach ($f in [System.IO.Directory]::EnumerateFiles((ConvertTo-LongPath $InDir), '*', [System.IO.SearchOption]::AllDirectories)) { $script:hashTotal++ }
    } catch {}

    function Build-Node {
        param([string]$Path, [string]$Rel)
        $item = Get-Item -LiteralPath (ConvertTo-LongPath $Path)
        if ($item.PSIsContainer) {
            $children = Get-ChildItem -LiteralPath (ConvertTo-LongPath $Path) -Force
            $files = @{}
            foreach ($c in $children) {
                $childRel = if ([string]::IsNullOrEmpty($Rel)) { $c.Name } else { Join-Path $Rel $c.Name }
                $files[$c.Name] = Build-Node -Path $c.FullName -Rel $childRel
            }
            return @{ 'files' = $files }
        } else {
            $len = $item.Length
            if ($script:unpackedSet.ContainsKey($Rel)) {
                $entry = @{ 'size' = $len; 'unpacked' = $true }
                $ig0 = $script:unpackedSet[$Rel].Integrity
                if ($null -ne $ig0) { $entry['integrity'] = $ig0 }
                return $entry
            } else {
                $off = $script:packedBytes
                $script:packedBytes += $len
                $script:packedFiles++
                # 逐文件 integrity：Electron 开启 asar 完整性校验后读文件会核对
                $ig = Get-FileIntegrity -Path $Path
                $script:hashedFiles++
                Write-ThrottledProgress -Activity '重打包 app.asar（1/2）计算文件校验' -Status ("{0}/{1} 个文件" -f $script:hashedFiles, $script:hashTotal) -Percent (100.0 * $script:hashedFiles / [Math]::Max(1, $script:hashTotal))
                return @{ 'size' = $len; 'offset' = [string]$off; 'integrity' = $ig }
            }
        }
    }

    $header = Build-Node -Path $InDir -Rel ''
    Complete-UtilProgress -Activity '重打包 app.asar（1/2）计算文件校验'

    # 把 unpacked 文件条目补回头部（这些文件不在 asar 数据内，在 app.asar.unpacked）
    # 把 unpacked 文件条目补回头部（这些文件不在 asar 数据内，在 app.asar.unpacked）
    function Add-UnpackedEntries {
        param($Root, [hashtable]$Map)
        foreach ($uRel in @($Map.Keys)) {
            $parts = $uRel -split '\\'
            $node = $Root
            for ($i = 0; $i -lt $parts.Count - 1; $i++) {
                if (-not $node.ContainsKey('files')) { $node['files'] = @{} }
                $files = $node['files']
                $seg = $parts[$i]
                if (-not $files.ContainsKey($seg)) { $files[$seg] = @{ 'files' = @{} } }
                $node = $files[$seg]
            }
            if (-not $node.ContainsKey('files')) { $node['files'] = @{} }
            $files = $node['files']
            $leaf = $parts[-1]
            if (-not $files.ContainsKey($leaf)) {
                $entry = @{ 'size' = $Map[$uRel].Size; 'unpacked' = $true }
                if ($null -ne $Map[$uRel].Integrity) { $entry['integrity'] = $Map[$uRel].Integrity }
                $files[$leaf] = $entry
            }
        }
    }
    Add-UnpackedEntries -Root $header -Map $script:unpackedSet
    $json = $header | ConvertTo-Json -Depth 100 -Compress
    $jsonBytes = [System.Text.Encoding]::UTF8.GetBytes($json)

    $out = [System.IO.File]::Create($OutPath)
    try {
        $bw = New-Object System.IO.BinaryWriter($out)
        # chromium pickle 布局：头部 JSON 补零到 4 字节对齐，三个长度字段需与实际一致
        $pad = (4 - ($jsonBytes.Length % 4)) % 4
        $bw.Write([uint32]4)
        $bw.Write([uint32]($jsonBytes.Length + $pad + 8))
        $bw.Write([uint32]($jsonBytes.Length + $pad + 4))
        $bw.Write([uint32]$jsonBytes.Length)
        $bw.Write($jsonBytes)
        for ($i = 0; $i -lt $pad; $i++) { $bw.Write([byte]0) }

    $script:writtenBytes = [long]0
    function Write-Data {
        param([string]$Path, [string]$Rel, $Writer)
        $item = Get-Item -LiteralPath (ConvertTo-LongPath $Path)
        if ($item.PSIsContainer) {
            foreach ($c in (Get-ChildItem -LiteralPath (ConvertTo-LongPath $Path) -Force)) {
                $childRel = if ([string]::IsNullOrEmpty($Rel)) { $c.Name } else { Join-Path $Rel $c.Name }
                Write-Data -Path $c.FullName -Rel $childRel -Writer $Writer
            }
        } else {
            if (-not $script:unpackedSet.ContainsKey($Rel)) {
                $in = [System.IO.File]::OpenRead((ConvertTo-LongPath $Path))
                    try {
                        $buf = Get-IoBuffer
                        while (($r = $in.Read($buf,0,$buf.Length)) -gt 0) {
                            $Writer.Write($buf,0,$r)
                            $script:writtenBytes += $r
                            Write-ThrottledProgress -Activity '重打包 app.asar（2/2）写入数据' -Status ("{0:N0}/{1:N0} MB" -f ($script:writtenBytes/1MB), ($script:packedBytes/1MB)) -Percent (100.0 * $script:writtenBytes / [Math]::Max([long]1, $script:packedBytes))
                        }
                    } finally { $in.Dispose() }
                }
            }
        }
        Write-Data -Path $InDir -Rel '' -Writer $bw
        $bw.Flush()
        Complete-UtilProgress -Activity '重打包 app.asar（2/2）写入数据'
    } finally { $out.Dispose() }

    $fi = Get-Item -LiteralPath $OutPath
    Write-Output ("打包完成: {0} 个打包文件, {1:N1} MB, 输出 {2}" -f $script:packedFiles, ($fi.Length/1MB), $OutPath)
}










# ==================== launch.main.ps1 ====================
<#
.SYNOPSIS
  Codex 本地化版启动器（开源通用版）
.DESCRIPTION
  1) 读取安装配置 install.json（由 install.ps1 生成）
  2) 自动检测 Codex 版本变化，变化时静默重新打补丁（无需任何权限）
  3) 关闭正在运行的 Codex 进程（路径校验后）
  4) 启动本地化副本/目录
.PARAMETER ForceUpdate  强制先重新本地化再启动
.PARAMETER Language     覆盖启动语言（如 zh-CN / en，默认用安装时配置）
#>
[CmdletBinding()]


$ErrorActionPreference = 'Stop'

# 输出加兜底：控制台 UTF-8 代码页下彩色中文输出可能触发 conhost bug（见 install.ps1 注释）
function Write-Info { param([string]$m) try { Write-Host "[信息] $m" -ForegroundColor Cyan } catch { try { [System.Console]::WriteLine("[信息] $m") } catch {} } }
function Write-Ok   { param([string]$m) try { Write-Host "[成功] $m" -ForegroundColor Green } catch { try { [System.Console]::WriteLine("[成功] $m") } catch {} } }
function Write-Warn { param([string]$m) try { Write-Host "[警告] $m" -ForegroundColor Yellow } catch { try { [System.Console]::WriteLine("[警告] $m") } catch {} } }
function Write-Err  { param([string]$m) try { Write-Host "[错误] $m" -ForegroundColor Red } catch { try { [System.Console]::WriteLine("[错误] $m") } catch {} } }

$userProfile = [Environment]::GetFolderPath('UserProfile')
if ([string]::IsNullOrWhiteSpace($userProfile)) { $userProfile = $env:USERPROFILE }
$localizeRoot = $env:CODEX_LOCALIZE_ROOT
if ([string]::IsNullOrWhiteSpace($localizeRoot)) { $localizeRoot = Join-Path $userProfile '.codex\codex-localized' }
# 若本脚本所在目录就是安装根（含 install.json），优先用它——
# 桌面快捷方式指向的 launch.cmd 就在安装根里，天然识别非 C 盘的安装位置
if (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'install.json')) { $localizeRoot = $PSScriptRoot }
$localizeRoot = [System.IO.Path]::GetFullPath($localizeRoot)
$legacyRoot   = Join-Path $userProfile '.codex\zh-cn-patched'
$configFile   = Join-Path $localizeRoot 'install.json'
$scriptDir    = $PSScriptRoot

# 注意：本文件为 launch.main.ps1（主流程）。最终 launch.ps1 由 build.ps1 生成：
# 内联全部辅助函数，不点引入（dot-source 在受限语言模式下会被拒绝）。

function Get-CodexVersionFromDir {
    param([string]$AppDir)
    $leaf = Split-Path (Split-Path $AppDir -Parent) -Leaf
    if ($leaf -match 'OpenAI\.Codex_([0-9][0-9.]*)') { return $Matches[1] }
    $pkg = Get-AppxPackage -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'OpenAI.*Codex|^Codex$' } | Select-Object -First 1
    if ($pkg -and $pkg.Version) { return $pkg.Version }
    return 'unknown'
}

function Get-StoreAppDir {
    try {
        $pkg = Get-AppxPackage -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'OpenAI.*Codex|^Codex$' } | Select-Object -First 1
        if ($pkg -and $pkg.InstallLocation) {
            foreach ($p in @((Join-Path $pkg.InstallLocation 'app'), $pkg.InstallLocation)) {
                if ((Test-Path -LiteralPath (Join-Path $p 'resources\app.asar')) -and (Test-Path -LiteralPath (Join-Path $p 'ChatGPT.exe'))) {
                    return (Get-Item -LiteralPath $p).FullName
                }
            }
        }
    } catch {}
    try {
        $dirs = Get-ChildItem -LiteralPath "$env:ProgramFiles\WindowsApps" -Directory -Filter 'OpenAI.Codex*' -ErrorAction SilentlyContinue
        foreach ($d in $dirs) {
            foreach ($p in @((Join-Path $d.FullName 'app'), $d.FullName)) {
                if ((Test-Path -LiteralPath (Join-Path $p 'resources\app.asar')) -and (Test-Path -LiteralPath (Join-Path $p 'ChatGPT.exe'))) {
                    return (Get-Item -LiteralPath $p).FullName
                }
            }
        }
    } catch {}
    return $null
}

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
    # 按可执行文件路径匹配：副本目录下的 node.exe 等子进程也需一并关闭
    $victims = @(Get-ProcessesUnderRoots -Roots $Roots)
    if ($victims.Count -eq 0) { return }
    Write-Info ("检测到 {0} 个 Codex 进程，准备关闭..." -f $victims.Count)
    foreach ($p in $victims) { try { $p.CloseMainWindow() | Out-Null } catch {} }
    Start-Sleep -Seconds 3
    # 循环强杀并验证清空：覆盖副本前必须确保目录下没有活进程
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

# ---------- 主流程 ----------
try { Show-SmoBanner } catch {}
Write-Info "Codex 中文本地化版启动器  |  arronfan23/Codex-Chinese"

# 读取配置（兼容旧副本：无配置但存在 zh-cn-patched 时，提示先运行新安装器迁移）
$config = $null
if (Test-Path -LiteralPath $configFile) {
    try { $config = Get-Content -LiteralPath $configFile -Raw -Encoding UTF8 | ConvertFrom-Json } catch {}
}
if (-not $config) {
    $legacyApp = Join-Path $legacyRoot 'app'
    if (Test-Path -LiteralPath (Join-Path $legacyApp 'ChatGPT.exe')) {
        Write-Info "检测到旧版汉化副本（zh-cn-patched）。为使用新配置，请先运行一次 install.cmd 完成迁移。"
    } else {
        Write-Err "未找到本地化配置。请先运行 install.cmd。"
        exit 1
    }
}

$targetApp = $null
$sourceApp = $null
if ($config) {
    $targetApp = $config.installPath
    $sourceApp = $config.sourcePath
    $lang = if ($Language) { $Language } else { $config.language }
} else {
    $targetApp = $legacyApp
    $lang = 'zh-CN'
}

if (-not (Test-Path -LiteralPath (Join-Path $targetApp 'ChatGPT.exe'))) {
    Write-Err "本地化目标缺失：$targetApp。请重新运行 install.cmd。"
    exit 1
}

# 版本变化检测
$needReinstall = $ForceUpdate
if (-not $needReinstall -and $config) {
    try {
        $current = $null
        if ($config.mode -eq 'store-copy') {
            $storeDir = Get-StoreAppDir
            if ($storeDir) { $current = Get-CodexVersionFromDir -AppDir $storeDir }
        } else {
            $current = Get-CodexVersionFromDir -AppDir $targetApp
        }
        if ($current -and $current -ne $config.version) {
            Write-Info "版本变化：$($config.version) -> $current，需要重新本地化。"
            $needReinstall = $true
        }
    } catch {}
}

# 关闭旧进程（原版 + 本地化目标）
$roots = @($targetApp)
if ($sourceApp) { $roots += $sourceApp }
if ($config -and $config.mode -eq 'store-copy') { $storeDir = Get-StoreAppDir; if ($storeDir) { $roots += $storeDir } }
Stop-CodexProcesses -Roots $roots

if ($needReinstall) {
    Write-Info "正在自动重新本地化（静默）..."
    $installer = Join-Path $localizeRoot 'install.ps1'
    if (-not (Test-Path -LiteralPath $installer)) { $installer = Join-Path $scriptDir 'install.ps1' }
    if (-not (Test-Path -LiteralPath $installer)) { $installer = Join-Path $PSScriptRoot '..\src\install.ps1' }
    if (-not (Test-Path -LiteralPath $installer)) {
        Write-Err "找不到 install.ps1，无法自动更新。请重新运行 install.cmd。"
        exit 1
    }
    & $installer -Silent -NoShortcut -Language $lang
    if ($LASTEXITCODE -ne 0) { Write-Err "自动重新本地化失败（退出码 $LASTEXITCODE）。"; exit 1 }
    Write-Ok "自动重新本地化完成"
    # 重新读取配置（路径可能变化）
    if (Test-Path -LiteralPath $configFile) { try { $config = Get-Content -LiteralPath $configFile -Raw -Encoding UTF8 | ConvertFrom-Json } catch {} }
    if ($config) { $targetApp = $config.installPath }
}

$exePath = Join-Path $targetApp 'ChatGPT.exe'
if (-not (Test-Path -LiteralPath $exePath)) { Write-Err "启动文件缺失：$exePath"; exit 1 }

# --no-sandbox：部分机器的 Chromium GPU 沙箱会报 0xC0000022（拒绝访问）导致副本崩溃
$argLine = '--no-sandbox'
if ($lang) { $argLine = "--no-sandbox --lang=$lang" }
Write-Info "启动：$exePath $argLine"
# 启动策略：先试包身份注入（在独立子进程中，崩溃不拖垮启动器），
# 未生效再直接启动。部分版本/机器直接启动副本会报"该进程没有程序包标识符"。
$args = @()
if ($argLine) { $args += $argLine }

function Get-CodexPackageInfo {
    try {
        $pkg = Get-AppxPackage -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'OpenAI.*Codex|^Codex$' } | Select-Object -First 1
        if (-not $pkg) { return $null }
        $appId = $null
        try {
            $manifest = Get-AppxPackageManifest $pkg
            $appId = @($manifest.Package.Applications.Application)[0].Id
        } catch {}
        if (-not $appId) { $appId = 'App' }
        return @{ Pfn = $pkg.PackageFamilyName; AppId = $appId }
    } catch { return $null }
}

$started = $false
$pinfo = Get-CodexPackageInfo
if ($pinfo) {
    Write-Info "尝试包身份注入启动（独立子进程，失败自动回退直接启动）..."
    $childCmd = "Invoke-CommandInDesktopPackage -PackageFamilyName '$($pinfo.Pfn)' -AppId '$($pinfo.AppId)' -Command '$exePath' -Args '$argLine'"
    try {
        $cp = Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', $childCmd) -PassThru -WindowStyle Hidden
        $deadline = (Get-Date).AddSeconds(12)
        while (-not $cp.HasExited -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 500 }
        if (-not $cp.HasExited) { try { $cp.Kill() } catch {} }
        Start-Sleep -Seconds 3
        $alive = @(Get-ProcessesUnderRoots -Roots @($targetApp))
        if ($alive.Count -gt 0) {
            $started = $true
            Write-Ok "已通过包身份注入启动。"
        } else {
            Write-Info "注入未生效，回退直接启动 ..."
        }
    } catch {
        Write-Info "注入失败（$($_.Exception.Message)），回退直接启动 ..."
    }
}
if (-not $started) {
    try {
        Start-Process -FilePath $exePath -ArgumentList $args
    } catch {
        if ($_.Exception.Message -match 'Application Control|应用程序控制') {
            Write-Err "本机的应用程序控制策略（WDAC / Smart App Control / AppLocker）拦截了副本的启动。"
            Write-Warn "原因：汉化需要修改 app.asar 并同步 exe 哈希，这会使 ChatGPT.exe 的数字签名失效；"
            Write-Warn "开启应用控制的机器会拒绝运行签名失效的程序。这是系统安全策略，不是工具 bug。"
            Write-Warn "解决办法（任选其一）："
            Write-Warn "  1) Windows 11：设置 → 隐私和安全性 → Smart App Control → 关闭（关闭后不可再自动开启，请自行权衡）；"
            Write-Warn "  2) 企业/受管机器：请管理员在 WDAC/AppLocker 策略中将以下路径加入允许列表："
            Write-Warn "     $exePath"
            Write-Warn "  3) 使用原版 Codex（开始菜单入口不受影响，仅界面为英文）。"
        }
        throw
    }
}
# 启动后存活检测：副本若崩溃，明确提示（不擅自改开英文原版，
# 免得用户误以为"汉化没生效"）
Start-Sleep -Seconds 8
$alive = @(Get-ProcessesUnderRoots -Roots @($targetApp))
if ($alive.Count -eq 0) {
    Write-Err "本地化副本未能保持运行（已带 --no-sandbox 启动）。"
    Write-Warn "请把本窗口的报错内容反馈给维护者以适配当前 Codex 版本。"
    Write-Warn "如急用，可从开始菜单手动打开原版 Codex（界面英文）。"
    exit 0
}
Write-Ok "已启动。语言可在 设置→General→Language 自由切换。"
exit 0


