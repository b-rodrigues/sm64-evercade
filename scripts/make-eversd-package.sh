#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
EVERSDK="${EVERSDK:-${ROOT_DIR}/result}"
SM64_DIR="${ROOT_DIR}/vendor/sm64ex"
BIN_SRC="${SM64_DIR}/build/us_evercade_armhf/sm64.us.f3dex2e"
SDL_SRC="${EVERSDK}/toolchain/arm-linux-gnueabihf/sysroot/usr/lib/libSDL2-2.0.so.0"
STRIP="${EVERSDK}/toolchain/bin/arm-linux-gnueabihf-strip"
READELF="${EVERSDK}/toolchain/bin/arm-linux-gnueabihf-readelf"

OUT_DIR="${ROOT_DIR}/build/eversd"
TAR_PATH="${ROOT_DIR}/build/sm64-evercade-eversd.tar.gz"
SCREENSHOT_SRC="${1:-}"

if [ ! -f "${BIN_SRC}" ]; then
    echo "Missing armhf binary: ${BIN_SRC}" >&2
    echo "Run: make -C vendor/sm64ex TARGET_EVERCADE=1 EVERCADE=1 EVERSDK=${EVERSDK} -j\$(nproc)" >&2
    exit 1
fi

if [ ! -f "${SDL_SRC}" ]; then
    echo "Missing EverSDK SDL2 library: ${SDL_SRC}" >&2
    echo "Run: nix build .#eversdk" >&2
    exit 1
fi

rm -rf "${OUT_DIR}"
mkdir -p "${OUT_DIR}/game" "${OUT_DIR}/special/sm64"

# EverSD NATIVE game placeholder + metadata
: > "${OUT_DIR}/game/sm64"
cat > "${OUT_DIR}/game/sm64.json" <<'JSON'
{
    "romFileName": "sm64",
    "romCore": "NULL",
    "romLaunchType": "NATIVE",
    "romTitle": "Super Mario 64",
    "romPlatform": "Evercade",
    "romGenre": "Platform",
    "romReleaseDate": "1996",
    "romPlayers": 1,
    "romDescription": "Native Super Mario 64 port (sm64ex) for Evercade VS-R.",
    "romMapping": {
        "a": "A (Jump)",
        "b": "C-Down",
        "x": "B (Attack)",
        "y": "C-Up",
        "dpad": "Move",
        "select": "Walk",
        "start": "Start",
        "l1": "C-Left",
        "l2": "Z",
        "r1": "C-Right",
        "r2": "R"
    }
}
JSON

# Copy and strip target binary + EverSDK SDL2 library
cp "${BIN_SRC}" "${OUT_DIR}/special/sm64/sm64.us.f3dex2e"
cp -L "${SDL_SRC}" "${OUT_DIR}/special/sm64/libSDL2-2.0.so.0"
chmod 755 "${OUT_DIR}/special/sm64/sm64.us.f3dex2e" "${OUT_DIR}/special/sm64/libSDL2-2.0.so.0"

if [ -x "${STRIP}" ]; then
    "${STRIP}" "${OUT_DIR}/special/sm64/sm64.us.f3dex2e" "${OUT_DIR}/special/sm64/libSDL2-2.0.so.0"
fi
if ! command -v patchelf >/dev/null 2>&1; then
    echo "Missing required host tool: patchelf (run inside 'nix develop' or via 'nix run .#package')" >&2
    exit 1
fi
patchelf --set-rpath '$ORIGIN' "${OUT_DIR}/special/sm64/sm64.us.f3dex2e"
if [ -x "${READELF}" ]; then
    echo "==> DT_NEEDED (sm64.us.f3dex2e) <=="
    "${READELF}" -d "${OUT_DIR}/special/sm64/sm64.us.f3dex2e" | grep '(NEEDED)' || true
    echo "==> DT_NEEDED (libSDL2-2.0.so.0) <=="
    "${READELF}" -d "${OUT_DIR}/special/sm64/libSDL2-2.0.so.0" | grep '(NEEDED)' || true
fi

# Launcher script executed by EverSD for romFileName "sm64"
cat > "${OUT_DIR}/special/sm64.sh" <<'SH'
#!/bin/bash
_sm64_script="${BASH_SOURCE[0]:-$0}"
_sm64_script_dir="$(cd "$(dirname "${_sm64_script}")" && pwd)"
_sm64_sdcard="${_sm64_script_dir%/special}"
if [ "${_sm64_sdcard}" = "${_sm64_script_dir}" ]; then
    _sm64_sdcard="$(cd "${_sm64_script_dir}/.." && pwd)"
fi
_sm64_app_dir="${_sm64_sdcard}/special/sm64"

