{
  description = "Development environment for a native Super Mario 64 port on Evercade VS-R";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    eversdk = {
      url = "github:JohnnyonFlame/EverSDK";
      flake = false;
    };
    sm64-dc = {
      url = "github:jnmartin84/sm64-dc/ootpvr";
      flake = false;
    };
  };

  outputs = { self, nixpkgs, eversdk, sm64-dc }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          packages = with pkgs; [
            # Host tools used by EverSDK to build its armhf toolchain and libraries.
            git
            gcc
            gnumake
            autoconf
            automake
            libtool
            ninja
            meson
            cmake
            bison
            flex
            gawk
            gettext
            help2man
            ncurses
            texinfo
            unzip
            zip
            libffi
            expat
            patchelf
            gperf
            intltool
            pkg-config
            wget
            curl
            bzip2
            xz
            gnutar
            gzip
            patch
            file
            which
            python3
            perl
            rsync
            openssl

            # Useful while bringing the port up and talking to the VS-R.
            gdb
            openssh
          ];

          # EverSDK is not packaged by nixpkgs. These point at the pinned sources
          # so the SDK and the Dreamcast port can be built or inspected from the shell.
          EVERSDK_SRC = "${eversdk}";
          SM64_DC_SRC = "${sm64-dc}";

          shellHook = ''
            echo "sm64-evercade dev shell"
            echo "EverSDK source: $EVERSDK_SRC"
            echo "sm64-dc source: $SM64_DC_SRC"
            echo "Target: Evercade VS-R, 32-bit ARM (armhf), d-pad controllers."
          '';
        };
      });
    };
}
