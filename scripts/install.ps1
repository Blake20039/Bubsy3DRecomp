# Player-facing build for the release kit ("Build Bubsy 3D.bat").
#
# The kit holds no game code. This script gets the RetroPorting toolchain
# (once), asks for YOUR Bubsy 3D disc image, then runs scripts\setup.ps1,
# which recompiles the game from that disc and builds it on this PC.
#
#   powershell -ExecutionPolicy Bypass -File scripts\install.ps1 [-Cue "C:\path\Bubsy 3D (USA).cue"]
#     -NoPause   do not wait for Enter at the end (unattended runs)
#     -Prepare   RecompLauncher's setup step (recomplauncher.json): no window,
#                no questions, "progress <0-1> <text>" lines, no shortcuts.
#                Exits at once with "progress 1 Already built" when this kit
#                was already built from the same disc image.
#
# Exit codes: 0 built, 1 failed, 3 the disc image is not the one this needs.
#
# Environment:
#   PSXRECOMP_TOOLCHAIN_DIR  use this toolchain instead of finding or downloading one
#   JOBS                     build parallelism (setup.ps1 picks one per 4 GB of RAM)
[CmdletBinding()]
param([string]$Cue, [switch]$NoPause, [switch]$Prepare)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"   # Invoke-WebRequest is very slow with the progress bar
$Root = Split-Path -Parent $PSScriptRoot
Set-Location $Root
if ($Prepare) {
    $NoPause = $true
    # RecompLauncher reads this step's output as UTF-8.
    try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false } catch { }
}
$Play = Join-Path $Root "Bubsy3D"
# Written last by a finished build, removed before a build starts, so a build
# that was cut short never looks finished.
$Stamp = Join-Path $Play "build-stamp.txt"

# Pinned toolchain: RetroPorting cmake-clang-v1, the version this release was
# built and tested with.
$TcVersion = "1.0.14"
$TcUrl = "https://github.com/RetroPortingToolKit/RetroPorting-Toolchains/releases/download/v$TcVersion/cmake-clang-v1-windows-x64.zip"
$TcSha256 = "28da9742385e7ff875b3d9311e8ed89dbdc84f27b6ecba2bc0d0acc11f6d2b4d"
$TcSize = 209497009

function Step([string]$m, [double]$at = -1) {
    if ($Prepare -and $at -ge 0) { [Console]::Out.WriteLine(("progress {0} {1}" -f $at.ToString([Globalization.CultureInfo]::InvariantCulture), $m)) }
    Write-Host "== $m ==" -ForegroundColor Cyan
}
function Fail([string]$m, [int]$code = 1) {
    Write-Host "install: $m" -ForegroundColor Red
    if (-not $NoPause) { Read-Host "Press Enter to close" | Out-Null }
    exit $code
}

Write-Host ""
Write-Host "Bubsy 3D Recompiled - build from your own disc" -ForegroundColor Yellow
Write-Host "This kit contains no game code or data. It needs your own Bubsy 3D (USA)"
Write-Host "disc image (.cue + .bin, or .chd) and builds the game on this PC (a few minutes)."
Write-Host ""

# --- file dates -----------------------------------------------------------
# A zip made in another time zone can unpack with dates in the future; CMake
# and Ninja then re-run configure forever ("Re-running CMake..."). Bring any
# such file back to now. Skips the downloaded toolchain and the build output.
Step "Checking the kit" 0.01
$now = Get-Date
$future = @(Get-ChildItem -LiteralPath $Root -Recurse -File -Force -ErrorAction SilentlyContinue |
    Where-Object { $_.LastWriteTime -gt $now -and $_.FullName.Substring($Root.Length) -notmatch '^\\(toolchain|build-release|build-recompiler|Bubsy3D)\\' })
foreach ($f in $future) { try { $f.LastWriteTime = $now } catch { } }
Write-Host "  $($future.Count) file(s) had future dates"