_sm64_rc=0
(
    set +x
    APP_DIR="${_sm64_app_dir}"
    RUN_DIR="/tmp/sm64"

    if [ -f "${APP_DIR}/debug" ]; then
        LOG_FILE="${APP_DIR}/sm64.log"
        if [ -f "${LOG_FILE}" ]; then
            mv -f "${LOG_FILE}" "${APP_DIR}/sm64.prev.log" 2>/dev/null || true
        fi
        exec > "${LOG_FILE}" 2>&1
        echo "=== sm64-evercade launch $(date -u '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null || true) ==="
    else
        exec >/dev/null 2>&1
    fi

    cleanup() {
        rm -rf "${RUN_DIR}"
        sync
    }
    trap cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM

    mkdir -p "${RUN_DIR}"
    cp -f "${APP_DIR}/sm64.us.f3dex2e" "${RUN_DIR}/sm64.us.f3dex2e"
    cp -f "${APP_DIR}/libSDL2-2.0.so.0" "${RUN_DIR}/libSDL2-2.0.so.0"
    chmod +x "${RUN_DIR}/sm64.us.f3dex2e"

    if [ -f "${APP_DIR}/gamecontrollerdb.txt" ] && [ -z "${SDL_GAMECONTROLLERCONFIG_FILE:-}" ]; then
        export SDL_GAMECONTROLLERCONFIG_FILE="${APP_DIR}/gamecontrollerdb.txt"
    fi

    cd "${APP_DIR}" || exit 1
    unset LD_PRELOAD
    export LD_LIBRARY_PATH="${RUN_DIR}${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

    "${RUN_DIR}/sm64.us.f3dex2e" --savepath "${APP_DIR}"
) || _sm64_rc=$?

unset _sm64_script _sm64_script_dir _sm64_sdcard _sm64_app_dir
return "${_sm64_rc}" 2>/dev/null || exit "${_sm64_rc}"
SH
chmod +x "${OUT_DIR}/special/sm64.sh"

# Copy checked-in EverSD artwork PNGs when available, otherwise generate from PPM/placeholder
ARTWORK_DIR="${ROOT_DIR}/artwork"
if [ -z "${SCREENSHOT_SRC}" ] \
    && [ -f "${ARTWORK_DIR}/sm640_1080.png" ] \
    && [ -f "${ARTWORK_DIR}/sm640_hd.png" ] \
    && [ -f "${ARTWORK_DIR}/sm640.png" ] \
    && [ -f "${ARTWORK_DIR}/sm64_gamebanner.png" ]; then
    cp -f "${ARTWORK_DIR}/sm640_1080.png" \
          "${ARTWORK_DIR}/sm640_hd.png" \
          "${ARTWORK_DIR}/sm640.png" \
          "${ARTWORK_DIR}/sm64_gamebanner.png" \
          "${OUT_DIR}/game/"
else
python3 - "${OUT_DIR}/game" "${SCREENSHOT_SRC}" <<'PY'
import os, struct, sys, zlib

out_dir = sys.argv[1]
src_ppm = sys.argv[2]

def write_png(path, w, h, rgb_rows):
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xffffffff)
    raw = b"".join(b"\x00" + row for row in rgb_rows)
    ihdr = struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b""))

src_w = src_h = 0
src_rgb = None
if src_ppm:
    if not os.path.isfile(src_ppm):
        sys.exit(f"Screenshot file not found: {src_ppm}")
    with open(src_ppm, "rb") as f:
        tokens = []
        while len(tokens) < 4:
            line = f.readline()
            if not line:
                sys.exit(f"Truncated PPM header: {src_ppm}")
            line = line.split(b"#", 1)[0]
            tokens.extend(line.split())
        if tokens[0] != b"P6" or int(tokens[3]) != 255:
            sys.exit(f"Expected 8-bit binary PPM (P6, maxval 255): {src_ppm}")
        src_w, src_h = int(tokens[1]), int(tokens[2])
        src_rgb = f.read(src_w * src_h * 3)
        if len(src_rgb) < src_w * src_h * 3:
            sys.exit(f"Truncated PPM pixel data: {src_ppm}")

def make_resized(w, h):
    if src_rgb is None:
        # Clean blue/red Evercade-friendly placeholder if no PPM screenshot provided
        return [
            (bytes((180, 24, 24)) if y < h // 5 else bytes((24, 44, 110))) * w
            for y in range(h)
        ]
    # Aspect-preserving center-crop + nearest-neighbor resize from PPM screenshot
    if src_w * h >= w * src_h:
        crop_h, crop_w = src_h, max(1, (src_h * w) // h)
        x0, y0 = (src_w - crop_w) // 2, 0
    else:
        crop_w, crop_h = src_w, max(1, (src_w * h) // w)
        x0, y0 = 0, (src_h - crop_h) // 2
    rows = []
    for y in range(h):
        sy = min(src_h - 1, y0 + (y * crop_h) // h)
        srow = sy * src_w * 3
        row = bytearray(w * 3)
        for x in range(w):
            sx = min(src_w - 1, x0 + (x * crop_w) // w)
            off = srow + sx * 3
            row[x * 3 : x * 3 + 3] = src_rgb[off : off + 3]
        rows.append(bytes(row))
    return rows

targets = [
    ("sm640_1080.png", 474, 666),
    ("sm640_hd.png", 260, 358),
    ("sm640.png", 112, 157),
    ("sm64_gamebanner.png", 1920, 551),
]
for name, w, h in targets:
    write_png(os.path.join(out_dir, name), w, h, make_resized(w, h))
PY
fi

tar -C "${OUT_DIR}" --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner --mode='u+rwX,go+rX,go-w' -cf - . | gzip -n > "${TAR_PATH}"
echo "Created EverSD launch directory: ${OUT_DIR}"
echo "Created EverSD tarball:          ${TAR_PATH}"
ls -lh "${TAR_PATH}" "${OUT_DIR}/game" "${OUT_DIR}/special" "${OUT_DIR}/special/sm64"
