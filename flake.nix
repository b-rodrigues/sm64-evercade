{
  description = "Development environment for a native Super Mario 64 port on Evercade VS-R";

  inputs = {
    # nixos-22.11 matches the host environment EverSDK targets (Ubuntu 22.04):
    # GCC 11, GNU make 4.3, glibc 2.35. Newer releases break the old
    # crosstool-ng/glibc builds (C23 default in GCC 15+, make 4.4 hangs glibc 2.26).
    # Pinned to the last nixos-22.11 commit so the exact host toolchain is
    # reproducible (a branch ref would drift to newer commits over time).
    nixpkgs.url = "github:NixOS/nixpkgs/ea4c80b39be4c09702b0cb3b42eab59e2ba4f24b";
    # nixos-22.11's cacert (NSS 3.90) is too old to verify some current download
    # hosts, so take only the CA bundle from a newer pinned nixpkgs.
    nixpkgs-cacert.url = "github:NixOS/nixpkgs/0a961f2ba865a8881a7689536f72d7a37a9b0c9b";
    eversdk = {
      url = "github:JohnnyonFlame/EverSDK";
      flake = false;
    };
    sm64-dc = {
      url = "github:jnmartin84/sm64-dc/ootpvr";
      flake = false;
    };
  };

  outputs = { self, nixpkgs, nixpkgs-cacert, eversdk, sm64-dc }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system:
        f nixpkgs.legacyPackages.${system} nixpkgs-cacert.legacyPackages.${system});
    in
    {
      packages = forAllSystems (pkgs: cacertPkgs: {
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
            which python3 perl rsync openssl go cacertPkgs.cacert
          ];

          outputHashMode = "recursive";
          outputHashAlgo = "sha256";
          outputHash = "sha256-MreUW3k16NDweHvE6WfTV9TgMAvNHBpaMT4j0UhWs7g=";

          # EverSDK has its own shell-script build, not a configure/meson project.
          dontConfigure = true;
          # The output is an armhf sysroot; the host fixup phase (patchelf/strip)
          # cannot handle cross-architecture binaries and rejects /build rpaths.
          dontFixup = true;
          # GCC 11's libcpp is not warning-clean under -Werror=format-security.
          hardeningDisable = [ "format" ];

          buildPhase = ''
            runHook preBuild
            # crosstool-ng refuses to run when CC is set, and the Nix gcc wrapper sets it.
            unset CC CXX LD
            # Nix adds -rpath $out/lib to NIX_LDFLAGS and an output-derived
            # -frandom-seed to NIX_CFLAGS_COMPILE. Host tools built during the
            # toolchain stage would embed them, making the output depend on its
            # own store path (and thus its fixed-output hash).
            export NIX_LDFLAGS="$(printf '%s' "$NIX_LDFLAGS" | sed -e "s|-rpath $out/lib64||g" -e "s|-rpath $out/lib||g" -e "s|-rpath $out||g")"
            export NIX_CFLAGS_COMPILE="$(printf '%s' "$NIX_CFLAGS_COMPILE" | sed -e "s|-frandom-seed=[^ ]*|-frandom-seed=eversdk|g")"
            # Keep the build reproducible for the fixed-output hash.
            export SOURCE_DATE_EPOCH=1
            export TZ=UTC
            export LC_ALL=C
            export PYTHONHASHSEED=0
            export PYTHONDONTWRITEBYTECODE=1
            # The Nix compiler wrapper's hardening flags (-Werror=format-security)
            # break the host build of GCC 11's libcpp, which is not warning-clean.
            export NIX_HARDENING_ENABLE=""
            export NIX_HARDENING_ENABLE_x86_64_unknown_linux_gnu=""
            export HOME="$TMPDIR"
            # The EverSDK scripts install into $TOOLCHAIN (build-sdk.sh sets this).
            export TOOLCHAIN="$PWD/toolchain"
            # The sandbox has no system trust store; point every downloader at cacert.
            export SSL_CERT_FILE="${cacertPkgs.cacert}/etc/ssl/certs/ca-bundle.crt"
            export NIX_SSL_CERT_FILE="$SSL_CERT_FILE"
            export CURL_CA_BUNDLE="$SSL_CERT_FILE"
            export GIT_SSL_CAINFO="$SSL_CERT_FILE"
            printf 'ca_certificate = %s\n' "$SSL_CERT_FILE" > "$TMPDIR/wgetrc"
            export WGETRC="$TMPDIR/wgetrc"
            # The scripts hard-code /bin/bash, which does not exist in the sandbox.
            patchShebangs --build .
            # Nix's glibc has no static libc.a, so build cross-gdb dynamically.
            sed -i 's/^CT_GDB_CROSS_STATIC=y/# CT_GDB_CROSS_STATIC is not set/' templates/crosstool-config
            # CMake 3.22 (Ubuntu 22.04) tolerated an unnormalised CMAKE_SYSROOT;
            # CMake 3.24 does not. Normalise it and also set CMAKE_FIND_ROOT_PATH,
            # which CMake 3.24 requires for find_* with root modes set to ONLY.
            cat > fix-armhf-cmake.py <<'PY'
p = "templates/armhf.cmake"
s = open(p).read()
old = "SET(CMAKE_SYSROOT      ''${GCC_DIR}/../arm-linux-gnueabihf/sysroot)"
new = 'get_filename_component(CMAKE_SYSROOT "''${GCC_DIR}/../arm-linux-gnueabihf/sysroot" ABSOLUTE)'
assert old in s, "armhf.cmake CMAKE_SYSROOT line not found"
s = s.replace(old, new)
s += chr(10) + "SET(CMAKE_FIND_ROOT_PATH ''${CMAKE_SYSROOT})" + chr(10)
open(p, "w").write(s)
PY
            python3 fix-armhf-cmake.py
            # (Host pkg-config metadata is kept out of target builds by wrapping
            # the toolchain's arm-linux-gnueabihf-pkg-config after the toolchain step.)
            # Tarballs downloaded during the build contain scripts with
            # /usr/bin/env and /bin/bash shebangs, which the sandbox lacks.
            # Wrap tar so every extraction gets its shebangs rewritten.
            mkdir -p "$TMPDIR/bin"
            cat > "$TMPDIR/bin/fix-shebangs.py" <<'PY'
import os, shutil, sys
root = sys.argv[1]
for dirpath, dirnames, filenames in os.walk(root):
    dirnames[:] = [d for d in dirnames if d != '.git']
    for fn in filenames:
        p = os.path.join(dirpath, fn)
        if os.path.islink(p):
            continue
        try:
            with open(p, 'rb') as f:
                first = f.readline(512)
                data = f.read()
            if not first.startswith(b'#!'):
                continue
            line = first.decode('utf-8', 'replace').rstrip()
            parts = line[2:].strip().split()
            if not parts:
                continue
            interp = parts[0]
            rest = parts[1:]
            if interp == '/usr/bin/env' and rest:
                prog = shutil.which(rest[0])
                if not prog:
                    continue
                newline = '#!' + prog + ((' ' + ' '.join(rest[1:])) if rest[1:] else "")
            elif not os.path.exists(interp):
                prog = shutil.which(os.path.basename(interp))
                if not prog:
                    continue
                newline = '#!' + prog + ((' ' + ' '.join(rest)) if rest else "")
            else:
                continue
            mode = os.stat(p).st_mode
            with open(p, 'wb') as f:
                f.write((newline + chr(10)).encode() + data)
            os.chmod(p, mode)
        except Exception:
            pass
PY
            cat > "$TMPDIR/bin/tar" <<'SH'
#!/bin/sh
${pkgs.gnutar}/bin/tar "$@"
st=$?
if [ $st -eq 0 ] && [ -d pkg ]; then
  python3 "$(dirname "$0")/fix-shebangs.py" pkg >/dev/null 2>&1 || true
fi
exit $st
SH
            chmod +x "$TMPDIR/bin/tar"
            export PATH="$TMPDIR/bin:$PATH"
            # Linux 4.4's kbuild calls /bin/pwd, which the sandbox does not have.
            # Hook crosstool-ng's kernel extract step to rewrite it to `pwd`.
            cat > fix-linux-pwd.py <<'PY'
import sys
p = sys.argv[1]
out = []
for line in open(p).read().splitlines():
    out.append(line)
    if "relocs)$/:/" in line and "sed -i -r" in line:
        out.append("    sed -i 's:/bin/pwd:pwd:g' Makefile scripts/gdb/linux/Makefile")
open(p, "w").write(chr(10).join(out) + chr(10))
PY
            python3 - <<'PY'
p = "toolchain-scripts/crosstool-ng.sh"
out = []
for line in open(p).read().splitlines():
    out.append(line)
    if line.startswith("tar xf dl/crosstool-ng-1.26.0.tar.xz -C pkg/"):
        out.append("python3 fix-linux-pwd.py pkg/crosstool-ng-1.26.0/scripts/build/kernel/linux.sh")
open(p, "w").write(chr(10).join(out) + chr(10))
PY
            bash -e ./build-toolchain.sh
            # The host PKG_CONFIG_PATH from Nix's setup hook must not leak into
            # armhf target builds; the host wayland build still needs it.
            mv "$TOOLCHAIN/bin/arm-linux-gnueabihf-pkg-config" "$TOOLCHAIN/bin/arm-linux-gnueabihf-pkg-config-real"
            cat > "$TOOLCHAIN/bin/arm-linux-gnueabihf-pkg-config" <<'SH'
#!/bin/sh
unset PKG_CONFIG_PATH PKG_CONFIG_LIBDIR
exec "$(dirname "$0")/arm-linux-gnueabihf-pkg-config-real" "$@"
SH
            chmod +x "$TOOLCHAIN/bin/arm-linux-gnueabihf-pkg-config"
            bash -e ./build-libs.sh
            # Some static archives record member timestamps; normalise them.
            python3 - <<'PY'
import os
MAGIC = b"!<arch>" + bytes([10])
for dp, dn, fn in os.walk("toolchain"):
    for f in fn:
        if not f.endswith(".a"):
            continue
        p = os.path.join(dp, f)
        try:
            with open(p, "r+b") as fh:
                data = fh.read()
                if not data.startswith(MAGIC):
                    continue
                pos = 8
                while pos + 60 <= len(data):
                    hdr = data[pos:pos+60]
                    if hdr[58:60] != b"`" + bytes([10]):
                        break
                    size = int(hdr[48:58].decode("ascii").strip() or "0")
                    zero12 = b"0" + b" " * 11
                    zero6 = b"0" + b" " * 5
                    if hdr[16:28] != zero12 or hdr[28:34] != zero6 or hdr[34:40] != zero6:
                        fh.seek(pos + 16)
                        fh.write(zero12 + zero6 + zero6)
                    pos += 60 + size
                    if pos % 2:
                        pos += 1
        except Exception:
            pass
PY
            runHook postBuild
          '';

          installPhase = ''
            runHook preInstall
            mkdir -p $out
            cp -r toolchain $out/toolchain
            cp -r templates $out/templates
            # Build log contains timings and build-path noise; not part of the SDK.
            rm -f $out/toolchain/build.log.bz2
            runHook postInstall
          '';
        };
      });

      devShells = forAllSystems (pkgs: cacertPkgs: {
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
