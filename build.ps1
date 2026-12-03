#Requires -Version 5.1
<#
.SYNOPSIS
  生成单文件版 install.ps1 / launch.ps1（内联全部辅助函数，不点引入）。
.DESCRIPTION
  受限语言模式（ConstrainedLanguage，应用控制策略）下禁止跨语言模式 dot-source，
  所以发布用单文件。修改辅助文件后运行本脚本重新生成即可。
#>
$ErrorActionPreference = 'Stop'
$srcDir = Join-Path $PSScriptRoot 'src'
$utf8Bom = New-Object System.Text.UTF8Encoding($true)

function Build-SingleFile {
    param([string]$OutName, [string[]]$Parts)
    $mainPath = Join-Path $srcDir $Parts[-1]
    $mainText = [System.IO.File]::ReadAllText($mainPath)
    # 主文件的 param 块必须移到生成文件顶部（param 不能出现在函数定义之后）
    $mainAst = [System.Management.Automation.Language.Parser]::ParseInput($mainText, [ref]$null, [ref]$null)
    $pb = $mainAst.ParamBlock
    $paramText = ''
    if ($pb) {
        $paramText = $pb.Extent.Text
        $mainText = $mainText.Remove($pb.Extent.StartOffset, $pb.Extent.EndOffset - $pb.Extent.StartOffset)
    }
    # 去掉主文件里的 #Requires（生成文件顶部已有）
    $mainText = $mainText -replace '(?m)^#Requires[^\r\n]*\r?\n', ''
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('# 本文件由 build.ps1 自动生成，请勿直接编辑；修改 src\*.main.ps1 或辅助文件后重新生成。')
    [void]$sb.AppendLine('#Requires -Version 5.1')
    [void]$sb.AppendLine('')
    if ($paramText) { [void]$sb.AppendLine($paramText); [void]$sb.AppendLine('') }
    foreach ($p in $Parts) {
        $path = Join-Path $srcDir $p
        $text = if ($p -eq $Parts[-1]) { $mainText } else { [System.IO.File]::ReadAllText($path) }
        [void]$sb.AppendLine("# ==================== $p ====================")
        [void]$sb.AppendLine($text)
        [void]$sb.AppendLine('')
    }
    [System.IO.File]::WriteAllText((Join-Path $srcDir $OutName), $sb.ToString(), $utf8Bom)
    Write-Output ("生成 " + $OutName + "（" + $Parts.Count + " 个部分，" + [Math]::Round($sb.Length/1KB) + " KB）")
}

Build-SingleFile 'install.ps1' @('smo-banner.ps1', 'asar-util.ps1', 'patch-rules.ps1', 'surgical-patch.ps1', 'install.main.ps1')
Build-SingleFile 'launch.ps1' @('smo-banner.ps1', 'asar-util.ps1', 'launch.main.ps1')
