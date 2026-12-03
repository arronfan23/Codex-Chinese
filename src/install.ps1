# 本文件由 build.ps1 自动生成，请勿直接编辑；修改 src\*.main.ps1 或辅助文件后重新生成。
#Requires -Version 5.1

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










# ==================== patch-rules.ps1 ====================
#Requires -Version 5.1
<#
.SYNOPSIS
  Codex 本地化补丁规则库（多版本兼容 + 自动诊断）
.DESCRIPTION
  定义针对 Codex 桌面版 app.asar 内 JS 的补丁点规则。
  每条规则 = 在指定目录范围的 *.js 中做字符串替换。
  Critical 规则未命中 => 界面一定不会本地化，需提示用户并提供诊断片段。
  规则按"内容"搜索，不依赖带哈希的文件名，因此跨版本仍可用。
#>

function Get-CodexPatchRules {
    return @(
        @{
            Scope    = 'webview\assets'
            Pattern  = '.get(`enable_i18n`,!1)'
            Replace  = '.get(`enable_i18n`,!0)'
            Already  = '.get(`enable_i18n`,!0)'
            Desc     = '开启官方多语言开关 enable_i18n（关键，否则界面永远英文；泛化匹配，兼容变量名混淆变化）'
            Critical = $true
        },
        @{
            Scope    = 'webview\assets'
            Pattern  = '.get("enable_i18n",!1)'
            Replace  = '.get("enable_i18n",!0)'
            Already  = '.get("enable_i18n",!0)'
            Desc     = '开启官方多语言开关 enable_i18n（双引号形态，26.1029+）'
            Critical = $true
        },
        @{
            Scope    = '.vite\build'
            Pattern  = 'getLocale():`en`'
            Replace  = 'getLocale():`zh-CN`'
            Already  = 'getLocale():`zh-CN`'
            Desc     = 'getLocale 回退语言 en -> zh-CN（26.930.x 实测命中）'
            Critical = $false
        },
        @{
            Scope    = '.vite\build'
            Pattern  = 'getLocale():"en"'
            Replace  = 'getLocale():"zh-CN"'
            Already  = 'getLocale():"zh-CN"'
            Desc     = 'getLocale 回退语言 en -> zh-CN（双引号形态，26.1027+）'
            Critical = $false
        },
        @{
            Scope    = '.vite\build'
            Pattern  = 'xte=`en`'
            Replace  = 'xte=`zh-CN`'
            Already  = 'xte=`zh-CN`'
            Desc     = '默认语言 en -> zh-CN（旧版本兼容）'
            Critical = $false
        }
    )
}

# 对单条规则执行补丁（Apply 为 $false 时只检测不写入）
function Invoke-CodexPatchRule {
    param(
        [string]$ExtractedDir,
        [hashtable]$Rule,
        [switch]$Apply
    )
    $scopeDir = Join-Path $ExtractedDir $Rule.Scope
    if (-not (Test-Path -LiteralPath $scopeDir)) { return @{ Hits = 0; Files = @() } }
    $hits = 0
    $alreadyHits = 0
    $patchedFiles = @()
    foreach ($js in (Get-ChildItem -LiteralPath $scopeDir -Filter '*.js' -File)) {
        $text = [System.IO.File]::ReadAllText($js.FullName)
        $hasPattern = $text.Contains($Rule.Pattern)
        if (-not $hasPattern -and $Rule.Already -and $text.Contains($Rule.Already)) { $alreadyHits++ }
        if (-not $hasPattern) { continue }
        $hits++
        if ($Apply) {
            $new = $text.Replace($Rule.Pattern, $Rule.Replace)
            if ($new -ne $text) {
                [System.IO.File]::WriteAllText($js.FullName, $new, (New-Object System.Text.UTF8Encoding($false)))
                $patchedFiles += $js.Name
            }
        } else {
            $patchedFiles += $js.Name
        }
    }
    return @{ Hits = $hits; AlreadyHits = $alreadyHits; Files = $patchedFiles }
}

# 对全部规则执行补丁，返回汇总结果
function Invoke-CodexAllPatches {
    param(
        [string]$ExtractedDir,
        [switch]$Apply
    )
    $rules = Get-CodexPatchRules
    $results = @()
    foreach ($r in $rules) {
        $res = Invoke-CodexPatchRule -ExtractedDir $ExtractedDir -Rule $r -Apply:$Apply
        $results += [pscustomobject]@{
            Scope    = $r.Scope
            Pattern  = $r.Pattern
            Desc     = $r.Desc
            Critical = $r.Critical
            Hits     = $res.Hits
            AlreadyHits = $res.AlreadyHits
            Files    = ($res.Files -join ', ')
        }
    }
    return $results
}

