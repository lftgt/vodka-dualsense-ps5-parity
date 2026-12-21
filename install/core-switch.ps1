# core-switch.ps1 parity|official
# 把 VODKA 启动器指向 PS5 同等效果核心，或者换回官方原版核心。
# 本脚本要和 PS5 同等效果版的 vodka.exe 放在同一个文件夹里（安装脚本会放好）。
# 它只改 launcher-config.json 里的 paths.larpExe 一个值。
# 启动器和游戏开着的时候不能切：启动器退出时会把自己的配置写回去。
param(
    [Parameter(Mandatory)][ValidateSet('parity', 'official')][string]$Core,
    # 官方原版核心的 vodka.exe。留空时，到上一级文件夹里找带 vodka-launcher.exe 的那个文件夹。
    [string]$OfficialCore = '',
    # 启动器的配置文件。默认就是 VODKA 启动器用的那个；指到别的文件可以做演练。
    [string]$ConfigPath = (Join-Path $env:APPDATA 'app.skuza.vodka\launcher-config.json')
)
$ErrorActionPreference = 'Stop'
$parity = Join-Path $PSScriptRoot 'vodka.exe'
$utf8 = New-Object System.Text.UTF8Encoding($false)

function Resolve-Full([string]$Path) {
    return [IO.Path]::GetFullPath($Path).TrimEnd('\')
}

if (-not (Test-Path -LiteralPath $parity -PathType Leaf)) {
    Write-Host "这个文件夹里没有 vodka.exe：$parity" -ForegroundColor Red
    Write-Host 'core-switch.ps1 要和 PS5 同等效果版的 vodka.exe 放在一起。' -ForegroundColor Red
    exit 1
}
if (-not $OfficialCore) {
    $parent = Split-Path -Parent $PSScriptRoot
    $found = @()
    if (Test-Path -LiteralPath $parent -PathType Container) {
        foreach ($dir in Get-ChildItem -LiteralPath $parent -Directory) {
            $launcher = Join-Path $dir.FullName 'vodka-launcher.exe'
            $core = Join-Path $dir.FullName 'vodka.exe'
            if ((Test-Path -LiteralPath $launcher -PathType Leaf) -and (Test-Path -LiteralPath $core -PathType Leaf) -and
                ((Resolve-Full $dir.FullName) -ne (Resolve-Full $PSScriptRoot))) {
                $found += $core
            }
        }
    }
    if ($found.Count -eq 1) {
        $OfficialCore = $found[0]
    }
    elseif ($found.Count -eq 0) {
        Write-Host "没找到官方原版核心：上一级文件夹（$parent）里没有带 vodka-launcher.exe 的文件夹。" -ForegroundColor Red
        Write-Host '请用 -OfficialCore 指定官方原版 vodka.exe 的完整路径，例如：' -ForegroundColor Yellow
        Write-Host '  powershell -ExecutionPolicy Bypass -File core-switch.ps1 official -OfficialCore "D:\VODKA\vodka.exe"' -ForegroundColor Yellow
        exit 1
    }
    else {
        Write-Host '上一级文件夹里有多个带 vodka-launcher.exe 的文件夹，不知道哪个是官方原版核心：' -ForegroundColor Red
        $found | ForEach-Object { Write-Host "  $_" -ForegroundColor Yellow }
        Write-Host '请用 -OfficialCore 指定其中一个 vodka.exe 的完整路径。' -ForegroundColor Yellow
        exit 1
    }
}
if (-not (Test-Path -LiteralPath $OfficialCore -PathType Leaf)) {
    Write-Host "找不到官方原版核心：$OfficialCore" -ForegroundColor Red
    exit 1
}
if ((Resolve-Full $OfficialCore) -eq (Resolve-Full $parity)) {
    Write-Host 'PS5 同等效果核心和官方原版核心是同一个文件，不需要切换。' -ForegroundColor Yellow
    exit 1
}
$exe = if ($Core -eq 'parity') { $parity } else { $OfficialCore }

if (Get-Process -Name vodka-launcher, vodka -ErrorAction SilentlyContinue) {
    Write-Host '请先关闭 VODKA 启动器和游戏，再运行这个脚本。' -ForegroundColor Yellow
    exit 1
}
if (-not (Test-Path -LiteralPath $ConfigPath -PathType Leaf)) {
    Write-Host "找不到启动器配置：$ConfigPath" -ForegroundColor Red
    Write-Host '请先打开一次 VODKA 启动器，它会生成这个文件。' -ForegroundColor Yellow
    exit 1
}

$text = [IO.File]::ReadAllText($ConfigPath, $utf8)
$pattern = '("larpExe"\s*:\s*)"(?:[^"\\]|\\.)*"'
if ([regex]::Matches($text, $pattern).Count -ne 1) {
    Write-Host '配置文件里的 larpExe 不是恰好一处，没有做任何修改。' -ForegroundColor Red
    exit 1
}
$before = [regex]::Match($text, $pattern).Value

Copy-Item -LiteralPath $ConfigPath -Destination ($ConfigPath + '.bak-before-switch') -Force
$json = ConvertTo-Json -InputObject $exe -Compress
$evaluator = [System.Text.RegularExpressions.MatchEvaluator] { param($m) $m.Groups[1].Value + $json }
[IO.File]::WriteAllText($ConfigPath, [regex]::Replace($text, $pattern, $evaluator), $utf8)

$check = [IO.File]::ReadAllText($ConfigPath, $utf8) | ConvertFrom-Json
if ($check.paths.larpExe -ne $exe) {
    Write-Host '写入后核对不一致。请用同目录下的 launcher-config.json.bak-before-switch 还原。' -ForegroundColor Red
    exit 1
}

$name = if ($Core -eq 'parity') { 'PS5 同等效果核心' } else { '官方原版核心' }
Write-Host ''
Write-Host ("已把 VODKA 启动器指向 {0}：" -f $name) -ForegroundColor Green
Write-Host "  $exe"
Write-Host '之前是：'
Write-Host ("  " + $before)
Write-Host ''
Write-Host "原配置备份在：$ConfigPath.bak-before-switch"
if ($Core -eq 'parity') {
    Write-Host '提示：手柄要用 USB 线连接；换核心后的第一次启动会多 1 到 2 分钟的管线预热。'
}
Write-Host '现在可以从原来的 vodka-launcher.exe 启动游戏。'
