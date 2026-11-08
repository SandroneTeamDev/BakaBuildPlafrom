#!/usr/bin/env bash
#=========================================#
#                                         #
#       ColorOS Kernel Build Kernel       #
#                                         #
#=========================================#
# 工具链与编译产物放在源码树之外:
#   工具链目录 : TOOLCHAIN_DIR (默认: $HOME/toolchains)
#   编译产物   : OUT_DIR       (默认: $HOME/build_out)
# 覆盖方式: TOOLCHAIN_DIR=/x OUT_DIR=/y ./build_kernel_cn.sh -b

set -e

# ---------- Colorful Output ----------
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
NC='\033[0m'
info() { echo -e "${GREEN}[信息]${NC} $1"; }
warn() { echo -e "${YELLOW}[警告]${NC} $1"; }
error() { echo -e "${RED}[错误]${NC} $1"; exit 1; }

# ---------- 路径 ----------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$REPO_ROOT"

TOOLCHAIN_DIR="${TOOLCHAIN_DIR:-$HOME/toolchains}"
OUT_DIR="${OUT_DIR:-$HOME/build_out}"
CLANG_DIR="$TOOLCHAIN_DIR/clang"
GCC32_DIR="$TOOLCHAIN_DIR/gcc_32"
GCC64_DIR="$TOOLCHAIN_DIR/gcc_64"

# 安全检查: 拒绝把 OUT_DIR 指向危险路径
case "$OUT_DIR" in
    "/"|"$HOME"|"$HOME/"|"$REPO_ROOT"|"$REPO_ROOT/"|"$TOOLCHAIN_DIR"|"$TOOLCHAIN_DIR/")
        error "不安全的 OUT_DIR: $OUT_DIR"
        ;;
esac
mkdir -p "$TOOLCHAIN_DIR" "$OUT_DIR"

# ---------- Help ----------
usage() {
    cat << EOF
用法: $0 [选项]

选项说明（三选一，不可同时使用）:
  -g, --get          获取工具链（安装到 $TOOLCHAIN_DIR）
  -b, --build        跳过获取工具链，直接编译内核（产物在 $OUT_DIR）
  -p, --package      打包 boot.img（make_boot.sh、magiskboot）
  -a, --all          依次完成全部步骤
  -i, --incremental  保留 $OUT_DIR，仅重新编译改动过的文件（更快）
  -h, --help         显示本帮助信息

环境变量覆盖:
  TOOLCHAIN_DIR  （默认: $HOME/toolchains）
  OUT_DIR        （默认: $HOME/build_out）

示例:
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
        *)             error "未知选项: $1" ;;
    esac
done

