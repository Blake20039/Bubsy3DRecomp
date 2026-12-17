# One-command setup: build the recompiler, extract and verify the game's
# executable from YOUR disc image, recompile it, and build the game.
#
#   powershell -ExecutionPolicy Bypass -File scripts\setup.ps1 "C:\path\Bubsy 3D - Furbitten Planet (USA).cue"
#
# Environment:
#   PSXRECOMP_TOOLCHAIN_DIR  RetroPorting cmake-clang toolchain (default %USERPROFILE%\retcomm-toolchain)
#   PSXRECOMP_FRAMEWORK      use another psxrecomp tree instead of the psxrecomp/ submodule
#   JOBS                     build parallelism (default: one job per 4 GB of RAM, capped at cores)
#   BUBSY_SKIP_VERIFY=1      skip SHA-1 checks (other disc revisions; untested)
#   BUILD_DIR                build directory (default build-release; gitignored)
[CmdletBinding()]
param([Parameter(Mandatory = $true)][string]$Cue)

$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot
Set-Location $Root
# CMake writes long build commands to UTF-8 .bat files, and cmd reads those in the
# console's code page: without this the build fails in folders with accented letters.
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false } catch { }

# Known release: Bubsy 3D - Furbitten Planet (USA), SLUS-00110. One data track.
# SLUS_001.10 boots; it chains to MENU.EXE and one executable per level
# (L0..L20, no L3), all loaded at 0x80010000 with LoadExec. Every one is
# extracted and verified; SLUS_001.10 is recompiled ahead of time and the
# others are compiled by the runtime's overlay cache when the game loads them.
$KnownTrackSha1 = "4eb2cc4cf6d84470bb97217108ac713302978b53"
$KnownExeSha1 = @{
    "SLUS_001.10" = "bbae8855270a9b8f8c5ab89fe775e949ab88e0e8"
    "MENU.EXE"    = "6db217723a5b671bb04796411265e067c820da09"
    "L0/L0.EXE"   = "644979d648ff61820c0e196a72f1bf65ed9fe053"
    "L1/L1.EXE"   = "1c762586241c48d97da02a2a6bc577b21f6af166"
    "L2/L2.EXE"   = "2787535810cf0fb18e98efd426d2d19119d29595"
    "L4/L4.EXE"   = "f183a03127b22d58f92a2417d463f75590a6d86c"
    "L5/L5.EXE"   = "b3196fcd5889ac4c95c43a0718f4408288a7fe40"
    "L6/L6.EXE"   = "80efaa6a7e2edd02905cfa5afd90edf1162cb95b"
    "L7/L7.EXE"   = "c22c01eead72be7185158f396fff6198a94f151b"
    "L8/L8.EXE"   = "2941fa21d0aff80ffd68e87892afd1fed0ad801c"
    "L9/L9.EXE"   = "cfddd479cb23e7ecd56d85a56ebe805e4e457264"
    "L10/L10.EXE" = "76da976d2fd3646264526920a1e40660d14a6012"
    "L11/L11.EXE" = "d6efa95380865c2b15dc753ab97fd396fece9c77"
    "L12/L12.EXE" = "319af966ff23268cd6dfb5bc24c3ec31a895083a"
    "L13/L13.EXE" = "871aab61b30a47130947e0f518409086896b147e"
    "L14/L14.EXE" = "00e937dcfecf2c5e971395c24d099c2187be1835"
    "L15/L15.EXE" = "99cfde5a6ffc2a101864857695303cb57379e702"
    "L16/L16.EXE" = "2401497217baf5dac7da0f064049ff93de62da65"
    "L17/L17.EXE" = "3383c698ce082e6cf9dec79fe5fac1fcc138d831"
    "L18/L18.EXE" = "e6bc5c0b434eef7bb757e2739302ee14073a3f1e"
    "L19/L19.EXE" = "0d78cdbfd45db5f276e80e78f1f02c8be0d90cd2"
    "L20/L20.EXE" = "37da8c51030f92b355e73b33d60782f5e3732725"
}
$CueName = "Bubsy 3D - Furbitten Planet (USA).cue"

function Step([string]$m) { Write-Host "== $m ==" -ForegroundColor Cyan }
function Fail([string]$m) { Write-Host "setup: $m" -ForegroundColor Red; exit 1 }
# Exit 3: the disc image is missing, damaged or not the known release
# (scripts\install.ps1 asks for another one).
function FailDisc([string]$m) { Write-Host "setup: $m" -ForegroundColor Red; exit 3 }
function Run([string]$exe, [string[]]$argv) {
    & $exe @argv
    if ($LASTEXITCODE -ne 0) { Fail "$exe $($argv -join ' ') exited $LASTEXITCODE" }
}

