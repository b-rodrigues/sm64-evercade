# sm64-evercade

Native Super Mario 64 port for the Evercade VS-R.

The game code is [sm64ex](https://github.com/sm64pc/sm64ex) (branch `nightly`), vendored in `vendor/sm64ex`, which already includes an SDL2 + OpenGL ES 2 (`USE_GLES`) backend, software SDL2 audio, file-based EEPROM saves, and remappable controls. The cross toolchain is [EverSDK](https://github.com/JohnnyonFlame/EverSDK).

This repository contains the `sm64ex` decompilation sources, not a ROM (`*.z64`/`*.n64`/`*.v64`) or raw extracted ROM output. Supply your own Super Mario 64 (USA) ROM at build time, and keep supplied ROMs, extracted assets, and compiled game binaries out of git.

## Status

- `nix build .#eversdk` builds the EverSDK `armhf` toolchain and target libraries offline from `eversdk-tarballs`.
- On desktop Linux (`TARGET_EVERCADE=1`), the OpenGL ES 2 build compiles, links, and renders the title screen.
- On Evercade VS-R (`TARGET_EVERCADE=1 EVERCADE=1`), the 32-bit ARM (`armhf`) binary compiles and links against EverSDK's `libSDL2` and `libmali`/`libGLESv2`.
- Nothing has been run on a VS-R yet.

## Development shell

```sh
nix develop
```

The shell provides the desktop build tools (`gcc`, `gnumake`, `python3`, `hexdump`, `SDL2`, `libglvnd`) and cross-build helpers (`gdb`, `openssh`).

## EverSDK

```sh
nix build .#eversdk
```

This builds the EverSDK `armhf` toolchain and target libraries from the pinned EverSDK source. `eversdk-tarballs` downloads and verifies the source tarballs in a fixed-output derivation, and `eversdk` builds offline into `./result`.

## Building the game

Put your ROM at `vendor/sm64ex/baserom.us.z64`.

Desktop Linux (SDL2 + OpenGL ES 2):

```sh
nix develop
make -C vendor/sm64ex TARGET_EVERCADE=1 -j$(nproc)
./vendor/sm64ex/build/us_evercade/sm64.us.f3dex2e
```

Evercade VS-R (`armhf`) full EverSD package:

```sh
nix run .#package
# Outputs:
#   build/eversd/                       (extract/copy game/ and special/ onto EverSD root)
#   build/sm64-evercade-eversd.tar.gz   (archive of the above)
```

Or step-by-step:

```sh
nix build .#eversdk
nix develop
make -C vendor/sm64ex TARGET_EVERCADE=1 EVERCADE=1 EVERSDK=$PWD/result -j$(nproc)
./scripts/make-eversd-package.sh
```

## VS-R controls (d-pad pad, no stick)

| VS-R | Game |
|---|---|
| D-pad | Move (full run) |
| Hold Select | Walk |
| A | A (jump) |
| X | B (attack / dive) |
| Y | C-up |
| B | C-down |
| L1 | C-left |
| R1 | C-right |
| L2 | Z (crouch / ground pound) |
| R2 | R (camera) |
| Start | Start (pause) |
| Hold Select + Start (~1.5s) | Exit game (pauses briefly before exiting) |
| Home / Menu | Open in-game menu (Resume, Exit Game, Controls, Display, Sound) |

Logging to `special/sm64/sm64.log` is off by default; create an empty `special/sm64/debug` file on the SD card to enable it. If no SDL `GameController` mapping matches the pad on the VS-R, the raw-joystick fallback logs detected joysticks and inputs when debug logging is enabled, and holding any two buttons for ~2s exits the game.

Keyboard on desktop: arrows move, X = A, C = B, Space = Z, E = R, Q = L, I/K/J/L = C buttons, Enter = Start, left Shift = walk. Standard controls can be remapped in the in-game Options menu (`sm64config.txt`); `key_walk` is configured in `sm64config.txt`.

Saves go to `$HOME/.local/share/sm64ex/sm64_save_file.bin` by default, or to the directory passed with `--savepath <dir>` (e.g. `--savepath .` or `--savepath '!'`).

## Licensing notes

The Fast3D renderer sources (`src/pc/gfx/` in `sm64ex`) allow redistribution in source form only, not as binaries. Keep that in mind before distributing a built binary.