# 诊断：Critical 规则未命中时，在相关 JS 中提取语言相关上下文，便于维护者更新规则
function Find-LocaleContext {
    param([string]$ExtractedDir)
    $roots = @('webview\assets', '.vite\build')
    $keywords = @('enable_i18n', 'getLocale', 'locale_source', 'IntlProvider')
    $snippets = @()
    foreach ($r in $roots) {
        $dir = Join-Path $ExtractedDir $r
        if (-not (Test-Path -LiteralPath $dir)) { continue }
        foreach ($js in (Get-ChildItem -LiteralPath $dir -Filter '*.js' -File)) {
            $text = [System.IO.File]::ReadAllText($js.FullName)
            foreach ($kw in $keywords) {
                $i = $text.IndexOf($kw)
                if ($i -ge 0) {
                    $start = [Math]::Max(0, $i - 120)
                    $len = [Math]::Min(360, $text.Length - $start)
                    $snippet = $text.Substring($start, $len)
                    $snippets += "[$($r)\$($js.Name)] ... $snippet ..."
                    break
                }
            }
        }
    }
    return $snippets
}


# ==================== surgical-patch.ps1 ====================
#Requires -Version 5.1
<#
.SYNOPSIS
  asar 外科手术式定长补丁（快速通道）
.DESCRIPTION
  核心补丁点是定长替换（如 enable_i18n 的 !1 -> !0），因此可以：
    1) 流式扫描 asar 数据区，定位模式字节偏移；
    2) 反查命中位置属于哪个文件 entry（offset/size 区间）；
    3) 原地覆写字节（文件长度不变，所有 offset 保持有效）；
    4) 重算该文件的 integrity（整文件 SHA256 + 4MB 分块），在头部 JSON 文本中
       定长替换旧哈希值（64 hex 换 64 hex，头部长度不变）；
    5) 头部哈希由 Sync-ExeAsarIntegrity 重新同步进 exe。
  全程无需解包/重打包，秒级完成。任何一步不符合预期即返回 $false，
  调用方回退到全量解包重打包流程。
#>

# 规则要求：Pattern 与 Replace 必须等长
function Get-SurgicalRules {
    return @(
        @{
            Pattern  = [System.Text.Encoding]::UTF8.GetBytes('.get(`enable_i18n`,!1)')
            Replace  = [System.Text.Encoding]::UTF8.GetBytes('.get(`enable_i18n`,!0)')
            Already  = [System.Text.Encoding]::UTF8.GetBytes('.get(`enable_i18n`,!0)')
            Desc     = '开启官方多语言开关 enable_i18n'
        }
        ,@{
            Pattern  = [System.Text.Encoding]::UTF8.GetBytes('.get("enable_i18n",!1)')
            Replace  = [System.Text.Encoding]::UTF8.GetBytes('.get("enable_i18n",!0)')
            Already  = [System.Text.Encoding]::UTF8.GetBytes('.get("enable_i18n",!0)')
            Desc     = '开启官方多语言开关 enable_i18n（双引号形态，26.1029+）'
        }
        ,@{
            # 默认语言回退 en -> zh：定长替换（新版有 "zh" -> "zh-CN" 归一化映射，等效中文）
            Pattern  = [System.Text.Encoding]::UTF8.GetBytes('getLocale():`en`')
            Replace  = [System.Text.Encoding]::UTF8.GetBytes('getLocale():`zh`')
            Already  = [System.Text.Encoding]::UTF8.GetBytes('getLocale():`zh`')
            Desc     = '默认语言回退 en -> zh（定长，归一化为 zh-CN）'
        }
        ,@{
            Pattern  = [System.Text.Encoding]::UTF8.GetBytes('getLocale():"en"')
            Replace  = [System.Text.Encoding]::UTF8.GetBytes('getLocale():"zh"')
            Already  = [System.Text.Encoding]::UTF8.GetBytes('getLocale():"zh"')
            Desc     = '默认语言回退 en -> zh（双引号形态，定长）'
        }
    )
}

