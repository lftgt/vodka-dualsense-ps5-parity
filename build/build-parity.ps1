# build-parity.ps1
# 一键编译 PS5 同等效果版 vodka.exe：
#   取源码 → 配置 crates 镜像 → 按 VODKA 官方发布脚本同样的参数编译 → 校验产物。
#
# 源码是 VODKA v0.8.1 加上 skuza-oss/vodka PR #544（feat(dualsense): PS5 DualSense behaviour through SDL）
# 的合并结果。PR 被官方收录以后，把 -Commit 换成官方的版本号或提交号即可。
#
# 需要装好：Rust（rustup，MSVC 工具链）、Visual Studio 2022 的“使用 C++ 的桌面开发”、Windows SDK。
param(
    # 要编译的提交。
    [string]$Commit = '8d73158a043269372653fb4db906a0f8e384b7c4',
    # 已经下载好的源码 zip（可选）。留空就从 codeload.github.com 下载。
    [string]$SourceZip = '',
    # 工作目录：放源码、依赖缓存、编译中间文件和产物。
    [string]$WorkDir = (Join-Path $env:LOCALAPPDATA 'vodka-ps5-parity-build'),
    # crates.io 镜像。国内网络用 rsproxy；填 "" 就直接连 crates.io。
    [string]$Mirror = 'https://rsproxy.cn',
    # VS 的 vcvars64.bat。留空 = 用 vswhere 自动找。
    [string]$VcVars = ''
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$clock = [Diagnostics.Stopwatch]::StartNew()
# 这句话只存在于带补丁的 vodka.exe 里。
$marker = 'as on the PS5 while a DualSense is connected'

function Step([string]$Text) {
    Write-Host ''
    Write-Host ('==> ' + $Text) -ForegroundColor Cyan
}
function Fail([string]$Message) {
    Write-Host ''
    Write-Host $Message -ForegroundColor Red
    Write-Host ''
    exit 1
}

$WorkDir = [IO.Path]::GetFullPath($WorkDir)
if ($WorkDir -match '[^\x00-\x7F]') {
    # 路径只能是纯英文：有的依赖库（libmimalloc）构建时会把绝对路径写进一个 C++ 源文件，
    # 中文系统上的 cl.exe 按 GBK 读这个 UTF-8 文件，路径就乱了，编译以找不到文件失败。
    # 用户名是中文时，默认的 %LOCALAPPDATA% 正好带中文，所以改用 Public 目录。
    $asked = $WorkDir
    $WorkDir = Join-Path $env:PUBLIC 'vodka-ps5-parity-build'
    if ($WorkDir -match '[^\x00-\x7F]') {
        Fail "工作目录只能是纯英文路径，而这个系统的 Public 目录也带有非英文字符：$WorkDir"
    }
    Write-Host ''
    Write-Host ("注意：$asked 带有中文等非英文字符，在那里面编译会失败。改用：" + $WorkDir) -ForegroundColor Yellow
}
foreach ($name in 'dl', 'out', 'cargo-home', 'target', 'extract') {
    New-Item -ItemType Directory -Path (Join-Path $WorkDir $name) -Force | Out-Null
}
$short = if ($Commit.Length -gt 12) { $Commit.Substring(0, 12) } else { $Commit }

# ---- 工具 ----
Step '检查编译工具'
foreach ($tool in 'cargo', 'rustc', 'rustup') {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
        Fail "没有找到 $tool。请先安装 Rust（https://rustup.rs ，默认的 MSVC 工具链即可）。"
    }
}
if (-not $VcVars) {
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (Test-Path -LiteralPath $vswhere -PathType Leaf) {
        $install = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath |
            Select-Object -First 1
        if ($install) { $VcVars = Join-Path $install.Trim() 'VC\Auxiliary\Build\vcvars64.bat' }
    }
}
if (-not $VcVars -or -not (Test-Path -LiteralPath $VcVars -PathType Leaf)) {
    Fail "没有找到 Visual Studio 的 C++ 生成工具（vcvars64.bat）。请在 Visual Studio Installer 里勾选“使用 C++ 的桌面开发”，或者用 -VcVars 指定它的路径。"
}
$dxc = Get-ChildItem -Path (Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin\*\x64\dxc.exe') -ErrorAction SilentlyContinue |
    Where-Object { $_.Directory.Parent.Name -match '^\d+\.\d+\.\d+\.\d+$' } |
    Sort-Object { [version]$_.Directory.Parent.Name } -Descending | Select-Object -First 1
if (-not $dxc) {
    Fail '没有找到 Windows SDK 里的着色器编译器 dxc.exe。请在 Visual Studio Installer 里安装 Windows 10/11 SDK。'
}
Write-Host ('VC 工具环境：' + $VcVars)
Write-Host ('着色器编译器：' + $dxc.FullName)

# ---- 源码 ----
Step '取得源码'
$zip = Join-Path $WorkDir ('dl\vodka-' + $short + '.zip')
function Test-SourceZip([string]$File) {
    if (-not (Test-Path -LiteralPath $File -PathType Leaf)) { return $false }
    try {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $archive = [IO.Compression.ZipFile]::OpenRead($File)
        try {
            foreach ($entry in $archive.Entries) {
                if ($entry.FullName -match '(^|/)Cargo\.toml$' -and $entry.FullName -match '(^|/)crates/') { return $true }
            }
            return $false
        }
        finally { $archive.Dispose() }
    }
    catch { return $false }
}
if ($SourceZip) {
    if (-not (Test-Path -LiteralPath $SourceZip -PathType Leaf)) { Fail "找不到源码压缩包：$SourceZip" }
    Copy-Item -LiteralPath $SourceZip -Destination $zip -Force
}
elseif (-not (Test-Path -LiteralPath $zip -PathType Leaf)) {
    $url = 'https://codeload.github.com/skuza-oss/vodka/zip/' + $Commit
    Write-Host ('下载 ' + $url)
    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
    $ErrorActionPreference = 'Continue'
    if ($curl) {
        & $curl.Source -L -s -S --retry 5 --retry-delay 3 -C - -o $zip $url
    }
    else {
        Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $zip
    }
    $ErrorActionPreference = 'Stop'
}
if (-not (Test-SourceZip $zip)) {
    $hint = '源码压缩包不完整或打不开。'
    if (Test-Path -LiteralPath $zip -PathType Leaf) { Remove-Item -LiteralPath $zip -Force }
    Fail ($hint + '请重新运行；网络下不动时，可以用浏览器或代理下好这个地址的 zip，再用 -SourceZip 指给它：' + "`n  https://codeload.github.com/skuza-oss/vodka/zip/$Commit")
}

Step '解压源码'
$extract = Join-Path $WorkDir 'extract'
if (Test-Path -LiteralPath $extract) { Remove-Item -LiteralPath $extract -Recurse -Force }
New-Item -ItemType Directory -Path $extract -Force | Out-Null
[IO.Compression.ZipFile]::ExtractToDirectory($zip, $extract)
$srcDir = $null
foreach ($dir in Get-ChildItem -LiteralPath $extract) {
    if ($dir.PSIsContainer -and (Test-Path -LiteralPath (Join-Path $dir.FullName 'Cargo.toml') -PathType Leaf)) { $srcDir = $dir.FullName }
}
if (-not $srcDir) { Fail '压缩包解开后没有找到 VODKA 的源码根目录（里面要有 Cargo.toml）。' }
$versionLine = Select-String -LiteralPath (Join-Path $srcDir 'apps\larp\Cargo.toml') -Pattern '^version\s*=\s*"([^"]+)"' | Select-Object -First 1
$sourceVersion = if ($versionLine) { $versionLine.Matches[0].Groups[1].Value } else { '?' }
Write-Host ('源码：VODKA ' + $sourceVersion + '，提交 ' + $Commit)

# ---- crates 镜像 ----
Step '配置依赖下载源'
$configDir = Join-Path $WorkDir 'cargo-home'
if ($Mirror) {
    $mirror = $Mirror.TrimEnd('/')
    $lines = @(
        '[source.crates-io]',
        'replace-with = "mirror"',
        '',
        '[source.mirror]',
        ('registry = "sparse+' + $mirror + '/index/"'),
        '',
        '[http]',
        'timeout = 180',
        'multiplexing = false'
    )
    [IO.File]::WriteAllLines((Join-Path $configDir 'config.toml'), $lines, (New-Object Text.UTF8Encoding($false)))
    Write-Host ('crates.io 镜像：' + $mirror)
}
else {
    Write-Host '直接使用 crates.io'
}

# ---- MSVC 环境 ----
Step '载入 MSVC 编译环境'
$batch = Join-Path $WorkDir 'vcvars.cmd'
[IO.File]::WriteAllLines($batch, @('@echo off', ('call "' + $VcVars + '" >nul 2>&1'), 'set'), [Text.Encoding]::Default)
$start = New-Object Diagnostics.ProcessStartInfo
$start.FileName = $env:ComSpec
$start.Arguments = '/c "' + $batch + '"'
$start.UseShellExecute = $false
$start.RedirectStandardOutput = $true
$start.RedirectStandardError = $true
$start.CreateNoWindow = $true
$process = [Diagnostics.Process]::Start($start)
$output = $process.StandardOutput.ReadToEnd()
$process.WaitForExit()
$loaded = 0
foreach ($line in ($output -split "`r?`n")) {
    if ($line -match '^([^=]+)=(.*)$') {
        [Environment]::SetEnvironmentVariable($Matches[1], $Matches[2], 'Process')
        $loaded++
    }
}
if ($loaded -eq 0) { Fail "载入 $VcVars 失败，没有取到任何环境变量。" }
Write-Host ("已载入 {0} 个环境变量" -f $loaded)

# ---- 编译 ----
Step '开始编译（fat LTO，通常 8 到 15 分钟，内存占用十几 GB）'
$env:CARGO_HOME = $configDir
$env:CARGO_TARGET_DIR = Join-Path $WorkDir 'target'
# 和 scripts\build-release.ps1 一样：fat LTO、一个代码生成单元、x86-64-v3。
$env:CARGO_PROFILE_RELEASE_LTO = 'fat'
$env:CARGO_PROFILE_RELEASE_CODEGEN_UNITS = '1'
$env:RUSTFLAGS = '-C target-cpu=x86-64-v3'
$env:DXC = $dxc.FullName
if ($mirror -eq 'https://rsproxy.cn') {
    # rustup 也走镜像，免得为了工具链再去连 static.rust-lang.org。
    $env:RUSTUP_DIST_SERVER = 'https://rsproxy.cn'
    $env:RUSTUP_UPDATE_ROOT = 'https://rsproxy.cn/rustup'
}
# 不写构建编号：启动器把没有编号的核心当作自定义核心，不会每次启动都提示“核心版本不一致”。
Remove-Item Env:VODKA_BUILD_ID -ErrorAction SilentlyContinue
Push-Location $srcDir
try {
    $ErrorActionPreference = 'Continue'
    & cargo build --release --locked -p larp
    $code = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
}
finally {
    Pop-Location
}
if ($code -ne 0) { Fail "编译失败（cargo 退出码 $code）。把上面的错误信息发出来可以进一步排查。" }

# ---- 校验 ----
Step '校验产物'
$built = Join-Path $env:CARGO_TARGET_DIR 'release\vodka.exe'
if (-not (Test-Path -LiteralPath $built -PathType Leaf)) { Fail '编译结束了，但没有找到 vodka.exe。' }
if (-not ([Text.Encoding]::GetEncoding(28591).GetString([IO.File]::ReadAllBytes($built)).Contains($marker))) {
    Fail '编译出来的 vodka.exe 里没有补丁的标记。这个提交可能不含 PR #544，请检查 -Commit。'
}
$ErrorActionPreference = 'Continue'
$version = [string](& $built --version 2>$null | Select-Object -Last 1)
& $built shader-key 2>$null | Out-Null
$keyOk = ($LASTEXITCODE -eq 0)
$ErrorActionPreference = 'Stop'
if (-not $keyOk) { Fail 'vodka.exe shader-key 没有通过：内嵌的着色器翻译清单无效，请不要使用这个产物。' }
$out = Join-Path $WorkDir 'out\vodka.exe'
Copy-Item -LiteralPath $built -Destination $out -Force
$hash = (Get-FileHash -LiteralPath $out -Algorithm SHA256).Hash.ToLower()

Step '完成'
Write-Host ('版本：  ' + $version)
Write-Host ('产物：  ' + $out)
Write-Host ('SHA256：' + $hash)
Write-Host ('用时：  {0:N1} 分钟' -f $clock.Elapsed.TotalMinutes)
Write-Host ''
Write-Host '下一步：把它装成第二个核心（在仓库根目录运行）：'
Write-Host ('  powershell -ExecutionPolicy Bypass -File install\install-parity-core.ps1 -ParityExe "' + $out + '"')
Write-Host ''
