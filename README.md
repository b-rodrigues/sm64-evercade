# sm64-evercade

Native Super Mario 64 port for the Evercade VS-R.

The game code is [sm64ex](https://github.com/sm64pc/sm64ex) (branch `nightly`), vendored in `vendor/sm64ex`, which includes an SDL2 + OpenGL ES 2 (`USE_GLES`) backend, software SDL2 audio, file-based EEPROM saves, and remappable controls. The cross toolchain is [EverSDK](https://github.com/JohnnyonFlame/EverSDK).

This repository contains the `sm64ex` decompilation sources, not a ROM (`*.z64`/`*.n64`/`*.v64`) or raw extracted ROM output. Supply your own Super Mario 64 (USA) ROM at build time, and keep supplied ROMs, extracted assets, and compiled game binaries out of git.

## Status

- **Evercade VS-R (`TARGET_EVERCADE=1 EVERCADE=1`):** Verified running natively via EverSD on Mali-450 MP (OpenGL ES 2.0 over KMSDRM, 720x480), with SDL2 audio, controller input, and EEPROM saves (`special/sm64/sm64_save_file.bin`). The Home/Menu in-game overlay and bundled cover/banner artwork have been added and are pending a rebuild/test on hardware.
- **Desktop Linux (`TARGET_EVERCADE=1`):** Compiles, links, and renders with SDL2 + OpenGL ES 2.
- **EverSDK toolchain (`nix build .#eversdk`):** Builds the `armhf` cross toolchain and target libraries offline from `eversdk-tarballs`.

## Prerequisites

- Linux (`x86_64-linux` or `aarch64-linux`) with [Nix](https://nixos.org/) and flakes enabled (`nix --version`).
- Your own **Super Mario 64 (USA)** big-endian ROM (`.z64`):
  - Expected SHA-1: `9bef1128717f958171a4afac3ed78ee2bb4e86ce`

## Building for Evercade VS-R (EverSD package)

1. Clone this repository and place your ROM at **either**:
   - `rom/Super Mario 64 (USA).z64`, or
   - `vendor/sm64ex/baserom.us.z64`

   (If you place it in `rom/Super Mario 64 (USA).z64`, `nix run .#package` copies it into `vendor/sm64ex/baserom.us.z64` automatically. In both cases, it verifies the SHA-1 before building.)

2. Build and package from the repository root:

   ```sh
   nix run .#package
   ```

   The first run builds the pinned EverSDK `armhf` cross toolchain from source (via the fixed-output `eversdk-tarballs` derivation) and caches it in `/nix/store`, so subsequent builds are much faster.

   Outputs:
   - `build/eversd/` — ready-to-copy `game/` and `special/` directories (including the checked-in `artwork/` cover and banner PNGs)
   - `build/sm64-evercade-eversd.tar.gz` — tarball of `build/eversd/`

   To override the bundled cover/banner art with a custom 8-bit binary PPM screenshot, pass it to the packaging script:

   ```sh
   ./scripts/make-eversd-package.sh path/to/screenshot.ppm
   ```

### Manual step-by-step build

If you prefer to build each piece separately:

```sh
nix build .#eversdk
nix develop
make -C vendor/sm64ex TARGET_EVERCADE=1 EVERCADE=1 EVERSDK="$PWD/result" -j"$(nproc)"
./scripts/make-eversd-package.sh
```

The `nix develop` shell provides the desktop build tools (`gcc`, `gnumake`, `python3`, `hexdump`, `SDL2`, `libglvnd`) and cross-build helpers (`gdb`, `openssh`).

## Loading onto your EverSD card

> **Important:** Merge `game/` and `special/` directly into the **root** of your existing EverSD microSD card. Do **not** copy them inside a subfolder such as `eversd/`.

After copying, your EverSD card should contain:

```text
<EVERSD_ROOT>/
├── game/
│   ├── sm64                    # 0-byte EverSD native launcher pointer
│   ├── sm64.json               # Evercade menu metadata (romLaunchType: NATIVE, romCore: NULL)
│   ├── sm640.png               # Box art (small)
│   ├── sm640_hd.png            # Box art (HD)
│   ├── sm640_1080.png          # Box art (1080p)
│   └── sm64_gamebanner.png     # Banner art
└── special/
    ├── sm64.sh                 # EverSD launcher script (stages binary to /tmp/sm64)
    └── sm64/
        ├── sm64.us.f3dex2e     # Compiled armhf binary (with embedded assets)
        └── libSDL2-2.0.so.0    # EverSDK SDL2 library
```

### Copy from tarball (Linux/macOS)

Replace `/path/to/eversd` with the mount point of your EverSD microSD card:

```sh
tar --no-same-owner --no-same-permissions -xzf build/sm64-evercade-eversd.tar.gz -C /path/to/eversd
sync
```

### Copy from `build/eversd/` (Linux/macOS)

```sh
mkdir -p /path/to/eversd/game /path/to/eversd/special
cp -r build/eversd/game/. /path/to/eversd/game/
cp -r build/eversd/special/. /path/to/eversd/special/
sync
```

Safely unmount/eject the microSD card before removing it (for example, `udisksctl unmount -b /dev/sdX1` on Linux).

### Updating an existing install

Extracting or copying the new `game/` and `special/` files over your existing EverSD card preserves both your saves (`special/sm64/sm64_save_file.bin`) and your settings (`special/sm64/sm64config.txt`), as long as you do not delete `special/sm64/`.

### Launching on the Evercade VS-R

Insert the EverSD into the Evercade VS-R and select **Super Mario 64** from the EverSD game list.

### Troubleshooting / debug logging

Debug logging to `special/sm64/sm64.log` is **off by default**. To enable it, create an empty file named `debug` inside `special/sm64/` on the SD card:

```sh
touch /path/to/eversd/special/sm64/debug
```

Launch the game again; output is written to `special/sm64/sm64.log` (the previous log rotates to `special/sm64/sm64.prev.log`). Delete `special/sm64/debug` when done to turn logging back off.

## Building for Desktop Linux

Put your ROM at `vendor/sm64ex/baserom.us.z64`, then:

```sh
nix develop
make -C vendor/sm64ex TARGET_EVERCADE=1 -j"$(nproc)"
./vendor/sm64ex/build/us_evercade/sm64.us.f3dex2e
```

On desktop, saves go to `$HOME/.local/share/sm64ex/sm64_save_file.bin` by default, or to the directory passed with `--savepath <dir>` (e.g. `--savepath .` or `--savepath '!'`).

## Controls

### VS-R controls (d-pad pad, no stick)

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
| Home / Menu | Open in-game menu (Resume, Exit Game, Controls, Display, Sound) |
| Hold Select + Start (~1.5s) | Backup exit to Evercade menu |

If no SDL `GameController` mapping matches a connected pad on the VS-R, the raw-joystick fallback logs detected joysticks and inputs when debug logging is enabled (`special/sm64/debug`), and holding any two buttons for ~2s exits the game.

### Desktop keyboard controls

Arrows move, X = A, C = B, Space = Z, E = R, Q = L, I/K/J/L = C buttons, Enter = Start, left Shift = walk. Standard controls can be remapped in the in-game Options menu (`sm64config.txt`); `key_walk` is configured in `sm64config.txt`.

## Licensing

The original code, Nix build configuration, scripts, and documentation written for this repository (`flake.nix`, `scripts/`, `README.md`, and the Evercade-specific port modifications) are licensed under the **GNU General Public License v3.0 (GPL-3.0)** — see [LICENSE](LICENSE).

All other code, tools, and assets in or referenced by this repository are **not** authored by this repository's author and remain under their respective upstream licenses and terms:

- **`vendor/sm64ex`** (`sm64ex` decompilation and PC port, plus bundled tools under `vendor/sm64ex/tools/`): governed by the respective licenses and terms of `sm64ex` and its upstream contributors. In particular, the Fast3D renderer sources (`src/pc/gfx/` in `sm64ex`) allow redistribution in source form only, not as binaries—keep that in mind before distributing a built binary.
- **`EverSDK`** (pinned via `flake.nix` / `flake.lock`, providing the `armhf` toolchain and target libraries such as `libSDL2-2.0.so.0`): governed by EverSDK's upstream license (GPLv2) and the respective licenses of the toolchain and libraries it builds.
- **Game ROMs, extracted assets, and `artwork/`**: user-supplied Super Mario 64 ROMs (`*.z64`), extracted assets, and related game artwork remain the property of their respective copyright holders and are not covered by the GPL-3.0 license.
