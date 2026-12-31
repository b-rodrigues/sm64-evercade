# Implementation plan: native Super Mario 64 on Evercade VS-R

This plan is written for an agent continuing the port. Follow the steps in order. Do not skip a verification step, and do not mark a step done unless its check passed.

## Goal

Get a native Super Mario 64 build running on an Evercade VS-R, starting from the decompilation as carried by the Dreamcast port, and reach at least the title screen.

The first visible milestone is the title screen or file-select screen on desktop Linux. The second is the same screen on the VS-R, at a stable 30 frames per second, with sound, saves, and d-pad controls.

## Hard constraints

- Target device: Evercade VS-R. It has a 1.5 GHz quad-core ARM CPU, 512 MB RAM, and 1080p HDMI output. The controllers in use have a d-pad and no analog stick.
- Homebrew is built with EverSDK for 32-bit ARM (`armhf`). Graphics are SDL2 plus OpenGL ES. Do not use the n64hub recompilation or RT64. RT64 needs Vulkan 1.2, Direct3D 12, or Metal.
- Base source: `vendor/sm64-dc`, from https://github.com/jnmartin84/sm64-dc branch `ootpvr`.
- The repository must not contain a ROM, or assets extracted from one. Use only a ROM the user supplies from their own copy. Do not download a ROM from a ROM site.
- Do not commit `*.z64`, `*.n64`, `*.v64`, `baserom*`, extracted assets, build directories, or EverSDK build trees.
- The Fast3D renderer sources allow redistribution in source form only, not as binaries. Do not publish a built game binary.
- Commit and push only when the user has asked for that.

## Current state

Already in the tree, but not necessarily committed:

- `vendor/sm64-dc` is the Dreamcast port source.
- `vendor/sm64-dc/src/pc/evercade` contains an SDL2 platform layer: `pc_main_evercade.c`, OpenGL renderer files, SDL2 windowing, `audio_sdl.c`, controller files, `ultra_evercade.c`, and a portable `sh4zam.h`.
- `vendor/sm64-dc/Makefile.evercade` is the Evercade build fragment.
- `flake.nix` has a development shell and a package `eversdk`.
- The README says every platform source file compiles on desktop Linux, and that the full game has not been linked because no ROM is available.

Known failure:

- An EverSDK toolchain build failed in crosstool-ng while installing GMP for the host. The log includes `./configure: line 12133: gl_HOST_CPU_C_ABI_32BIT: command not found`, then `configure: error: could not find a working compiler`, then `Build failed in step 'Installing GMP for host'`. The flake package currently has a placeholder output hash, `sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=`, so `nix build .#eversdk` has not produced a usable SDK.

Not done:

- The game has not been linked.
- The title screen has not been shown.
- Nothing has been run on a VS-R.

## Step 1. Record the starting point

1. Run `git status -sb` and `git log --oneline`.
2. Confirm there is no ROM in the tree: `find . -iname '*.z64' -o -iname '*.n64' -o -iname '*.v64' -o -iname 'baserom*'`.
3. Read `README.md`, `flake.nix`, `vendor/sm64-dc/Makefile.evercade`, and the files under `vendor/sm64-dc/src/pc/evercade`.
4. Write down which of the claims in "Current state" are still true.

Done when you know the current commit, the uncommitted files, and whether a user-supplied ROM is present.

## Step 2. Make the Nix development shell reliable

1. Enter the shell with `nix develop`.
2. Check that these commands exist inside it: `gcc`, `g++`, `make`, `cmake`, `meson`, `ninja`, `python3`, `patchelf`, `wget`, `git`, `hexdump`, `pkg-config`.
3. Check that SDL2 and OpenGL ES headers are visible, for example with `pkg-config --exists sdl2` and by locating `GLES2/gl2.h`.
4. Fix the shell if any required tool is missing. Keep EverSDK's own host requirements: git, a C/C++ compiler, autoconf, automake, libtool, ninja, meson, cmake, bison, flex, gawk, gettext, help2man, ncurses, texinfo, unzip, libffi, expat, patchelf, gperf, intltool.

Done when `nix develop` starts and the tools above are present.

## Step 3. Make the flake build EverSDK

The user asked for the flake to build EverSDK, not only to provide its source.

1. Inspect `packages.x86_64-linux.eversdk` in `flake.nix`.
2. Build it with `nix build .#eversdk`. The build downloads crosstool-ng and library sources, so it needs network access.
3. If the placeholder hash is still present, let the build fail on the hash only after the SDK itself builds, then put the real hash in `flake.nix` and rebuild.
4. If crosstool-ng fails in GMP with `gl_HOST_CPU_C_ABI_32BIT: command not found`, treat that as the current blocker. Find why the host compiler or gnulib check fails inside the Nix build, and fix the derivation rather than bypassing the SDK. Possible causes to check, without assuming one: the Nix compiler wrapper, a missing host tool, or an old crosstool-ng configure script that breaks with the current host tools.
5. After a successful build, confirm the output contains an `armhf` compiler and the CMake toolchain file. Expected paths inside the EverSDK output are `toolchain/bin/arm-linux-gnueabihf-gcc` and `toolchain/armhf.cmake`. Adjust the check if the install layout differs, and document the real paths.
6. Confirm target libraries needed by the port are present, especially SDL2 and the Mali / OpenGL ES libraries.