# --- disc (asked for first, so a finished build needs no download) -------
Step "Disc" 0.02
if (-not $Cue) {
    if ($Prepare) { Fail "no disc image given (-Cue)" }
    $remembered = Join-Path $Root "disc.cfg"
    Add-Type -AssemblyName System.Windows.Forms
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = "Choose your Bubsy 3D (USA) disc image (.cue or .chd)"
    $dlg.Filter = "Disc image (*.cue;*.chd)|*.cue;*.chd"
    if (Test-Path $remembered) {
        $prev = (Get-Content $remembered -TotalCount 1).Trim()
        if ($prev -and (Test-Path -LiteralPath $prev)) { $dlg.InitialDirectory = Split-Path -Parent $prev; $dlg.FileName = Split-Path -Leaf $prev }
    }
    if ($dlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { Fail "no disc image chosen" }
    $Cue = $dlg.FileName
}
if (-not (Test-Path -LiteralPath $Cue -PathType Leaf)) {
    if ($Prepare) { [Console]::Out.WriteLine("wrong-input game That file is not there any more. Choose your disc image again.") }
    Fail "disc image not found: $Cue" 3
}
$Cue = (Resolve-Path -LiteralPath $Cue).Path
Write-Host "  $Cue"

# What this build is: the kit's own revisions (kit-version.txt) and the disc
# image it was made from. Same stamp and the game is there = already built.
$kitVersion = Join-Path $Root "kit-version.txt"
$want = $null
if (Test-Path $kitVersion) { $want = ((Get-Content -LiteralPath $kitVersion) -join "`n") + "`ndisc " + $Cue }
if ($want -and (Test-Path $Stamp) -and (Test-Path (Join-Path $Play "Bubsy3D.exe")) -and
    (((Get-Content -LiteralPath $Stamp) -join "`n") -eq $want)) {
    if ($Prepare) { [Console]::Out.WriteLine("progress 1 Already built") }
    Write-Host "Bubsy 3D is already built from this disc image with this kit." -ForegroundColor Green
    exit 0
}
if (Test-Path $Stamp) { Remove-Item -LiteralPath $Stamp -Force }

# A newer kit unpacked over this one (a launcher update): its files carry a
# fixed old date, so Ninja would take the old objects as current. Start clean
# when the build output is not from this kit; a cut-short build of this same
# kit continues where it stopped.
$BuiltBy = Join-Path $Root "build-kit-version.txt"
if (Test-Path $kitVersion) {
    $kitText = [IO.File]::ReadAllText($kitVersion)
    if (-not (Test-Path $BuiltBy) -or [IO.File]::ReadAllText($BuiltBy) -ne $kitText) {
        foreach ($d in "build-release", "build-recompiler", "generated", ".cache") {
            $p = Join-Path $Root $d
            if (Test-Path $p) { Write-Host "  clearing $d (built by another version)"; Remove-Item -LiteralPath $p -Recurse -Force }
        }
        [IO.File]::WriteAllText($BuiltBy, $kitText)
    }
}

# A full build with its tools takes about 5 GB.
if (-not (Test-Path (Join-Path $Root "build-release"))) {
    $free = (New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($Root))).AvailableFreeSpace / 1GB
    if ($free -lt 5) { Fail ("not enough free disk space: the build needs about 5 GB and this drive has {0:N1} GB. Free some up and try again." -f $free) }
}

# --- toolchain ------------------------------------------------------------
Step "Build tools" 0.05
function Test-Toolchain([string]$d) { $d -and (Test-Path "$d\bin\cmake.exe") -and (Test-Path "$d\python\python.exe") }
$tc = $null
foreach ($cand in @($env:PSXRECOMP_TOOLCHAIN_DIR, (Join-Path $Root "toolchain"), "$env:USERPROFILE\retcomm-toolchain")) {
    if (Test-Toolchain $cand) { $tc = $cand; break }
}
if ($tc) {
    Write-Host "  using $tc"
} else {
    $tc = Join-Path $Root "toolchain"
    $zip = Join-Path $Root "toolchain-download.zip"
    Write-Host "  downloading cmake-clang-v1 $TcVersion ($([math]::Round($TcSize / 1MB)) MB)..."
    Write-Host "  from $TcUrl"
    try {
        # curl.exe ships with Windows 10 1803+ and shows progress; fall back to Invoke-WebRequest.
        if (Get-Command curl.exe -ErrorAction SilentlyContinue) {
            & curl.exe -L --fail --retry 3 -o $zip $TcUrl
            if ($LASTEXITCODE -ne 0) { throw "curl exited $LASTEXITCODE" }
        } else {
            Invoke-WebRequest -Uri $TcUrl -OutFile $zip -UseBasicParsing
        }
    } catch { Fail "toolchain download failed: $_" }
    Write-Host "  checking SHA-256..."
    $h = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLower()
    if ($h -ne $TcSha256) { Remove-Item $zip -Force; Fail "toolchain download is corrupt (SHA-256 $h). Run again." }
    Write-Host "  unpacking..."
    $tmp = Join-Path $Root "toolchain-unpack"
    if (Test-Path $tmp) { Remove-Item -Recurse -Force $tmp }
    Expand-Archive -LiteralPath $zip -DestinationPath $tmp
    # The zip holds either the toolchain itself or one top-level folder.
    $inner = $tmp
    $kids = @(Get-ChildItem $tmp)
    if ($kids.Count -eq 1 -and $kids[0].PSIsContainer) { $inner = $kids[0].FullName }
    if (Test-Path $tc) { Remove-Item -Recurse -Force $tc }
    Move-Item $inner $tc
    if (Test-Path $tmp) { Remove-Item -Recurse -Force $tmp }
    Remove-Item $zip -Force
    if (-not (Test-Toolchain $tc)) { Fail "toolchain unpacked to $tc but cmake.exe / python.exe are missing" }
    Write-Host "  installed to $tc"
}
$env:PSXRECOMP_TOOLCHAIN_DIR = $tc

