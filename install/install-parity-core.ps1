# install-parity-core.ps1
# 把 PS5 同等效果版 vodka.exe 装成一个独立的“第二个核心”文件夹。
# 它从官方 VODKA 文件夹复制运行库、着色器替换和 SDL3.dll，再放进 vodka.exe 和切换脚本。
# 官方文件夹、存档、缓存、设置都不会动。
#
# 用法：在解压出来的 Release 包里双击 安装.cmd；或者手动运行，例如
#   powershell -ExecutionPolicy Bypass -File install\install-parity-core.ps1
#   powershell -ExecutionPolicy Bypass -File install\install-parity-core.ps1 -VodkaDir "D:\VODKA" -ParityExe build\out\vodka.exe
param(
    # 官方 VODKA 文件夹（里面有 vodka-launcher.exe 和 vodka.exe）。留空 = 从启动器配置里读，读不到就询问。
    [string]$VodkaDir = '',
    # PS5 同等效果版 vodka.exe。默认是本脚本上一级文件夹里的那个，也就是 Release 压缩包的布局。
    [string]$ParityExe = (Join-Path (Split-Path -Parent $PSScriptRoot) 'vodka.exe'),
    # 新核心文件夹。默认建在官方文件夹旁边，名为 vodka-<版本>-ps5-parity。
    [string]$CoreDir = '',
    # 装好后不询问是否切换启动器。
    [switch]$NoSwitch,
    # 目标文件夹里已经有 vodka.exe 时也覆盖。
    [switch]$Force,
    # 启动器的配置文件。换成别的路径可以做演练，不动真实配置。
    [string]$ConfigPath = (Join-Path $env:APPDATA 'app.skuza.vodka\launcher-config.json')
)
$ErrorActionPreference = 'Stop'
$utf8 = New-Object System.Text.UTF8Encoding($false)
# 这句话只存在于带补丁的 vodka.exe 里。
$marker = 'as on the PS5 while a DualSense is connected'
# 从官方文件夹原样复制的部分：启动器按核心所在文件夹找它们。
$carry = 'D3D12', 'dlss', 'dlss-int8', 'fsr', 'mfg', 'xess', 'streamline', 'shader-replace', 'licenses',
    'SDL3.dll', 'sdl3-license.txt', 'LICENSE', 'README.md', 'CHANGELOG.md', 'RTX40MFG-UI.ini', 'RTX40MFG-UI-layout.ini'

function Fail([string]$Message) {
    Write-Host ''
    Write-Host $Message -ForegroundColor Red
    Write-Host ''
    exit 1
}

function Has-Marker([string]$File) {
    $bytes = [IO.File]::ReadAllBytes($File)
    $text = [Text.Encoding]::GetEncoding(28591).GetString($bytes)
    return $text.Contains($marker)
}

function Ask-Path([string]$Prompt, [switch]$Folder) {
    while ($true) {
        $given = (Read-Host $Prompt).Trim('"', ' ')
        $ok = if ($Folder) { Test-Path -LiteralPath $given -PathType Container } else { Test-Path -LiteralPath $given -PathType Leaf }
        if ($given -and $ok) { return $given }
        Write-Host '这个路径不对，请再试一次。' -ForegroundColor Yellow
    }
}

if (Get-Process -Name vodka-launcher, vodka -ErrorAction SilentlyContinue) {
    Fail '请先关闭 VODKA 启动器和游戏，再运行安装。'
}

# ---- 官方文件夹 ----
if (-not $VodkaDir -and (Test-Path -LiteralPath $ConfigPath -PathType Leaf)) {
    try {
        $saved = [IO.File]::ReadAllText($ConfigPath, $utf8) | ConvertFrom-Json
        $candidate = Split-Path -Parent ([string]$saved.paths.larpExe)
        # 官方文件夹的标志是里面有启动器；PS5 同等效果核心文件夹里没有启动器。
        if ($candidate -and (Test-Path -LiteralPath (Join-Path $candidate 'vodka-launcher.exe') -PathType Leaf)) {
            $VodkaDir = $candidate
        }
    }
    catch { }
}
if (-not $VodkaDir) {
    Write-Host '没有自动找到官方 VODKA 文件夹。'
    $VodkaDir = Ask-Path '请输入官方 VODKA 的文件夹路径（里面要有 vodka-launcher.exe 和 vodka.exe）' -Folder
}
$VodkaDir = $VodkaDir.Trim('"')
$official = Join-Path $VodkaDir 'vodka.exe'
if (-not (Test-Path -LiteralPath (Join-Path $VodkaDir 'vodka-launcher.exe') -PathType Leaf)) {
    Fail "这个文件夹里没有 vodka-launcher.exe，不是官方 VODKA 文件夹：$VodkaDir"
}
if (-not (Test-Path -LiteralPath $official -PathType Leaf)) {
    Fail "这个文件夹里没有 vodka.exe：$VodkaDir"
}
$replaced = $false
if (Has-Marker $official) {
    $replaced = $true
    Write-Host "注意：官方文件夹里的 vodka.exe 已经是 PS5 同等效果版（$official）。" -ForegroundColor Yellow
    Write-Host '      可能是以前直接替换过。安装会继续，但“切换回官方原版核心”会指向它。' -ForegroundColor Yellow
}

