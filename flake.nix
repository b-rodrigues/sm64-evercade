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
      packages = forAllSystems (pkgs: {
        # Builds the EverSDK armhf cross toolchain and target libraries from the
        # pinned EverSDK source. EverSDK downloads crosstool-ng and the library
        # sources while it builds, so this derivation needs network access and is
        # a fixed-output derivation. The downloads are checked against the
        # SHA-256 list inside EverSDK's wget-helper.sh.
        eversdk = pkgs.stdenv.mkDerivation {
          pname = "eversdk";
          version = "31c85e0c";
          src = eversdk;

          nativeBuildInputs = with pkgs; [
            git gcc gnumake autoconf automake libtool ninja meson cmake bison flex
            gawk gettext help2man ncurses texinfo unzip zip libffi expat patchelf
            gperf intltool pkg-config wget curl bzip2 xz gnutar gzip patch file
            which python3 perl rsync openssl go
          ];

          outputHashMode = "recursive";
          outputHashAlgo = "sha256";
          # Placeholder until the first successful build records the real hash.
          outputHash = "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=";

          buildPhase = ''
            runHook preBuild
            # crosstool-ng refuses to run when CC is set, and the Nix gcc wrapper sets it.
            unset CC CXX LD
            export HOME="$TMPDIR"
            ./build-toolchain.sh
            ./build-libs.sh
            runHook postBuild
          '';

          installPhase = ''
            runHook preInstall
            mkdir -p $out
            cp -r toolchain $out/toolchain
            cp -r templates $out/templates
            runHook postInstall
          '';
        };
      });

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

            # EverSDK also builds gojq, and the game build needs hexdump.
            go
            unixtools.hexdump

            # Desktop build of the port (SDL2 + OpenGL ES 2).
            SDL2
            libglvnd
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
