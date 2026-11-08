#!/usr/bin/env bash
#=========================================#
#                                         #
#       ColorOS Kernel Build Kernel       #
#                                         #
#=========================================#
# Toolchain and build output live OUTSIDE the source tree:
#   toolchain dir : TOOLCHAIN_DIR (default: $HOME/toolchains)
#   build output  : OUT_DIR       (default: $HOME/build_out)
# Override: TOOLCHAIN_DIR=/x OUT_DIR=/y ./build_kernel.sh -b

set -e

# ---------- Colorful Output ----------
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
NC='\033[0m'
info() { echo -e "${GREEN}[INFO]${NC} $1"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
error() { echo -e "${RED}[ERROR]${NC} $1"; exit 1; }

# ---------- Paths ----------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$REPO_ROOT"

TOOLCHAIN_DIR="${TOOLCHAIN_DIR:-$HOME/toolchains}"
OUT_DIR="${OUT_DIR:-$HOME/build_out}"
CLANG_DIR="$TOOLCHAIN_DIR/clang"
GCC32_DIR="$TOOLCHAIN_DIR/gcc_32"
GCC64_DIR="$TOOLCHAIN_DIR/gcc_64"

# Safety: refuse wiping/creating dangerous paths via OUT_DIR
case "$OUT_DIR" in
    "/"|"$HOME"|"$HOME/"|"$REPO_ROOT"|"$REPO_ROOT/"|"$TOOLCHAIN_DIR"|"$TOOLCHAIN_DIR/")
        error "Unsafe OUT_DIR: $OUT_DIR"
        ;;
esac
mkdir -p "$TOOLCHAIN_DIR" "$OUT_DIR"

# ---------- Help ----------
usage() {
    cat << EOF
Usage: $0 [Option]

Option Descriptions (Choose one of the three; options cannot be used simultaneously):
  -g, --get      Get Toolchain (into $TOOLCHAIN_DIR)
  -b, --build    Build kernel (output in $OUT_DIR)
  -p, --package  Pack boot.img (make_boot.sh, magiskboot)
  -a, --all      All steps have been completed
  -i, --incremental Keep $OUT_DIR and only rebuild changed files (faster)
  -h, --help     Show this help message

Env overrides:
  TOOLCHAIN_DIR  (default: $HOME/toolchains)
  OUT_DIR        (default: $HOME/build_out)

Example:
  $0 --get
  $0 -b
  $0 --package
EOF
    exit 0
}

PARSED_ARGS=$(getopt -o gbphi --long get,build,package,all,help,incremental -n "$0" -- "$@")
if [ $? -ne 0 ]; then
    exit 1
fi

eval set -- "$PARSED_ARGS"

ACTION=""

while true; do
    case "$1" in
        -g|--get)      ACTION="get";     shift ;;
        -b|--build)    ACTION="build";   shift ;;
        -p|--package)  ACTION="package"; shift ;;
        -a|--all)      ACTION="all";     shift ;;
        -i|--incremental) INC=1;         shift ;;
        -h|--help)     usage ;;
        --)            shift; break ;;
        *)             error "Unknown Option: $1" ;;
    esac
done