Done when `nix build .#eversdk` succeeds, the output hash is real, and the armhf compiler runs with `--version`.

## Step 4. Finish the desktop platform layer

The desktop build is the place to reach the title screen before cross-compiling.

1. Review `Makefile.evercade` and make sure `TARGET_EVERCADE=1` selects the Evercade sources instead of the Dreamcast PowerVR, KallistiOS audio, and VMU save paths.
2. Check that Dreamcast-only headers are not required on Linux. `src/pc/evercade/include/sh4zam.h` is the portable replacement; confirm every include of the SH4 math header resolves to it for this target.
3. Check the renderer path: the Fast3D interpreter should submit to the OpenGL backend, and the SDL2 window manager should create an OpenGL ES 2 context on desktop first if that is what the VS-R will use. If desktop uses desktop OpenGL, record that difference and plan the OpenGL ES path for the device.
4. Check audio: `audio_sdl.c` should play the software-mixed output. It does not need to work before the title screen appears, but it must not prevent linking.
5. Check saves: file-based EEPROM saves, `sm64_save_file.bin` or `$SM64_SAVE_PATH`.
6. Compile every platform source file on desktop Linux. Fix compile errors before trying to link the game.

Done when the platform objects compile on desktop Linux and the Makefile selects them.

## Step 5. Link and run the title screen on desktop

This step needs the user's ROM.

1. If no ROM is present, stop this step. Do not download one. Continue with steps that do not need assets, and report that the title screen cannot be verified.
2. If the user has supplied a ROM, place the US ROM at `vendor/sm64-dc/baserom.us.z64`. Verify it is the USA release, big-endian `.z64`, SHA-1 `9bef1128717f958171a4afac3ed78ee2bb4e86ce`. If the hash differs, stop and report the mismatch.
3. Build:

   ```sh
   nix develop
   make -C vendor/sm64-dc TARGET_EVERCADE=1 -j$(nproc)
   ```

4. Fix link errors. Asset extraction failures usually mean the ROM is missing, the wrong byte order, or a missing host tool such as `hexdump`.
5. Run `./vendor/sm64-dc/build/us_evercade/sm64.us.f3dex2e`.
6. Verify the title screen or file-select screen actually appears. A successful link is not enough. Save a screenshot or a clear log of the reached screen.
7. Confirm the process stays up, and that keyboard input can move through the file-select screen if it is shown.

Done when the desktop build shows the title screen or file-select screen.

## Step 6. VS-R d-pad controls

The stock VS-R pad has a d-pad, A/B/X/Y, L1/R1, L2/R2, and Start/Select, and no analog stick.

Default mapping:

| VS-R | Game |
| --- | --- |
| D-pad | Move, full running speed |
| Hold R2 | Walk, by sending a smaller stick value |
| A | A, jump |
| B | B, attack or dive |
| L2 | Z, crouch or ground pound |
| X | C-left |
| Y | C-up |
| L1 | C-down |
| R1 | C-right |
| Start | Start, pause |

1. Check `vendor/sm64-dc/src/pc/evercade/controller/controller_sdl.c` against this table.
2. Make the mapping editable if it is still hard-coded, because camera control on a d-pad is likely to need adjustment.
3. On desktop, keep a keyboard mapping for testing: arrows move, X is A, C is B, Space is Z, I/K/J/L are the C buttons, Enter is Start, left Shift is walk.
4. Do not require an analog stick.

Done when the controller code implements this mapping, or a documented revision of it.

## Step 7. Cross-compile for the VS-R

1. Build the SDK: `nix build .#eversdk`.
2. Cross-compile:

   ```sh
   make -C vendor/sm64-dc TARGET_EVERCADE=1 EVERCADE=1 EVERSDK=$PWD/result -j$(nproc)
   ```

3. Confirm the binary is 32-bit ARM, for example with `file` on the output. It must not be an x86-64 binary.
4. Link against the EverSDK SDL2 and OpenGL ES libraries, not the host desktop libraries.
5. If the renderer used desktop OpenGL on the host, switch the device build to OpenGL ES 2. EverSDK's Mali package is an Utgard driver exposed as OpenGL ES.
6. Render at 320x240 or 640x480 and scale to the 1080p output. Do not render the game at 1080p. Keep the original 30 frames per second and leave enhancements off.

Done when an `armhf` binary is produced and its linked libraries are the EverSDK ones.

## Step 8. Run on the VS-R

Only do this when the user has the device and EverSD homebrew available.

1. EverSD support for the VS-R was added in November 2026. The VS family debug shell is described by EverSDK as SSH, rather than the ADB path used by the original handheld. Confirm the VS-R path before relying on it.
2. Copy the binary and the user's ROM or extracted assets to the SD card. Do not put those assets in git.
3. Start the game and check the title screen.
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