# --- toolchain ------------------------------------------------------------
$tc = if ($env:PSXRECOMP_TOOLCHAIN_DIR) { $env:PSXRECOMP_TOOLCHAIN_DIR } else { "$env:USERPROFILE\retcomm-toolchain" }
if (-not (Test-Path "$tc\bin\cmake.exe")) {
    Fail "toolchain not found at $tc. Download cmake-clang-v1-windows-x64.zip from https://github.com/RetroPortingToolKit/RetroPorting-Toolchains/releases and unzip it there (or set PSXRECOMP_TOOLCHAIN_DIR)."
}
$env:PSXRECOMP_TOOLCHAIN_DIR = $tc; $env:RETCOMM_TOOLCHAIN_DIR = $tc
$gitBin = @("C:\Program Files\Git\cmd", "C:\Program Files\Git\bin") -join ";"
# Toolchain bin first: a foreign libstdc++ earlier on PATH breaks the tools
# (psxrecomp/docs/WINDOWS_TOOLCHAIN_TRAPS.md).
$env:Path = "$tc\bin;$tc\python;$gitBin;$env:Path"
$env:CC = "$tc\bin\clang.exe"; $env:CXX = "$tc\bin\clang++.exe"
$env:AR = "$tc\bin\llvm-ar.exe"; $env:RANLIB = "$tc\bin\llvm-ranlib.exe"
$env:RETCOMM_PYTHON = "$tc\python\python.exe"
$env:PYTHONHOME = $null; $env:PYTHONPATH = $null; $env:PYTHONNOUSERSITE = "1"
$env:ZLIB_ROOT = "$tc\deps"; $env:SDL3_DIR = "$tc\deps\lib\cmake\SDL3"
$Python = "$tc\python\python.exe"

