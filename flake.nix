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
    sm64ex = {
      url = "github:sm64pc/sm64ex/nightly";
      flake = false;
    };
  };

  outputs = { self, nixpkgs, nixpkgs-cacert, eversdk, sm64ex }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system:
        f nixpkgs.legacyPackages.${system} nixpkgs-cacert.legacyPackages.${system});
    in
    {
      packages = forAllSystems (pkgs: cacertPkgs:
        let
          hardeningVar = "NIX_HARDENING_ENABLE_${builtins.replaceStrings [ "-" "." ] [ "_" "_" ] pkgs.stdenv.hostPlatform.config}";
          eversdk-tarballs = pkgs.stdenv.mkDerivation {
            pname = "eversdk-tarballs";
            version = eversdk.shortRev;
            src = eversdk;

            nativeBuildInputs = with pkgs; [
              gcc gnumake autoconf automake libtool bison flex gawk gettext
              help2man ncurses texinfo unzip wget bzip2 xz gnutar gzip patch
              file which python3 perl cacertPkgs.cacert
            ];

            outputHashMode = "recursive";
            outputHashAlgo = "sha256";
            outputHash = "sha256-U2BEbtNY6OJKT0U7P672Ee2XvyS+MESr7D/NNw2UJ1w=";

            dontConfigure = true;
            dontFixup = true;
            hardeningDisable = [ "format" ];

            buildPhase = ''
              runHook preBuild
              unset CC CXX LD
              export SOURCE_DATE_EPOCH=1
              export TZ=UTC
              export LC_ALL=C
              export NIX_HARDENING_ENABLE=""
              export ${hardeningVar}=""
              export HOME="$TMPDIR"
              export SSL_CERT_FILE="${cacertPkgs.cacert}/etc/ssl/certs/ca-bundle.crt"
              export NIX_SSL_CERT_FILE="$SSL_CERT_FILE"
              export CURL_CA_BUNDLE="$SSL_CERT_FILE"
              printf 'ca_certificate = %s\n' "$SSL_CERT_FILE" > "$TMPDIR/wgetrc"
              export WGETRC="$TMPDIR/wgetrc"

              patchShebangs --build .
              mkdir -p dl pkg "$HOME/src"

              python3 - <<'PY'
import glob, re, subprocess
seen = set()
for script in sorted(glob.glob("toolchain-scripts/*.sh") + glob.glob("lib-scripts/*.sh")):
    text = open(script).read()
    for m in re.finditer(r'\./wget-helper\.sh\s+"([^"]+)"\s+"([^"]+)"', text):
        fn, url = m.group(1), m.group(2)
        if fn not in seen:
            seen.add(fn)
            subprocess.check_call(["./wget-helper.sh", fn, url])
PY

              tar xf dl/crosstool-ng-1.26.0.tar.xz -C pkg/
              sed -E "s:CT_PREFIX_DIR=\"(.*)\":CT_PREFIX_DIR=\"$TMPDIR/unused-prefix\":" templates/crosstool-config > pkg/crosstool-ng-1.26.0/.config
              (
                cd pkg/crosstool-ng-1.26.0
                ./configure --enable-local
                make -j"''${NIX_BUILD_CORES:-1}"
                ./ct-ng source
              )
              runHook postBuild
            '';

            installPhase = ''
              runHook preInstall
              mkdir -p $out/dl $out/ct-ng-src
              cp dl/* $out/dl/
              cp "$HOME/src"/* $out/ct-ng-src/
              runHook postInstall
            '';
          };
        in
        {
          inherit eversdk-tarballs;

          # Builds the EverSDK armhf cross toolchain and target libraries offline
          # using the pre-fetched tarballs from eversdk-tarballs. Building in a
          # normal (non-FOD) derivation allows host tools to reference Nix store
          # libraries (glibc, libstdc++, expat, python3, etc.) and sets the real
          # $out/toolchain prefix directly.
          eversdk = pkgs.stdenv.mkDerivation {
            pname = "eversdk";
            version = eversdk.shortRev;
            src = eversdk;

            nativeBuildInputs = with pkgs; [
              git gcc gnumake autoconf automake libtool ninja meson cmake bison flex
              gawk gettext help2man ncurses texinfo unzip zip libffi expat patchelf
              gperf intltool pkg-config wget curl bzip2 xz gnutar gzip patch file
              which python3 perl rsync openssl go
            ];

            # EverSDK has its own shell-script build, not a configure/meson project.
            dontConfigure = true;
            # The output is an armhf sysroot; the host fixup phase (patchelf/strip)
            # cannot handle cross-architecture binaries.
            dontFixup = true;
            # GCC 11's libcpp is not warning-clean under -Werror=format-security.
            hardeningDisable = [ "format" ];

            buildPhase = ''
              runHook preBuild
              # crosstool-ng refuses to run when CC is set, and the Nix gcc wrapper sets it.
              unset CC CXX LD
              export NIX_LDFLAGS="$(printf '%s' "$NIX_LDFLAGS" | sed -e "s|-rpath $out/lib64||g" -e "s|-rpath $out/lib||g" -e "s|-rpath $out||g")"
              export NIX_CFLAGS_COMPILE="$(printf '%s' "$NIX_CFLAGS_COMPILE" | sed -e "s|-frandom-seed=[^ ]*|-frandom-seed=eversdk|g")"
              export SOURCE_DATE_EPOCH=1
              export TZ=UTC
              export LC_ALL=C
              export PYTHONHASHSEED=0
              export PYTHONDONTWRITEBYTECODE=1
              # The Nix compiler wrapper's hardening flags (-Werror=format-security)
              # break the host build of GCC 11's libcpp, which is not warning-clean.
              export NIX_HARDENING_ENABLE=""
              export ${hardeningVar}=""
              export HOME="$TMPDIR"
              # Install directly into $out/toolchain so prefix paths and symlinks
              # resolve to the final Nix store path.
              export TOOLCHAIN="$out/toolchain"
              mkdir -p "$TOOLCHAIN" dl "$HOME/src"
              cp ${eversdk-tarballs}/dl/* dl/
              cp ${eversdk-tarballs}/ct-ng-src/* "$HOME/src/"
              chmod u+w dl/* "$HOME/src"/*

              # The scripts hard-code /bin/bash, which does not exist in the sandbox.
              patchShebangs --build .
              # Nix's glibc has no static libc.a, so build cross-gdb dynamically,
              # and force crosstool-ng to use only the pre-fetched tarballs offline.
              sed -i 's/^CT_GDB_CROSS_STATIC=y/# CT_GDB_CROSS_STATIC is not set/' templates/crosstool-config
              sed -i 's/^# CT_FORBID_DOWNLOAD is not set/CT_FORBID_DOWNLOAD=y/' templates/crosstool-config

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

              # Tarballs extracted during the build contain scripts with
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
                if f.read(2) != b'#!':
                    continue
                first = b'#!' + f.readline(4096)
                if not first.endswith(bytes([10])):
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
                data = f.read()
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

              # Disable libzip HTML docs so parallel make does not race.
              python3 - <<'PY'
p = "lib-scripts/libzip.sh"
s = open(p).read()
old = "-DENABLE_COMMONCRYPTO=OFF"
assert s.count(old) == 2, f"expected 2 occurrences in {p}"
open(p, "w").write(s.replace(old, old + " -DBUILD_DOC=OFF"))
PY
              bash -e ./build-libs.sh
              runHook postBuild
            '';

            installPhase = ''
              runHook preInstall
              cp -r templates $out/templates
              rm -f $out/toolchain/build.log.bz2
              chmod -R go-w $out
              runHook postInstall
            '';
          };
        });

      apps = forAllSystems (pkgs: cacertPkgs:
        let
          eversdkPkg = self.packages.${pkgs.stdenv.hostPlatform.system}.eversdk;
          packageApp = cacertPkgs.writeShellApplication {
            name = "sm64-evercade-package";
            runtimeInputs = with cacertPkgs; [
              gcc
              gnumake
              python3
              unixtools.hexdump
              patchelf
              gnutar
              gnugrep
              gzip
              coreutils
              bash
            ];
            text = ''
              if [ ! -f "flake.nix" ] || [ ! -d "vendor/sm64ex" ]; then
                echo "Run this command from the sm64-evercade repository root." >&2
                exit 1
              fi

              if [ ! -f "vendor/sm64ex/baserom.us.z64" ]; then
                if [ -f "rom/Super Mario 64 (USA).z64" ]; then
                  cp "rom/Super Mario 64 (USA).z64" "vendor/sm64ex/baserom.us.z64"
                else
                  echo "Missing ROM: place your USA ROM at rom/Super Mario 64 (USA).z64 or vendor/sm64ex/baserom.us.z64" >&2
                  exit 1
                fi
              fi

              expected_sha1="9bef1128717f958171a4afac3ed78ee2bb4e86ce"
              actual_sha1="$(sha1sum "vendor/sm64ex/baserom.us.z64" | cut -d' ' -f1)"
              if [ "$actual_sha1" != "$expected_sha1" ]; then
                echo "ROM SHA-1 mismatch for vendor/sm64ex/baserom.us.z64:" >&2
                echo "  expected: $expected_sha1 (USA big-endian .z64)" >&2
                echo "  got:      $actual_sha1" >&2
                exit 1
              fi

              EVERSDK="''${EVERSDK:-${eversdkPkg}}"
              export EVERSDK

              make -C vendor/sm64ex TARGET_EVERCADE=1 EVERCADE=1 EVERSDK="$EVERSDK" -j"$(nproc)"
              exec ./scripts/make-eversd-package.sh "$@"
            '';
          };
        in
        {
          default = {
            type = "app";
            program = "${packageApp}/bin/sm64-evercade-package";
          };
          package = {
            type = "app";
            program = "${packageApp}/bin/sm64-evercade-package";
          };
        });

      devShells = forAllSystems (pkgs: cacertPkgs: {
        # Use the newer nixpkgs-cacert package set for the dev shell so desktop
        # SDL2 + libglvnd match the host NixOS glibc/EGL drivers. (eversdk
        # itself still builds with nixos-22.11 inside its own derivation.)
        default = cacertPkgs.mkShell {
          packages = with cacertPkgs; [
            git
            gcc
            gnumake
            cmake
            pkg-config
            python3
            patchelf
            file
            which
            gdb
            openssh
            unixtools.hexdump

            # Desktop build of the port (SDL2 + OpenGL ES 2).
            SDL2
            libglvnd
          ];

          # Point at the pinned sources and built EverSDK (if present).
          EVERSDK_SRC = "${eversdk}";
          SM64EX_SRC = "${sm64ex}";

          shellHook = ''
            if [ -d /run/opengl-driver/lib ]; then
              export LD_LIBRARY_PATH="/run/opengl-driver/lib''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
            fi
            if [ -d /run/opengl-driver/share/glvnd/egl_vendor.d ] && [ -z "''${__EGL_VENDOR_LIBRARY_DIRS:-}" ]; then
              export __EGL_VENDOR_LIBRARY_DIRS="/run/opengl-driver/share/glvnd/egl_vendor.d"
            fi
            echo "sm64-evercade dev shell"
            echo "EverSDK source: $EVERSDK_SRC"
            echo "sm64ex source: $SM64EX_SRC"
            echo "Target: Evercade VS-R, 32-bit ARM (armhf), d-pad controllers."
          '';
        };
      });
    };
}
