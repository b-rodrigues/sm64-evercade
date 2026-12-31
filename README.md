# sm64-evercade

Native Super Mario 64 port for the Evercade VS-R.

The plan is to start from the Super Mario 64 decompilation port, using the Dreamcast port [sm64-dc](https://github.com/jnmartin84/sm64-dc) as the platform-layer reference, and to build for 32-bit ARM with [EverSDK](https://github.com/JohnnyonFlame/EverSDK). The VS-R controllers in use here have a d-pad and no analog stick.

This repository does not contain a ROM or any assets extracted from one. Build the game from your own Super Mario 64 (USA) ROM, and keep that ROM and the extracted assets out of git.

## Development shell

```sh
nix develop
```

The shell provides the host tools EverSDK needs to build its `armhf` toolchain, plus Python for asset extraction. The pinned EverSDK and sm64-dc sources are available at `$EVERSDK_SRC` and `$SM64_DC_SRC`.

EverSDK builds crosstool-ng and its target libraries itself, so the first SDK build downloads those sources and takes a while.
