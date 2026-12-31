# sm64-evercade

Native Super Mario 64 port for the Evercade VS-R.

The game code is the Super Mario 64 decompilation as carried by the Dreamcast port [sm64-dc](https://github.com/jnmartin84/sm64-dc) (branch `ootpvr`), vendored in `vendor/sm64-dc`. The Dreamcast platform layer (PowerVR renderer, KallistiOS audio, VMU saves, SH4 math) is replaced for desktop Linux and Evercade by an SDL2 + OpenGL ES 2 layer in `vendor/sm64-dc/src/pc/evercade`. The renderer front end, OpenGL backend and SDL2 window manager in that directory come from [sm64-port](https://github.com/sm64-port/sm64-port). The cross toolchain is [EverSDK](https://github.com/JohnnyonFlame/EverSDK).

This repository does not contain a ROM or any assets extracted from one. Build the game from your own Super Mario 64 (USA) ROM, and keep that ROM and the extracted assets out of git.

## Status

- The SDL2 / OpenGL ES platform layer, the portable replacement for the SH4 math header, file-based saves, SDL audio and the VS-R d-pad mapping are in place.
- On desktop Linux, every platform source file compiles.
- The full game has not been linked or run, because no ROM is available to extract assets from. The title screen has not been reached.
- Nothing has been run on a VS-R.

## Development shell

```sh
nix develop
```

The shell has the host tools EverSDK needs, plus `hexdump`, SDL2 and OpenGL ES headers for the desktop build.

## EverSDK

```sh
nix build .#eversdk
```

This builds the EverSDK `armhf` toolchain and target libraries from the pinned EverSDK source. EverSDK downloads crosstool-ng and the library sources during the build, so the derivation needs network access. It is a fixed-output derivation.

## Building the game

Put your ROM at `vendor/sm64-dc/baserom.us.z64`.

Desktop Linux:

```sh
nix develop
make -C vendor/sm64-dc TARGET_EVERCADE=1 -j$(nproc)
./vendor/sm64-dc/build/us_evercade/sm64.us.f3dex2e
```

Evercade VS-R (armhf):

```sh
nix build .#eversdk
make -C vendor/sm64-dc TARGET_EVERCADE=1 EVERCADE=1 EVERSDK=$PWD/result -j$(nproc)
```

## VS-R controls (d-pad pad, no stick)

| VS-R | Game |
|---|---|
| D-pad | Move (full run) |
| Hold R2 | Walk |
| A | A (jump) |
| B | B (attack / dive) |
| L2 | Z (crouch / ground pound) |
| X / Y / L1 / R1 | C-left / C-up / C-down / C-right |
| Start | Start (pause) |

Keyboard on desktop: arrows move, X = A, C = B, Space = Z, I/K/J/L = C buttons, Enter = Start, left Shift = walk.

Saves go to `sm64_save_file.bin` in the working directory, or to `$SM64_SAVE_PATH`.

## Licensing notes

The Fast3D renderer sources (`src/pc/gfx/LICENSE.txt` in sm64-dc, and the sm64-port renderer files copied here) allow redistribution in source form only, not as binaries. Keep that in mind before distributing a built binary.