$jobs = $env:JOBS
if (-not $jobs) {
    $gb = [math]::Floor((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)
    $jobs = [math]::Max(1, [math]::Min([math]::Floor($gb / 4), [Environment]::ProcessorCount))
}
$env:CMAKE_BUILD_PARALLEL_LEVEL = "$jobs"
$BuildDir = if ($env:BUILD_DIR) { $env:BUILD_DIR } else { "build-release" }
$skip = $env:BUBSY_SKIP_VERIFY -eq "1"

# --- framework ------------------------------------------------------------
Step "Framework"
if ($env:PSXRECOMP_FRAMEWORK) {
    $Fw = (Resolve-Path $env:PSXRECOMP_FRAMEWORK).Path
    Write-Host "  using PSXRECOMP_FRAMEWORK=$Fw"
} else {
    $Fw = Join-Path $Root "psxrecomp"
    if (-not (Test-Path "$Fw\runtime\runtime.cmake") -or -not (Test-Path "$Root\recomp-ui\src")) {
        if (-not (Get-Command git -ErrorAction SilentlyContinue)) { Fail "git not found (install Git for Windows) and psxrecomp/ or recomp-ui/ is missing" }
        Write-Host "  fetching submodules"
        Run git @("-C", $Root, "submodule", "update", "--init", "--recursive")
    }
}
# The recompiler itself, as the framework's tools/ci/build_emitters.sh builds
# it, but without bash: players may not have Git, the toolchain's busybox bash
# cannot run that script, and Git's bash hands CMake /e/... paths when a folder
# name starts with "~".
$tcFwd = $tc.Replace("\", "/")
Run "$tc\bin\cmake.exe" @("-S", "$Fw\recompiler".Replace("\", "/"), "-B", "build-recompiler", "-G", "Ninja",
    "-DCMAKE_BUILD_TYPE=Release", "-DPSXRECOMP_STATIC_CLI=ON",
    "-DCMAKE_C_COMPILER=$tcFwd/bin/clang.exe", "-DCMAKE_CXX_COMPILER=$tcFwd/bin/clang++.exe")
Run "$tc\bin\cmake.exe" @("--build", "build-recompiler", "--target", "psxrecomp-game", "psxrecomp-bios", "-j$jobs")

# --- disc -----------------------------------------------------------------
Step "Disc"
if (-not (Test-Path -LiteralPath $Cue)) { FailDisc "cue not found: $Cue" }
$CueAbs = (Resolve-Path -LiteralPath $Cue).Path
$isChd = [IO.Path]::GetExtension($CueAbs) -eq ".chd"
if ($isChd) {
    # The framework's CHD reader; the step above does not build it.
    Run "$tc\bin\cmake.exe" @("--build", (Join-Path $Root "build-recompiler"), "--target", "chdr", "-j", "$jobs")
} else {
    $trackLine = Select-String -LiteralPath $CueAbs -Pattern 'FILE\s+"(.+)"' | Select-Object -First 1
    if (-not $trackLine) { FailDisc "no FILE line in $CueAbs" }
    $bin = Join-Path (Split-Path -Parent $CueAbs) $trackLine.Matches[0].Groups[1].Value
    if (-not (Test-Path -LiteralPath $bin)) { FailDisc "data track missing: $bin" }
}
if (-not $skip) {
    Write-Host "  hashing data track (SHA-1)..."
    if ($isChd) {
        $h = & $Python -I (Join-Path $PSScriptRoot "extract_disc.py") $CueAbs --hash
        if ($LASTEXITCODE -ne 0) { FailDisc "cannot read $CueAbs" }
    } else {
        $h = (Get-FileHash -LiteralPath $bin -Algorithm SHA1).Hash.ToLower()
    }
    if ($h -ne $KnownTrackSha1) { FailDisc "data track SHA-1 $h is not the known USA release ($KnownTrackSha1). Set BUBSY_SKIP_VERIFY=1 to try anyway." }
    Write-Host "  data track OK"
}
$DiscDir = Join-Path $Root "disc"
$seen = 0
$lines = & $Python -I (Join-Path $PSScriptRoot "extract_disc.py") $CueAbs --out $DiscDir
if ($LASTEXITCODE -ne 0) { FailDisc "extract_disc.py failed" }
foreach ($l in $lines) {
    Write-Host "  $l"
    $parts = $l -split ' '
    if ($parts[0] -eq "boot" -or $skip) { continue }
    $want = $KnownExeSha1[$parts[0]]
    if (-not $want) { FailDisc "unexpected executable $($parts[0]); set BUBSY_SKIP_VERIFY=1 to continue" }
    if ($parts[1] -ne $want) { FailDisc "$($parts[0]) SHA-1 $($parts[1]) != $want" }
    $seen++
}
if (-not $skip -and $seen -ne $KnownExeSha1.Count) { FailDisc "found $seen of $($KnownExeSha1.Count) known executables on the disc" }

# --- recompile ------------------------------------------------------------
Step "Recompile (generate)"
Run $Python @("$Fw\psxrecomp_cli.py", "generate", "--config", "game.toml", "--project-root", ".", "--disc", $CueAbs)

# --- build ----------------------------------------------------------------
Step "Build ($jobs jobs) -> $BuildDir"
$rebuild = @("$Fw\psxrecomp_cli.py", "rebuild", "--config", "game.toml", "--project-root", ".", "--build-dir", $BuildDir, "--no-pgo")
if ($env:PSXRECOMP_FRAMEWORK) { $rebuild += @("--cmake-extra", "-DPSXRECOMP_ROOT=$Fw") }
Run $Python $rebuild

# --- remember the disc so the game streams data / XA / movies from it -----
$exe = Get-ChildItem -Path $BuildDir -Filter "Bubsy3D*.exe" -File | Select-Object -First 1
if (-not $exe) { Fail "built executable not found in $BuildDir" }
$cfgText = $CueAbs + "`n"
[IO.File]::WriteAllText((Join-Path $exe.DirectoryName "disc.cfg"), $cfgText)
[IO.File]::WriteAllText((Join-Path $Root "disc.cfg"), $cfgText)

# A .chd needs no cue sheet: disc.cfg above names it.
if (-not $isChd) {
# game.toml names disc/<Redump name>.cue relative to itself (portable, committed).
# Write it as a small local cue sheet whose FILE lines point at your images.
$srcDir = Split-Path -Parent $CueAbs
$text = (Get-Content -LiteralPath $CueAbs) | ForEach-Object {
    if ($_ -match '^\s*FILE\s+"(.+)"\s+(\S+)\s*$') {
        $p = $Matches[1]
        if (-not [IO.Path]::IsPathRooted($p)) { $p = Join-Path $srcDir $p }
        "FILE `"$p`" $($Matches[2])"
    } else { $_ }
}
foreach ($dir in @($Root, $exe.DirectoryName)) {
    $d = Join-Path $dir "disc"
    New-Item -ItemType Directory -Force $d | Out-Null
    [IO.File]::WriteAllText((Join-Path $d $CueName), (($text -join "`n") + "`n"))
}
}

$left = Get-Process -Name cc1, cc1plus, clang, "clang++", ninja, cmake -ErrorAction SilentlyContinue
if ($left) { Write-Warning "compiler processes still running: $(($left | ForEach-Object { "$($_.Name)#$($_.Id)" }) -join ', ')" }

Step "Done"
Write-Host "  game: $($exe.FullName)"
Write-Host "  play: .\Bubsy3D.ps1"
