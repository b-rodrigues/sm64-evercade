# Implementation plan: native Super Mario 64 on Evercade VS-R

This plan documents the port architecture and remaining hardware-verification steps on the Evercade VS-R. Follow the steps in order. Do not skip a verification step, and do not mark a step done unless its check passed.

## Goal

Run a native Super Mario 64 build on an Evercade VS-R via EverSD at a stable 30 frames per second, with GLES2 rendering, sound, EEPROM saves, and D-pad controls.

## Hard constraints

- Target device: Evercade VS-R. It has a 1.5 GHz quad-core ARM CPU, 512 MB RAM, and 1080p HDMI output. The controllers in use have a d-pad and no analog stick.
- Homebrew is built with EverSDK for 32-bit ARM (`armhf`). Graphics are SDL2 plus OpenGL ES 2 (`USE_GLES`). Do not use the n64hub recompilation or RT64. RT64 needs Vulkan 1.2, Direct3D 12, or Metal.
- Base source: `vendor/sm64ex`, from https://github.com/sm64pc/sm64ex (`nightly`).
- The repository must not contain a ROM, or assets extracted from one. Use only a ROM the user supplies from their own copy. Do not download a ROM from a ROM site.
- Do not commit `*.z64`, `*.n64`, `*.v64`, `baserom*`, extracted assets, build directories, EverSD tarballs, or EverSDK build trees.
- The Fast3D renderer sources allow redistribution in source form only, not as binaries. Do not publish a built game binary.
- Commit and push only when the user has asked for that.

## Current state

Done:

- `flake.nix` builds both `eversdk-tarballs` (fixed-output derivation) and `eversdk` (`packages.<system>.eversdk`), plus `apps.<system>.package` (`nix run .#package`) and `devShells.<system>.default`.
- `vendor/sm64ex` compiles cleanly on desktop Linux (`TARGET_EVERCADE=1`, SDL2 + GLES2) and cross-compiles cleanly for `armhf` (`TARGET_EVERCADE=1 EVERCADE=1`, defining `EVERCADE_DEVICE`).
- Desktop title screen verified via SDL2/GLES2 and PPM frame dump.
- `scripts/make-eversd-package.sh` builds the EverSD launcher layout (`build/eversd/`) and archive (`build/sm64-evercade-eversd.tar.gz`) using `/tmp/sm64` staging for FAT32 `noexec` mounts, `--savepath "${APP_DIR}"`, `libSDL2-2.0.so.0`, and generated `.png` artwork.

Remaining:

- First-boot hardware test on an actual Evercade VS-R (Step 8).

## Steps 1–4. Foundation & Nix EverSDK (done)

- `flake.nix` provides `devShells.default`, `eversdk-tarballs` (fixed-output tarball download), and `eversdk` (`toolchain/bin/arm-linux-gnueabihf-gcc`, sysroot with SDL2 + Mali GLES2).
- The `gl_HOST_CPU_C_ABI_32BIT` GMP configure error was resolved via Nix hardening overrides (`NIX_HARDENING_ENABLE=""`) and native host autotools/python shebang patching.
- Switched from `sm64-dc` to `vendor/sm64ex` (`TARGET_EVERCADE=1` / `USE_GLES`).

## Step 5. Link and run the title screen on desktop (done)

1. Place the USA big-endian ROM (SHA-1 `9bef1128717f958171a4afac3ed78ee2bb4e86ce`) at `rom/Super Mario 64 (USA).z64` or `vendor/sm64ex/baserom.us.z64`.
2. Build desktop GLES2 target:

   ```sh
   nix develop
   make -C vendor/sm64ex TARGET_EVERCADE=1 -j$(nproc)
   ```

3. Run `./vendor/sm64ex/build/us_evercade/sm64.us.f3dex2e` (`SM64_SCREENSHOT_FRAME=120 SM64_SCREENSHOT_PATH=shot.ppm SM64_SCREENSHOT_EXIT=1` captures a PPM frame dump for packaging artwork).

## Step 6. VS-R d-pad controls (implemented)

The stock VS-R pad has a d-pad, A/B/X/Y, L1/R1, L2/R2, and Start/Select, and no analog stick.

Default mapping (`vendor/sm64ex/src/pc/configfile.c`, `controller_sdl2.c`):

| VS-R | Game |
| --- | --- |
| D-pad | Move, full running speed |
| Hold Select | Walk, by sending a smaller stick value (`key_walk`) |
| A | A (jump) |
| X | B (attack / dive) |
| Y | C-Up |
| B | C-Down |
| L1 | C-Left |
| R1 | C-Right |
| L2 | Z (crouch / ground pound) |
| R2 | R (camera) |
| Start | Start (pause) |
| Hold Select + Start (~1.5s) | Exit game (`EVERCADE_DEVICE`; pauses briefly before exiting) |

Desktop keyboard defaults: arrows move, X = A, C = B, Space = Z, E = R, Q = L, I/K/J/L = C buttons, Enter = Start, left Shift = walk (`key_walk`). Gamepad and keyboard buttons are rebindable in the Options menu (`sm64config.txt`), except `key_walk` which must be edited in `sm64config.txt`.

## Step 7. Cross-compile and package for EverSD (implemented)

Build the `armhf` binary and EverSD archive via the flake app:

```sh
nix run .#package
```

`scripts/make-eversd-package.sh` strips `sm64.us.f3dex2e` and `libSDL2-2.0.so.0`, sets `$ORIGIN` RPATH, logs `DT_NEEDED` entries, generates `special/sm64.sh` with `/tmp/sm64` staging and `--savepath "${APP_DIR}"`, and packs `build/eversd/` into `build/sm64-evercade-eversd.tar.gz`. Device builds (`EVERCADE=1`) define `EVERCADE_DEVICE`, defaulting `configWindow` to `640x480` fullscreen (`SDL_WINDOW_FULLSCREEN`).

## Step 8. Run on the VS-R

Only do this when the user has the device and EverSD homebrew available.

1. EverSD support for the VS-R was added in November 2026. The VS family debug shell is described by EverSDK as SSH, rather than the ADB path used by the original handheld. Confirm the VS-R path before relying on it.
2. Unpack `build/sm64-evercade-eversd.tar.gz` (or copy `build/eversd/game/` and `build/eversd/special/`) to the SD card root. Compiled game assets are embedded inside `special/sm64/sm64.us.f3dex2e`; do not put ROMs or compiled binaries in git.
3. Start the game and check the title screen (and inspect `special/sm64/sm64.log` for SDL video/controller diagnostics and exit status).
4. Check d-pad movement, jump, attack, crouch, camera, pause, sound, and that a save survives a restart.
5. If the frame rate drops below 30 in the castle or Bob-omb Battlefield, reduce resolution or effects before changing game logic.

Done when the title screen is visible on the VS-R and the checks above are recorded.

## Step 9. Commit and push

1. Review `git status` and the diff.
2. Make sure no ROM, extracted asset, object file, or SDK build output is staged.
3. Commit the source, flake, README, and this plan.
4. Push to `origin main` of `b-rodrigues/sm64-evercade` only if the user asked to push.
5. Verify the remote commit with `git ls-remote --heads origin` and by listing the pushed files.

Done when the remote contains the intended commit and none of the excluded files.

## Reporting

Report:

- the commits created and whether they were pushed
- whether `nix build .#eversdk` succeeded, and the compiler path if it did
- whether the desktop platform files compile
- whether the game linked
- whether the title screen was seen, and how that was checked
- whether a ROM was available
- what remains blocked

Do not claim the title screen was reached unless it was actually displayed.