# ---- PS5 同等效果版 vodka.exe ----
if (-not (Test-Path -LiteralPath $ParityExe -PathType Leaf)) {
    $ParityExe = @(
        (Join-Path $PSScriptRoot 'vodka.exe'),
        (Join-Path $PSScriptRoot '..\core\vodka.exe'),
        (Join-Path $PSScriptRoot '..\build\out\vodka.exe')
    ) | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
}
if (-not $ParityExe) {
    Write-Host '没有在安装包里找到 PS5 同等效果版 vodka.exe。'
    $ParityExe = Ask-Path '请输入它的完整路径（自己编译的在 build\out\vodka.exe）' -PathType Leaf
}
$ParityExe = [IO.Path]::GetFullPath($ParityExe)
if (-not (Has-Marker $ParityExe)) {
    Fail "这个 vodka.exe 不是 PS5 同等效果版（里面找不到补丁的标记）：$ParityExe"
}

# ---- 版本和新文件夹 ----
$ErrorActionPreference = 'Continue'
$versionLine = (& $ParityExe --version 2>$null | Select-Object -Last 1)
$ErrorActionPreference = 'Stop'
$version = '0.0.0'
if ("$versionLine" -match 'vodka\s+(\d+\.\d+\.\d+)') { $version = $Matches[1] }
if (-not $CoreDir) {
    $CoreDir = Join-Path (Split-Path -Parent $VodkaDir.TrimEnd('\')) "vodka-$version-ps5-parity"
}
if (-not $NoSwitch -and -not $Force -and (Test-Path -LiteralPath (Join-Path $CoreDir 'vodka.exe') -PathType Leaf)) {
    Fail "目标文件夹里已经有 vodka.exe：$CoreDir`n要覆盖它，请加上 -Force 重新运行。"
}

Write-Host ''
Write-Host '官方 VODKA 文件夹：' -NoNewline; Write-Host $VodkaDir
Write-Host 'PS5 同等效果版核心：' -NoNewline; Write-Host $ParityExe
Write-Host '新建的核心文件夹：  ' -NoNewline; Write-Host $CoreDir
Write-Host ''

# ---- 复制 ----
New-Item -ItemType Directory -Path $CoreDir -Force | Out-Null
$copied = 0
foreach ($name in $carry) {
    $source = Join-Path $VodkaDir $name
    if (Test-Path -LiteralPath $source) {
        Copy-Item -LiteralPath $source -Destination $CoreDir -Recurse -Force
        $copied++
    }
}
if (-not (Test-Path -LiteralPath (Join-Path $CoreDir 'shader-replace') -PathType Container)) {
    Fail '官方文件夹里没有 shader-replace 文件夹，装的可能是精简包。请重新解压完整的 vodka-win64.zip 再试。'
}
Copy-Item -LiteralPath $ParityExe -Destination (Join-Path $CoreDir 'vodka.exe') -Force
foreach ($name in 'core-switch.ps1', '切换到PS5同等效果核心.cmd', '切换回官方原版核心.cmd', '说明.txt') {
    $source = Join-Path $PSScriptRoot $name
    if (Test-Path -LiteralPath $source -PathType Leaf) {
        Copy-Item -LiteralPath $source -Destination $CoreDir -Force
    }
}
$hash = (Get-FileHash -LiteralPath $ParityExe -Algorithm SHA256).Hash.ToLower()
$info = @(
    'VODKA ' + $version + ' + DualSense PS5 parity (skuza-oss/vodka PR #544)',
    'vodka.exe sha256: ' + $hash,
    'installed: ' + (Get-Date -Format 'yyyy-MM-dd HH:mm'),
    'official folder: ' + $VodkaDir
)
[IO.File]::WriteAllLines((Join-Path $CoreDir 'BUILD-INFO.txt'), $info, $utf8)
$same = (Get-FileHash -LiteralPath (Join-Path $CoreDir 'vodka.exe') -Algorithm SHA256).Hash.ToLower() -eq $hash
if (-not $same) { Fail '复制后的 vodka.exe 和原文件不一致，请不要使用这个文件夹。' }

Write-Host ("完成：复制了 {0} 项官方运行库文件，vodka.exe 已放好并通过校验。" -f $copied) -ForegroundColor Green

# ---- 切换启动器 ----
if (-not $NoSwitch) {
    $answer = Read-Host '现在把启动器切换到 PS5 同等效果核心吗？(Y/N)'
    if ($answer -match '^(y|yes)$') {
        & (Join-Path $CoreDir 'core-switch.ps1') parity -OfficialCore $official -ConfigPath $ConfigPath
    }
    else {
        Write-Host ''
        Write-Host '没有切换。想用的时候双击核心文件夹里的“切换到PS5同等效果核心.cmd”。'
    }
}
Write-Host ''
Write-Host '使用条件：DualSense 用 USB 线连接；启动器里“PlayStation 输入”保持“自动”或选 SDL。'
Write-Host '换核心后的第一次启动会多 1 到 2 分钟的管线预热，之后就恢复原来的速度。'
Write-Host ''