# 流式搜索：在流中找所有 needle 偏移（分块 + 重叠处理）
function Find-AllOffsets {
    param([System.IO.Stream]$Stream, [byte[]]$Needle, [long]$StartAt, [long]$EndAt)
    $found = New-Object System.Collections.ArrayList
    $chunkSize = 64MB
    $buf = New-Object byte[] ($chunkSize + $Needle.Length)
    $carry = 0
    $pos = $StartAt
    $needleStr = [System.Text.Encoding]::ASCII.GetString($Needle)
    $Stream.Seek($StartAt, [System.IO.SeekOrigin]::Begin) | Out-Null
    while ($pos -lt $EndAt) {
        $toRead = [int][Math]::Min($chunkSize, $EndAt - $pos) + $carry
        $read = $Stream.Read($buf, $carry, $toRead - $carry)
        if ($read -le 0) { break }
        $total = $carry + $read
        $text = [System.Text.Encoding]::ASCII.GetString($buf, 0, $total)
        $idx = 0
        while (($idx = $text.IndexOf($needleStr, $idx)) -ge 0) {
            $p = ($pos - $carry) + $idx
            # 去重：完整落在上一个分块已搜索范围内的命中跳过
            if ($pos -eq $StartAt -or ($p + $needleStr.Length) -gt $pos) { [void]$found.Add($p) }
            $idx += $needleStr.Length
        }
        # 保留末尾 needle.Length-1 字节作为重叠
        $carry = [Math]::Min($Needle.Length - 1, $total)
        [Array]::Copy($buf, $total - $carry, $buf, 0, $carry)
        $pos += $read
    }
    return $found
}