if [ $# -gt 0 ]; then
    error "Unrecognized raw parameter detected: $1 (This script does not accept additional positional parameters.)"
fi

if [ -z "$ACTION" ]; then
    error "Exactly one operation must be specified: -g, -b, -p or -a"
fi

do_get() {
    info "=== Execution Mode: Get Toolchain ==="
    info "Toolchain directory: $TOOLCHAIN_DIR"

    missing=()
    for cmd in curl git ccache 7za pahole; do
        if ! command -v "$cmd" >/dev/null 2>&1; then
            missing+=("$cmd")
        fi
    done
    if [ ${#missing[@]} -ne 0 ]; then
        error "Error the package not installed: ${missing[*]}"
    fi
    info "All packages installed, Skip."

    if [ -f "$CLANG_DIR/bin/clang" ]; then
        info "Detect clang existed, Skip."
    else
        info "Downloading ZyC Clang 23.0.0git ..."
        TMP=$(mktemp -d "$TOOLCHAIN_DIR/.clang_tmp.XXXXXX")
        curl -C - --progress-bar -L "https://github.com/ZyCromerZ/Clang/releases/download/23.0.0git-20260130-release/Clang-23.0.0git-20260130.tar.gz" -o "$TMP/clang.tar.gz"
        mkdir "$TMP/raw"
        tar -C "$TMP/raw" -zxf "$TMP/clang.tar.gz"
        # Handle both tarball layouts: with or without a top-level directory
        if [ -f "$TMP/raw/bin/clang" ]; then
            mv "$TMP/raw" "$CLANG_DIR"
        else
            N=$(find "$TMP/raw" -mindepth 1 -maxdepth 1 -type d | wc -l)
            if [ "$N" -eq 1 ]; then
                INNER=$(find "$TMP/raw" -mindepth 1 -maxdepth 1 -type d | head -1)
                mv "$INNER" "$CLANG_DIR"
            else
                rm -rf "$TMP"
                error "Unknown clang tarball layout, please check manually."
            fi
        fi
        rm -rf "$TMP"
        info "Get clang successfully -> $CLANG_DIR"
    fi

    for spec in "gcc_32|arm32|bin/arm-linux-androideabi-ar|GCC 32" "gcc_64|aarch64|bin/aarch64-linux-android-ar|GCC 64"; do
        IFS='|' read -r SUBDIR BRANCH PROBE NAME <<< "$spec"
        DEST="$TOOLCHAIN_DIR/$SUBDIR"
        if [ -f "$DEST/$PROBE" ]; then
            info "Detect $NAME existed, Skip."
        else
            git clone -b "$BRANCH" https://github.com/JackA1ltman/Google-GCC-Android-4.9.git "$DEST" --depth 1
            info "Get $NAME successfully -> $DEST"
        fi
    done
}

do_build() {
    info "=== Execution Mode: Build Kernel ==="
    BUILD_DEVICE_NAME="oppo" # oneplus/fx2series/oppo

    if [ "$BUILD_DEVICE_NAME" == "oppo" ] || [ "$BUILD_DEVICE_NAME" == "fx2series" ]; then
        BUILD_DEVICE="oppo"
    else
        BUILD_DEVICE="oneplus"
    fi

    TOOLCHAIN_BIN="$CLANG_DIR/bin"
    export PATH="$TOOLCHAIN_BIN:$GCC64_DIR/bin:$GCC32_DIR/bin:$PATH"

    if [ ! -f "$TOOLCHAIN_BIN/clang" ] || [ ! -f "$TOOLCHAIN_BIN/aarch64-linux-gnu-ar" ]; then
        error "Build toolchain not found at $TOOLCHAIN_BIN. Run '$0 --get' first."
    fi

    # Incremental (-i): keep output dir, rebuild only changed files
    # Default: wipe output dir (safe, takes ~10+ minutes)
    if [ "$INC" = "1" ]; then
        info "=== Incremental mode: keep $OUT_DIR ==="
    else
        info "=== Full mode: wipe $OUT_DIR ==="
        rm -rf "${OUT_DIR:?}"
        mkdir -p "$OUT_DIR"
    fi

    CROSS_FLAGS="CROSS_COMPILE=aarch64-linux-gnu- CROSS_COMPILE_ARM32=arm-linux-gnueabi-"

    if [ "$BUILD_DEVICE_NAME" == "oppo" ]; then
        info "=== Selected: OPPO ==="

        make ARCH=arm64 O="$OUT_DIR" CC=clang LD=ld.lld CLANG_TRIPLE=aarch64-linux-gnu- $CROSS_FLAGS vendor/kona-perf_defconfig $BUILD_DEVICE.config

        ./scripts/config --file "$OUT_DIR/.config" --disable STMVL53L1

        # Unicode bypass fix
        ./scripts/config --file "$OUT_DIR/.config" --enable CONFIG_UNICODE

        make ARCH=arm64 O="$OUT_DIR" CC=clang LD=ld.lld CLANG_TRIPLE=aarch64-linux-gnu- $CROSS_FLAGS -j$(nproc --all)
    elif [ "$BUILD_DEVICE_NAME" == "fx2series" ]; then
        info "=== Selected: OPPO Find X2 Series ==="

        make ARCH=arm64 O="$OUT_DIR" CC=clang LD=ld.lld CLANG_TRIPLE=aarch64-linux-gnu- $CROSS_FLAGS vendor/kona-perf_defconfig $BUILD_DEVICE.config

        # Unicode bypass fix
        ./scripts/config --file "$OUT_DIR/.config" --enable CONFIG_UNICODE

        make ARCH=arm64 O="$OUT_DIR" CC=clang LD=ld.lld CLANG_TRIPLE=aarch64-linux-gnu- $CROSS_FLAGS -j$(nproc --all)
    else
        info "=== Selected: OnePlus ==="

        make ARCH=arm64 O="$OUT_DIR" CC=clang BRAND_SHOW_FLAG=oneplus LD=ld.lld CLANG_TRIPLE=aarch64-linux-gnu- $CROSS_FLAGS vendor/kona-perf_defconfig $BUILD_DEVICE.config

        # Unicode bypass fix
        ./scripts/config --file "$OUT_DIR/.config" --enable CONFIG_UNICODE

        make ARCH=arm64 O="$OUT_DIR" CC=clang BRAND_SHOW_FLAG=oneplus LD=ld.lld CLANG_TRIPLE=aarch64-linux-gnu- $CROSS_FLAGS -j$(nproc --all)
    fi
}

do_package() {
    info "=== Execution Mode: make_boot.sh (magiskboot) ==="
    IMG="$OUT_DIR/arch/arm64/boot/Image"
    if [ -f "$IMG" ]; then
        chmod +x "$SCRIPT_DIR/make_boot.sh"
        "$SCRIPT_DIR/make_boot.sh" "$IMG" "" "$OUT_DIR/${BUILD_DEVICE:-oppo}_kona_$(date +%s).img"
        info "Packed boot.img"
    else
        error "Could not found $IMG. Please build kernel."
    fi
}

case "$ACTION" in
    get)     do_get ;;
    build)   do_build ;;
    package) do_package ;;
    all)     do_get; do_build; do_package ;;
    *)       error "Internal Error: unknown operation $ACTION" ;;
esac

info "The operation has been completed!"
exit 0
