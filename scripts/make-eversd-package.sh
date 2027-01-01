#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
EVERSDK="${EVERSDK:-${ROOT_DIR}/result}"
SM64_DIR="${ROOT_DIR}/vendor/sm64ex"
BIN_SRC="${SM64_DIR}/build/us_evercade_armhf/sm64.us.f3dex2e"
SDL_SRC="${EVERSDK}/toolchain/arm-linux-gnueabihf/sysroot/usr/lib/libSDL2-2.0.so.0.2800.1"
STRIP="${EVERSDK}/toolchain/bin/arm-linux-gnueabihf-strip"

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
    "romCore": "UNKNOWN",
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
cp "${SDL_SRC}" "${OUT_DIR}/special/sm64/libSDL2-2.0.so.0"
chmod 755 "${OUT_DIR}/special/sm64/sm64.us.f3dex2e" "${OUT_DIR}/special/sm64/libSDL2-2.0.so.0"

if [ -x "${STRIP}" ]; then
    "${STRIP}" "${OUT_DIR}/special/sm64/sm64.us.f3dex2e" "${OUT_DIR}/special/sm64/libSDL2-2.0.so.0"
fi
if command -v patchelf >/dev/null 2>&1; then
    patchelf --set-rpath '$ORIGIN' "${OUT_DIR}/special/sm64/sm64.us.f3dex2e"
fi

# Launcher script executed by EverSD for romFileName "sm64"
cat > "${OUT_DIR}/special/sm64.sh" <<'SH'
#!/bin/bash
SDCARD="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="${SDCARD}/special/sm64"
RUN_DIR="/tmp/sm64"

mkdir -p "${RUN_DIR}"
cp -f "${APP_DIR}/sm64.us.f3dex2e" "${RUN_DIR}/sm64.us.f3dex2e"
cp -f "${APP_DIR}/libSDL2-2.0.so.0" "${RUN_DIR}/libSDL2-2.0.so.0"
chmod +x "${RUN_DIR}/sm64.us.f3dex2e"

cd "${APP_DIR}"
export LD_LIBRARY_PATH="${RUN_DIR}${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
"${RUN_DIR}/sm64.us.f3dex2e" --savepath "${APP_DIR}" > "${APP_DIR}/sm64.log" 2>&1
rc=$?
rm -rf "${RUN_DIR}"
exit $rc
SH
chmod +x "${OUT_DIR}/special/sm64.sh"

# Generate EverSD artwork PNGs (sizes per EverSDK gen_images.sh)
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
if src_ppm and os.path.isfile(src_ppm):
    data = open(src_ppm, "rb").read()
    if data.startswith(b"P6\n"):
        p1 = data.index(b"\n") + 1
        p2 = data.index(b"\n", p1) + 1
        p3 = data.index(b"\n", p2) + 1
        src_w, src_h = map(int, data[p1:p2].split())
        src_rgb = data[p3:]

def make_resized(w, h):
    if src_rgb is None:
        # Clean blue/red Evercade-friendly placeholder if no PPM screenshot provided
        rows = []
        for y in range(h):
            color = bytes((180, 24, 24)) if y < h // 5 else bytes((24, 44, 110))
            rows.append(color * w)
        return rows
    # Center-crop/aspect-scale nearest neighbor from PPM screenshot
    rows = []
    for y in range(h):
        sy = min(src_h - 1, (y * src_h) // h)
        srow = sy * src_w * 3
        row = bytearray(w * 3)
        for x in range(w):
            sx = min(src_w - 1, (x * src_w) // w)
            off = srow + sx * 3
            row[x*3:x*3+3] = src_rgb[off:off+3]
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

tar -C "${OUT_DIR}" -czf "${TAR_PATH}" .
echo "Created EverSD launch directory: ${OUT_DIR}"
echo "Created EverSD tarball:          ${TAR_PATH}"
ls -lh "${TAR_PATH}" "${OUT_DIR}/game" "${OUT_DIR}/special" "${OUT_DIR}/special/sm64"