# --- recompile and build ------------------------------------------------
Step "Recompiling and building the game from your disc" 0.15
if ($Prepare) {
    # Turn setup.ps1's steps and Ninja's [n/m] into progress lines. The build
    # tools report on stderr, so it is merged in; under "Stop" the first such
    # line would end the script.
    $ErrorActionPreference = "Continue"
    $from = 0.15; $to = 0.20; $last = 0.15; $what = "Building the recompiler"
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot "setup.ps1") $Cue 2>&1 | ForEach-Object {
        $line = "$_"
        [Console]::Out.WriteLine($line)
        $at = -1
        if     ($line -match '^== Disc')      { $from = 0.20; $to = 0.22; $at = 0.20; $what = "Checking your disc" }
        elseif ($line -match '^== Recompile') { $from = 0.22; $to = 0.45; $at = 0.22; $what = "Recompiling the game code" }
        elseif ($line -match '^== Build')     { $from = 0.45; $to = 0.94; $at = 0.45; $what = "Building the game" }
        elseif ($line -match '^\s*\[(\d+)/(\d+)\]' -and [int]$Matches[2] -gt 0) {
            $at = $from + ($to - $from) * [int]$Matches[1] / [int]$Matches[2]
        }
        if ($at -ge $last + 0.01) {
            $last = $at
            [Console]::Out.WriteLine(("progress {0} {1}" -f $at.ToString("0.00", [Globalization.CultureInfo]::InvariantCulture), $what))
        }
    }
    $ErrorActionPreference = "Stop"
} else {
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot "setup.ps1") $Cue
}
if ($LASTEXITCODE -eq 3) {
    $why = "That disc image isn't Bubsy 3D: Furbitten Planet (USA, SLUS-00110), or a file it needs is missing."
    if ($Prepare) { [Console]::Out.WriteLine("wrong-input game $why") }
    Fail $why 3
}
if ($LASTEXITCODE -ne 0) { Fail "the build stopped (see the messages above)" }

# --- tidy play folder -----------------------------------------------------
# Only what the game needs, away from build-release's clutter. Rerunning keeps
# the player's settings there.
Step "Copying the game into its folder" 0.95
& powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot "make_play_folder.ps1") -Dest $Play
if ($LASTEXITCODE -ne 0) { Fail "could not make the Bubsy3D play folder" }

if ($want) { [IO.File]::WriteAllText($Stamp, $want) }
if ($Prepare) {
    # RecompLauncher starts the game itself (recomplauncher.json "start").
    [Console]::Out.WriteLine("progress 1 Built")
    exit 0
}

# --- shortcuts to the game ------------------------------------------------
# The exe finds its disc (disc.cfg) and game.toml beside itself. The shortcut
# adds where memory cards live: %APPDATA%\bubsy3d-recomp (standard
# 128 KB .mcd images that emulators can read), the same as Bubsy3D.ps1.
Step "Shortcuts"
$exe = Get-ChildItem -Path (Join-Path $Root "Bubsy3D") -Filter "Bubsy3D*.exe" -File | Select-Object -First 1
if (-not $exe) { Fail "Bubsy3D.exe not found in the Bubsy3D play folder" }
$cards = Join-Path $env:APPDATA "bubsy3d-recomp"
New-Item -ItemType Directory -Force $cards | Out-Null
function New-GameShortcut([string]$lnkPath) {
    # Shell.Application, not WScript.Shell: that one fails on letters outside the
    # PC's own code page. It fills in an existing (here empty) .lnk file.
    [IO.File]::WriteAllBytes($lnkPath, [byte[]]@())
    $dir = (New-Object -ComObject Shell.Application).NameSpace([string](Split-Path -Parent $lnkPath))
    $l = $dir.ParseName([string](Split-Path -Leaf $lnkPath)).GetLink
    $l.Path = $exe.FullName
    $l.Arguments = "--memcard-dir `"$cards`""
    $l.WorkingDirectory = $exe.DirectoryName
    $l.SetIconLocation($exe.FullName, 0)
    $l.Description = "Bubsy 3D Recompiled"
    $l.Save($lnkPath)
    Write-Host "  $lnkPath"
}
New-GameShortcut (Join-Path $Root "Bubsy 3D.lnk")
if (-not $NoPause) {
    $ans = Read-Host "  Add a Bubsy 3D shortcut to your desktop too? [Y/n]"
    if ($ans -notmatch '^\s*[nN]') {
        New-GameShortcut (Join-Path ([Environment]::GetFolderPath("Desktop")) "Bubsy 3D.lnk")
    }
}

Write-Host ""
Write-Host "Bubsy 3D is built. Start it with the 'Bubsy 3D' shortcut" -ForegroundColor Green
Write-Host "Your memory cards are in $cards." -ForegroundColor Green
if (-not $NoPause) { Read-Host "Press Enter to close" | Out-Null }