if [ $# -gt 0 ]; then
    error "检测到无法识别的多余参数: $1（本脚本不接受额外位置参数。）"
fi

if [ -z "$ACTION" ]; then
    error "必须指定且仅指定一个操作: -g、-b、-p 或 -a"
fi

do_get() {
    info "=== 执行模式: 获取工具链 ==="
    info "工具链目录: $TOOLCHAIN_DIR"

    missing=()
    for cmd in curl git ccache 7za pahole; do
        if ! command -v "$cmd" >/dev/null 2>&1; then
            missing+=("$cmd")
        fi
    done
    if [ ${#missing[@]} -ne 0 ]; then
        error "以下软件包未安装：${missing[*]}"
    fi
    info "所有软件包均已安装，跳过。"

    if [ -f "$CLANG_DIR/bin/clang" ]; then
        info "检测到 clang 已存在，跳过。"
    else
        info "正在下载 ZyC Clang 23.0.0git ..."
        TMP=$(mktemp -d "$TOOLCHAIN_DIR/.clang_tmp.XXXXXX")
        curl -C - --progress-bar -L "https://github.com/ZyCromerZ/Clang/releases/download/23.0.0git-20260130-release/Clang-23.0.0git-20260130.tar.gz" -o "$TMP/clang.tar.gz"
        mkdir "$TMP/raw"
        tar -C "$TMP/raw" -zxf "$TMP/clang.tar.gz"
        # 兼容两种压缩包布局: 有/无顶层目录
        if [ -f "$TMP/raw/bin/clang" ]; then
            mv "$TMP/raw" "$CLANG_DIR"
        else
            N=$(find "$TMP/raw" -mindepth 1 -maxdepth 1 -type d | wc -l)
            if [ "$N" -eq 1 ]; then
                INNER=$(find "$TMP/raw" -mindepth 1 -maxdepth 1 -type d | head -1)
                mv "$INNER" "$CLANG_DIR"
            else
                rm -rf "$TMP"
                error "clang 压缩包布局未知，请手动检查。"
            fi
        fi
        rm -rf "$TMP"
        info "clang 获取成功 -> $CLANG_DIR"
    fi

    for spec in "gcc_32|arm32|bin/arm-linux-androideabi-ar|GCC 32" "gcc_64|aarch64|bin/aarch64-linux-android-ar|GCC 64"; do
        IFS='|' read -r SUBDIR BRANCH PROBE NAME <<< "$spec"
        DEST="$TOOLCHAIN_DIR/$SUBDIR"
        if [ -f "$DEST/$PROBE" ]; then
            info "检测到 $NAME 已存在，跳过。"
        else
            git clone -b "$BRANCH" https://github.com/JackA1ltman/Google-GCC-Android-4.9.git "$DEST" --depth 1
            info "GCC 获取成功 -> $DEST"
        fi
    done
}

do_build() {
    info "=== 执行模式: 编译内核 ==="
    BUILD_DEVICE_NAME="oppo" # oneplus/fx2series/oppo

    if [ "$BUILD_DEVICE_NAME" == "oppo" ] || [ "$BUILD_DEVICE_NAME" == "fx2series" ]; then
        BUILD_DEVICE="oppo"
    else
        BUILD_DEVICE="oneplus"
    fi

    TOOLCHAIN_BIN="$CLANG_DIR/bin"
    export PATH="$TOOLCHAIN_BIN:$GCC64_DIR/bin:$GCC32_DIR/bin:$PATH"

    if [ ! -f "$TOOLCHAIN_BIN/clang" ] || [ ! -f "$TOOLCHAIN_BIN/aarch64-linux-gnu-ar" ]; then
        error "在 $TOOLCHAIN_BIN 未找到编译工具链，请先执行 '$0 --get'。"
    fi

    # 增量编译(-i): 保留产物目录, 只重编受影响的文件(秒级~分钟级)
    # 默认清空重编(安全, 但耗时十几分钟)
    if [ "$INC" = "1" ]; then
        info "=== 增量编译模式: 保留 $OUT_DIR ==="
    else
        info "=== 全量编译模式: 清空 $OUT_DIR ==="
        rm -rf "${OUT_DIR:?}"
        mkdir -p "$OUT_DIR"
    fi

    CROSS_FLAGS="CROSS_COMPILE=aarch64-linux-gnu- CROSS_COMPILE_ARM32=arm-linux-gnueabi-"

    if [ "$BUILD_DEVICE_NAME" == "oppo" ]; then
        info "=== 已选择: OPPO ==="

        make ARCH=arm64 O="$OUT_DIR" CC=clang LD=ld.lld CLANG_TRIPLE=aarch64-linux-gnu- $CROSS_FLAGS vendor/kona-perf_defconfig $BUILD_DEVICE.config

        ./scripts/config --file "$OUT_DIR/.config" --disable STMVL53L1

        # Unicode bypass fix
        ./scripts/config --file "$OUT_DIR/.config" --enable CONFIG_UNICODE

        make ARCH=arm64 O="$OUT_DIR" CC=clang LD=ld.lld CLANG_TRIPLE=aarch64-linux-gnu- $CROSS_FLAGS -j$(nproc --all)
    elif [ "$BUILD_DEVICE_NAME" == "fx2series" ]; then
        info "=== 已选择: OPPO Find X2 系列 ==="

        make ARCH=arm64 O="$OUT_DIR" CC=clang LD=ld.lld CLANG_TRIPLE=aarch64-linux-gnu- $CROSS_FLAGS vendor/kona-perf_defconfig $BUILD_DEVICE.config

        # Unicode bypass fix
        ./scripts/config --file "$OUT_DIR/.config" --enable CONFIG_UNICODE

        make ARCH=arm64 O="$OUT_DIR" CC=clang LD=ld.lld CLANG_TRIPLE=aarch64-linux-gnu- $CROSS_FLAGS -j$(nproc --all)
    else
        info "=== 已选择: OnePlus ==="

        make ARCH=arm64 O="$OUT_DIR" CC=clang BRAND_SHOW_FLAG=oneplus LD=ld.lld CLANG_TRIPLE=aarch64-linux-gnu- $CROSS_FLAGS vendor/kona-perf_defconfig $BUILD_DEVICE.config

        # Unicode bypass fix
        ./scripts/config --file "$OUT_DIR/.config" --enable CONFIG_UNICODE

        make ARCH=arm64 O="$OUT_DIR" CC=clang BRAND_SHOW_FLAG=oneplus LD=ld.lld CLANG_TRIPLE=aarch64-linux-gnu- $CROSS_FLAGS -j$(nproc --all)
    fi
}

do_package() {
    info "=== 执行模式: 打包 boot.img（make_boot.sh / magiskboot）==="
    IMG="$OUT_DIR/arch/arm64/boot/Image"
    if [ -f "$IMG" ]; then
        chmod +x "$SCRIPT_DIR/make_boot.sh"
        "$SCRIPT_DIR/make_boot.sh" "$IMG" "" "$OUT_DIR/${BUILD_DEVICE:-oppo}_kona_$(date +%s).img"
        info "boot.img 打包完成。"
    else
        error "未找到 $IMG，请先编译内核。"
    fi
}

case "$ACTION" in
    get)     do_get ;;
    build)   do_build ;;
    package) do_package ;;
    all)     do_get; do_build; do_package ;;
    *)       error "内部错误: 未知操作 $ACTION" ;;
esac

info "操作已全部完成！"
exit 0