function Invoke-SurgicalPatch {
    param([string]$AsarPath, [switch]$SkipIntegrity)
    $rules = Get-SurgicalRules
    foreach ($r in $rules) {
        if ($r.Pattern.Length -ne $r.Replace.Length) { return @{ Success = $false; Already = $false; Reason = '规则非定长' } }
    }

    $fs = [System.IO.File]::Open($AsarPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
    try {
        # ---- 1) 头部 ----
        $br = New-Object System.IO.BinaryReader($fs)
        $fs.Seek(0, 'Begin') | Out-Null
        $u0 = $br.ReadUInt32(); $u1 = $br.ReadUInt32(); $u2 = $br.ReadUInt32(); $u3 = $br.ReadUInt32()
        $jsonBytes = $br.ReadBytes([int]$u3)
        $jsonText = [System.Text.Encoding]::UTF8.GetString($jsonBytes)
        $pad = [int]($u2 - $u3 - 4); if ($pad -lt 0 -or $pad -gt 3) { $pad = 0 }
        $dataOffset = [long](16 + $u3 + $pad)

        # ---- 2) 从头部文本提取全部文件 entry（带 integrity 的才有 offset+hash）----
        $rx = New-Object System.Text.RegularExpressions.Regex('"([^"]+)":\{"size":(\d+),"offset":"(\d+)","integrity":\{"algorithm":"SHA256","hash":"([0-9a-f]{64})","blockSize":(\d+),"blocks":\[([^\]]*)\]\}')
        $entries = @()
        foreach ($m in $rx.Matches($jsonText)) {
            $entries += @{
                Name       = $m.Groups[1].Value
                Size       = [long]$m.Groups[2].Value
                Offset     = [long]$m.Groups[3].Value
                HashIdx    = $m.Groups[4].Index
                Hash       = $m.Groups[4].Value
                BlockSize  = [int]$m.Groups[5].Value
                BlocksIdx  = $m.Groups[6].Index
                BlocksText = $m.Groups[6].Value
            }
        }
        if ($entries.Count -eq 0) { return @{ Success = $false; Already = $false; Reason = '头部无可解析 entry' } }

        # ---- 3) 逐规则扫描数据区 ----
        $fileLen = $fs.Length
        $dirtyFiles = @{}   # entry.Index -> 新内容 buffer
        $totalHits = 0
        foreach ($r in $rules) {
            $hits = Find-AllOffsets -Stream $fs -Needle $r.Pattern -StartAt $dataOffset -EndAt $fileLen
            if ($hits.Count -eq 0) { continue }  # 该形态未命中，试下一种形态
            $totalHits += $hits.Count
            foreach ($absPos in $hits) {
                $rel = $absPos - $dataOffset
                $entry = $null
                foreach ($e in $entries) {
                    if ($rel -ge $e.Offset -and ($rel + $r.Pattern.Length) -le ($e.Offset + $e.Size)) { $entry = $e; break }
                }
                if ($null -eq $entry) { return @{ Success = $false; Already = $false; Reason = '命中位置不属于任何文件 entry' } }
                $key = $entry.Offset
                if (-not $dirtyFiles.ContainsKey($key)) {
                    $content = New-Object byte[] ($entry.Size)
                    $fs.Seek($dataOffset + $entry.Offset, 'Begin') | Out-Null
                    $got = 0
                    while ($got -lt $entry.Size) {
                        $n = $fs.Read($content, $got, [int][Math]::Min(8MB, $entry.Size - $got))
                        if ($n -le 0) { return @{ Success = $false; Already = $false; Reason = '读取文件内容失败' } }
                        $got += $n
                    }
                    $dirtyFiles[$key] = @{ Entry = $entry; Content = $content }
                }
                # 原地覆写（定长）
                [Array]::Copy($r.Replace, 0, $dirtyFiles[$key].Content, ($rel - $entry.Offset), $r.Replace.Length)
            }
        }
        if ($totalHits -eq 0) {
            # 所有形态均未命中：若任一"目标形态"存在，说明此前已打过补丁（幂等，秒回）
            foreach ($r in $rules) {
                if ($r.Already -and (Find-AllOffsets -Stream $fs -Needle $r.Already -StartAt $dataOffset -EndAt $fileLen).Count -gt 0) {
                    return @{ Success = $false; Already = $true; Reason = '已是补丁状态' }
                }
            }
            return @{ Success = $false; Already = $false; Reason = '模式未命中' }
        }
        if ($dirtyFiles.Count -eq 0) { return @{ Success = $false; Already = $false; Reason = '无可补丁文件' } }

        # ---- 4) 内存中完成全部校验与头部手术（此阶段不写盘，失败即安全回退）----
        if ($SkipIntegrity) {
            # 实验/兼容模式：只改数据区，头部与 exe 保持原样（exe 签名不失效，
            # 可绕过应用程序控制策略）。依赖 Electron 不逐文件校验 integrity。
            foreach ($kvp in $dirtyFiles.Values) {
                $fs.Seek($dataOffset + $kvp.Entry.Offset, 'Begin') | Out-Null
                $fs.Write($kvp.Content, 0, $kvp.Content.Length)
            }
            $fs.Flush()
            return @{ Success = $true; Already = $false; Reason = '' }
        }
        $sha = [System.Security.Cryptography.SHA256]::Create()
        $jsonMod = $jsonText
        $writePlan = @()
        foreach ($kvp in $dirtyFiles.Values) {
            $entry = $kvp.Entry
            $content = $kvp.Content
            # 重算哈希（内存 buffer）
            $whole = -join ($sha.ComputeHash($content) | ForEach-Object { $_.ToString('x2') })
            $bs = $entry.BlockSize
            $newBlocks = New-Object System.Collections.ArrayList
            for ($o = 0; $o -lt $content.Length; $o += $bs) {
                $len = [Math]::Min($bs, $content.Length - $o)
                $bh = $sha.ComputeHash($content, $o, $len)
                [void]$newBlocks.Add(-join ($bh | ForEach-Object { $_.ToString('x2') }))
            }
            # 头部文本：整文件 hash 定长替换
            if ($jsonMod.Substring($entry.HashIdx, 64) -ne $entry.Hash) { return @{ Success = $false; Already = $false; Reason = '头部哈希位置校验失败' } }
            $jsonMod = $jsonMod.Substring(0, $entry.HashIdx) + $whole + $jsonMod.Substring($entry.HashIdx + 64)
            # blocks：按顺序替换每个 64hex
            $brx = New-Object System.Text.RegularExpressions.Regex('[0-9a-f]{64}')
            $bmatches = $brx.Matches($jsonMod.Substring($entry.BlocksIdx, $entry.BlocksText.Length))
            if ($bmatches.Count -ne $newBlocks.Count) { return @{ Success = $false; Already = $false; Reason = '分块数不一致' } }
            for ($bi = 0; $bi -lt $bmatches.Count; $bi++) {
                $pos0 = $entry.BlocksIdx + $bmatches[$bi].Index
                $jsonMod = $jsonMod.Substring(0, $pos0) + $newBlocks[$bi] + $jsonMod.Substring($pos0 + 64)
            }
            $writePlan += @{ Offset = $entry.Offset; Content = $content }
            # 注意：本函数返回值承载状态，输出必须走 Write-Host 系（Write-Output 会污染返回值）
            Write-Host ("    外科补丁: {0}（{1:N1} MB，哈希已同步）" -f $entry.Name, ($content.Length / 1MB)) -ForegroundColor Cyan
        }
        $sha.Dispose()

        # ---- 5) 提交：一次性写盘（数据区 + 头部）----
        $newJsonBytes = [System.Text.Encoding]::UTF8.GetBytes($jsonMod)
        if ($newJsonBytes.Length -ne $jsonBytes.Length) { return @{ Success = $false; Already = $false; Reason = '头部长度变化，外科不适用' } }
        foreach ($w in $writePlan) {
            $fs.Seek($dataOffset + $w.Offset, 'Begin') | Out-Null
            $fs.Write($w.Content, 0, $w.Content.Length)
        }
        $fs.Seek(16, 'Begin') | Out-Null
        $fs.Write($newJsonBytes, 0, $newJsonBytes.Length)
        $fs.Flush()
        return @{ Success = $true; Already = $false; Reason = '' }
    } catch {
        return @{ Success = $false; Already = $false; Reason = $_.Exception.Message }
    } finally { $fs.Dispose() }
}


# ==================== install.main.ps1 ====================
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


