# Bubsy 3D: Furbitten Planet — Recompiled

<a href="https://recomplauncher.com/game/bubsy3drecomp"><picture><source media="(prefers-color-scheme: dark)" srcset="https://recomplauncher.com/assets/press/launcher/badge-light.svg"><img alt="Get it on RecompLauncher" src="https://recomplauncher.com/assets/press/launcher/badge-dark.svg" height="48"></picture></a>

A native PC build of *Bubsy 3D: Furbitten Planet* (PlayStation, USA, 1996,
SLUS-00110; Eidetic / Accolade). The game's MIPS executables are statically
recompiled to C by
[psxrecomp](https://github.com/RetroPortingToolKit/psxrecomp) and linked
against a runtime that stands in for the console hardware. It is an ordinary
Windows program, not an emulator.

**This repository contains no game data.** No disc images, no extracted
executables, no BIOS, no recompiled code. You build everything from your own
copy of the game.

## Status

| Area | State |
| --- | --- |
| Boot, Accolade / Eidetic logos, intro movie | works |
| Title menu, loading screen, level 1 ("Claws for Alarm") | works |
| Level executables (`MENU.EXE`, `L0`..`L20`) | compiled ahead of time from your disc |
| Sound (music, voice clips, movie audio) | plays |
| Later levels, level-to-level transitions | not yet tested |
| Memory card saves | not yet tested |
| Long unattended soak | 100,000 frames (~55 min of play) in level 1 with both mods on: no crash, hang or unknown code; sound throughout |
| Fullscreen | Alt+Enter / Ctrl+F (see Controls) |
| Widescreen / ultrawide (16:9, 21:9, 32:9, fit) | optional mod, see Mods |
| Right-stick camera | optional mod, see Mods |
| Platforms | Windows 10/11 x64 only so far |

The disc holds one executable per level besides the boot program; the game
loads each one over the last with the BIOS `LoadExec`. All 22 are extracted
from your disc, verified, and compiled to native code when you build. Movies,
XA voice clips and level data stream from the disc image at run time.

## Quick start: release kit (Windows 10/11 x64)

The [Releases](https://github.com/Blake20039/Bubsy3DRecomp/releases)
page has a build kit, `Bubsy3D-<version>-Windows-x64-kit.zip`. Like this
repository it holds no game code; it builds the game from your disc without
Git or any manual setup.

1. Unzip it to a short path, for example `C:\Games\Bubsy3D`.
2. Run **Build Bubsy 3D.bat** and choose your `.cue` or `.chd` (see the disc
   requirements below). The first run downloads the RetroPorting toolchain
   (about 200 MB, checked by SHA-256) into the kit's `toolchain\` folder, then
   runs `scripts\setup.ps1`.
3. Start the game with the **Bubsy 3D** shortcut the build made (in the kit
   folder, and on the desktop if you said yes).

The build copies just what the game needs into the kit's `Bubsy3D\` folder
(`scripts\make_play_folder.ps1`); your settings live there, and the shortcut
keeps memory cards in `%APPDATA%\bubsy3d-recomp\`. Running the build again
replaces the game files and keeps your settings. The folder holds code
compiled from your disc: it is for your own use, do not share it.

### RecompLauncher and Quiver

Both launchers install the kit from this repository's releases; neither hosts
game files.

- [RecompLauncher](https://recomplauncher.com) reads `recomplauncher.json` at
  the top of the kit. Easy Setup asks for your disc image, checks the serial
  (SLUS-00110) and builds the game without a window
  (`Build Bubsy 3D.bat -Prepare`). The first build downloads the toolchain,
  needs about 5 GB free and takes 15-30 minutes; each new release builds
  again. Play starts the game directly, with full screen, V-Sync and volume on
  the game's page. The ultrawide view, right-stick camera and controls are in
  the game's own menu: press F10, or set **Start With** to the game's menu.
  Memory cards are kept in `recompdata\saves` in the game's folder.
- [Quiver](https://quiverlauncher.com) downloads and unpacks the kit zip.
  Then run **Build Bubsy 3D.bat** in the folder it installed to, as above.

Windows only, like the kit: the setup step is a `.bat` and has not been tried
under Proton.

### Publishing a release (maintainers)

1. Bump `VERSION` and commit.
2. Tag `v<VERSION>` and push the tag. `.github/workflows/release.yml` checks
   out the repo with its submodules, runs `scripts/package_kit.py` (which
   refuses to package anything that looks like game data) and publishes the
   kit zip as a GitHub Release. Running the workflow by hand from the Actions
   tab builds the zip as a workflow artifact without releasing.

`python scripts/package_kit.py` builds the same zip locally into `dist\`.

The rest of this file is for building from a git checkout.

## Requirements (Windows 10/11 x64)

- Your own dump of *Bubsy 3D - Furbitten Planet (USA)* as `.cue` + `.bin`, or as `.chd`.
  SHA-1 of the data track: `4eb2cc4cf6d84470bb97217108ac713302978b53`.
- Git for Windows: `winget install Git.Git`
- The RetroPorting toolchain (clang, CMake, Ninja, Python, SDL3): download
  `cmake-clang-v1-windows-x64.zip` from
  [RetroPorting-Toolchains releases](https://github.com/RetroPortingToolKit/RetroPorting-Toolchains/releases)
  and unzip it to `%USERPROFILE%\retcomm-toolchain` (or set
  `PSXRECOMP_TOOLCHAIN_DIR`).
- Several GB of free disk and 16 GB+ RAM (the level executables make a large
  build).

No BIOS dump is needed: the build uses the bundled open-source OpenBIOS.

Linux and Steam Deck builds are not set up yet.

## Build

```powershell
git clone --recurse-submodules <this repository>
cd Bubsy3DRecomp
powershell -ExecutionPolicy Bypass -File scripts\install-hooks.ps1
powershell -ExecutionPolicy Bypass -File scripts\setup.ps1 "D:\Games\Bubsy 3D - Furbitten Planet (USA).cue"
```

`setup.ps1` builds the recompiler, checks your disc against the known
release, extracts every executable into `disc\` and checks each SHA-1,
recompiles them into `generated\` (the boot program plus the AOT profile in
`aot\overlays.json` for the menu and level executables), builds the game into
`build-release\`, and records where your disc is so the game can stream from
it. All of those folders are gitignored.

| Variable | Effect |
| --- | --- |
| `JOBS` | build parallelism. Default: one job per 4 GB of RAM. Too many jobs runs out of memory, and the compiler then dies without a message. |
| `PSXRECOMP_AOT_WORKERS` | parallel level-executable compiles (default: cores - 2; lower it on machines with little RAM) |
| `BUBSY_SKIP_VERIFY=1` | skip the SHA-1 checks (other revisions; untested) |
| `PSXRECOMP_FRAMEWORK` | build against another psxrecomp checkout |
| `PSXRECOMP_TOOLCHAIN_DIR` | toolchain location |
| `BUILD_DIR` | build folder (default `build-release`) |

## Play

```powershell
.\Bubsy3D.ps1
```

The launcher window opens first (settings, controls, BIOS/disc check). Press
Play. Pass `--no-launcher` to go straight into the game.

| Variable | Effect |
| --- | --- |
| `BUBSY_DISC` | disc image (default: the one `setup.ps1` recorded) |
| `BUBSY_MEMCARD_DIR` | memory card folder (default `%APPDATA%\bubsy3d-recomp`) |

## Controls

Keyboard (rebind in the launcher's Controls page or `build-release\keybinds.ini`):

| PlayStation | Key |
| --- | --- |
| D-pad | Arrow keys |
| Cross / Circle / Square / Triangle | X / S / Z / A |
| L1 / R1 / L2 / R2 | Q / W / E / R |
| Start / Select | Enter / Right Shift |

Gamepads are picked up through SDL's game-controller database (Xbox,
DualShock/DualSense, Switch Pro and others) and map by position.

Host hotkeys (runtime defaults, rebindable in the launcher's Hotkeys page):

| Key | Effect |
| --- | --- |
| Alt+Enter / Ctrl+F | toggle fullscreen |
| Ctrl+L / F10 | open the launcher (settings, quit) |
| F5 / Shift+F5 | quick save / quick load state |
| F7 | save-state menu |
| Tab (hold) / F9 | fast forward / toggle fast forward |
| Keypad + / - | volume |

## Saves

Memory cards are standard 128 KB raw images (`.mcd`), readable by emulators,
stored in `%APPDATA%\bubsy3d-recomp` unless `BUBSY_MEMCARD_DIR` says
otherwise. They are created on first use.

## Mods

Two optional mods ship with the game. Turn them on in the launcher
(Ctrl+L / F10, **Mods** page). Both are off by default and apply from the next
start.

**Widescreen / Ultrawide** (`bubsy.enhancement.widescreen`, Display). Renders
the 3D levels wider than 4:3 instead of stretching them: 16:9, 21:9
(ultrawide, the default choice), 32:9 (super ultrawide) or Fit to Window.
The HUD keeps its shape in the middle of the screen. The logos, the intro
movie, the title, loading and level-title screens are 2D art and stay 4:3
with side bars.

**Right-stick camera** (`bubsy.enhancement.camera`, Gameplay). The original
game has no camera control: the camera always trails Bubsy. With this mod the
right analog stick swings the camera around him (left/right, all the way
round) and raises it to look down on him (pull down; push up to bring it back).
Bubsy's own controls do not change: they stay relative to Bubsy, as in the
original. Options:

| Option | Choices |
| --- | --- |
| Return behind Bubsy | On (eases back shortly after you let go) / Off (stays put) |
| Turn speed | Slow / Normal / Fast |
| Invert left/right, Invert up/down | Off / On |

The camera never goes lower than the game's own camera, since the levels'
floors are invisible from below. Swung round, it can clip into walls the
original camera never faced. It needs a gamepad with a right stick: the
keyboard has no right-stick keys unless you bind them on the launcher's
Controls page.

## Options

Runtime command-line options (pass through `Bubsy3D.ps1`):

| Option | Effect |
| --- | --- |
| `--no-launcher` | skip the launcher |
| `--disc <cue>` | disc image |
| `--memcard-dir <dir>` | memory card folder |
| `--renderer software\|opengl\|vulkan` | renderer |
| `--capture-out <dir> --capture-every N --exit-at-frame N` | unattended run in a hidden window: write frames as PNG and exit |
| `--capture-wav <file>` | record the audio output |
| `--input-script <file>` | scripted input: lines of `<frame> BUTTON+BUTTON`, `-` releases |

`scripts\playthrough.ps1 -Out work\run1 -Frames 6000 [-InputScript <file>] [-Wav] [-DebugServer]`
wraps the capture options for debugging runs. `-DebugServer` opens the
runtime's TCP debug server on port 4395. The framework's environment
variables for tracing are listed in `psxrecomp\docs`.

Volume, internal resolution, filtering, mute and similar settings live in the
launcher and persist in `settings.toml` beside the executable.

## Contributing

- Never commit game data. The pre-commit hook (`scripts\install-hooks.ps1`)
  refuses disc images, executables, saves, dumps, game files (`.XA`, `.STR`,
  `.HOG`, `.TZP`, `.TIM`, `.VB`, `.VH`, ...), anything under `generated\`/
  `disc\`/`build*\`/`work\`, and any file over 2 MB.
- Never edit `generated\`. Fix the seed list (`seeds\ghidra_funcs.txt`),
  `game.toml`, `aot\overlays.json`, or the framework, then regenerate.
- Framework fixes go to the psxrecomp submodule on branch
  `feature/bubsy-3d-support`; commit and push them there first, then commit
  the new submodule pointer here.

## Legal

Not affiliated with or endorsed by Accolade, Eidetic, the Bubsy rights
holders or Sony Interactive Entertainment. You must supply your own legally
obtained copy of the game. psxrecomp is licensed under PolyForm Noncommercial
1.0.0 (see `psxrecomp\LICENSE` and `psxrecomp\PERMISSIONS.md`); this project is
noncommercial.
