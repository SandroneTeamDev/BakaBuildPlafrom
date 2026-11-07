#!/usr/bin/env bash
#=========================================#
#                                         #
#       ColorOS Kernel Build Kernel       #
#                                         #
#=========================================#

set -e

# ---------- Colorful Output ----------
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
NC='\033[0m' # No Color
info() { echo -e "${GREEN}[信息]${NC} $1"; }
warn() { echo -e "${YELLOW}[警告]${NC} $1"; }
error() { echo -e "${RED}[错误]${NC} $1"; exit 1; }

# ---------- Help ----------
usage() {
    cat << EOF
用法: $0 [选项]

选项说明（三选一，不可同时使用）:
  -g, --get          获取工具链
  -b, --build        跳过获取工具链，直接编译内核
  -p, --package      打包 boot.img（make_boot.sh、magiskboot）
  -a, --all          依次完成全部步骤
  -i, --incremental  保留 out/，仅重新编译改动过的文件（更快）
  -h, --help         显示本帮助信息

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
        -g|--get)
            ACTION="get"
            shift
            ;;
        -b|--build)
            ACTION="build"
            shift
            ;;
        -p|--package)
            ACTION="package"
            shift
            ;;
        -a|--all)
            ACTION="all"
            shift
            ;;
        -i|--incremental)
            INC=1
            shift
            ;;
        -h|--help)
            usage
            ;;
        --)
            shift
            break
            ;;
        *)
            error "未知选项: $1"
            ;;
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
    if [ -d "build_toolchain" ]; then
        info "检测到目录已存在，跳过。"
    else
        mkdir -p build_toolchain
        info "已创建目录。"
    fi

    missing=()
    for cmd in curl git ccache 7za pahole; do
        if ! command -v "$cmd" >/dev/null 2>&1; then
            missing+=("$cmd")
        fi
    done

    if [ ${#missing[@]} -ne 0 ]; then
        error "以下软件包未安装：${missing[*]}"
        exit 1
    fi
    info "所有软件包均已安装，跳过。"

    # 实际使用的工具链在 ../clang/bin (见 do_build 中 TOOLCHAIN_BIN), 存在则跳过全部下载
    if [ -f "../clang/bin/clang" ] && [ -f "../clang/bin/aarch64-linux-gnu-ar" ]; then
        info "检测到 ../clang/bin 下已有工具链，跳过所有下载。"
        return 0
    fi

    if [ -f "build_toolchain/clang_ZyC_23/bin/clang" ]; then
        info "检测到 clang 已存在，跳过。"
    else
        curl -C - --progress-bar -L "https://github.com/ZyCromerZ/Clang/releases/download/23.0.0git-20260130-release/Clang-23.0.0git-20260130.tar.gz" -o "clang.tar.gz"
        mkdir clang_ZyC_23
        tar -C clang_ZyC_23/ -zxf clang.tar.gz
        rm -f clang.tar.gz
        info "clang 获取成功。"
    fi

    if [ -f "build_toolchain/gcc_32/bin/arm-linux-androideabi-ar" ]; then
        info "检测到 GCC 32 已存在，跳过。"
    else
        git clone -b arm32 https://github.com/JackA1ltman/Google-GCC-Android-4.9.git build_toolchain/gcc_32 --depth 1
        info "GCC 32 获取成功。"
    fi

    if [ -f "build_toolchain/gcc_64/bin/aarch64-linux-android-ar" ]; then
        info "检测到 GCC 64 已存在，跳过。"
    else
        git clone -b aarch64 https://github.com/JackA1ltman/Google-GCC-Android-4.9.git build_toolchain/gcc_64 --depth 1
        info "GCC 64 获取成功。"
    fi
}

do_build() {
    info "=== 执行模式: 编译内核 ==="
    BUILD_DEVICE_NAME="oppo" # oneplus/fx2series/oppo

    if [ "$BUILD_DEVICE_NAME" == "oppo" ] || [ "$BUILD_DEVICE_NAME" == "fx2series" ]; then
        BUILD_DEVICE="oppo"
    else
        BUILD_DEVICE="oneplus"
    fi

    # 工具链在 ../clang/bin 下
    TOOLCHAIN_BIN="$PWD/clang_ZyC_23/bin"
    export PATH=$TOOLCHAIN_BIN:$PATH

    if [ ! -f "$TOOLCHAIN_BIN/clang" ] || [ ! -f "$TOOLCHAIN_BIN/aarch64-linux-gnu-ar" ]; then
        error "在 $TOOLCHAIN_BIN 未找到编译工具链"
        exit 1
    fi

    # 增量编译: INC=1 时保留 out/, 只重编受影响的文件(秒级~分钟级)
    # 默认清空重编(安全, 但耗时十几分钟)
    if [ -d "out" ]; then
        if [ "$INC" = "1" ]; then
            info "=== 增量编译模式: 保留 out/ ==="
        else
            info "=== 全量编译模式: 清空 out/ ==="
            rm -rf out
        fi
    fi

    CROSS_FLAGS="CROSS_COMPILE=aarch64-linux-gnu- CROSS_COMPILE_ARM32=arm-linux-gnueabi-"

    if [ "$BUILD_DEVICE_NAME" == "oppo" ]; then
        info "=== 已选择: OPPO ==="

        make ARCH=arm64 O=out CC=clang LD=ld.lld CLANG_TRIPLE=aarch64-linux-gnu- $CROSS_FLAGS vendor/kona-perf_defconfig $BUILD_DEVICE.config

        ./scripts/config --file out/.config --disable STMVL53L1

        # Unicode bypass fix
        ./scripts/config --file out/.config --enable CONFIG_UNICODE


        make ARCH=arm64 O=out CC=clang LD=ld.lld CLANG_TRIPLE=aarch64-linux-gnu- $CROSS_FLAGS -j$(nproc --all)
    elif [ "$BUILD_DEVICE_NAME" == "fx2series" ]; then
        info "=== 已选择: OPPO Find X2 系列 ==="

        make ARCH=arm64 O=out CC=clang LD=ld.lld CLANG_TRIPLE=aarch64-linux-gnu- $CROSS_FLAGS vendor/kona-perf_defconfig $BUILD_DEVICE.config

        # Unicode bypass fix
        ./scripts/config --file out/.config --enable CONFIG_UNICODE


        make ARCH=arm64 O=out CC=clang LD=ld.lld CLANG_TRIPLE=aarch64-linux-gnu- $CROSS_FLAGS -j$(nproc --all)
    else
        info "=== 已选择: OnePlus ==="

        make ARCH=arm64 O=out CC=clang BRAND_SHOW_FLAG=oneplus LD=ld.lld CLANG_TRIPLE=aarch64-linux-gnu- $CROSS_FLAGS vendor/kona-perf_defconfig $BUILD_DEVICE.config

        # Unicode bypass fix
        ./scripts/config --file out/.config --enable CONFIG_UNICODE


        make ARCH=arm64 O=out CC=clang BRAND_SHOW_FLAG=oneplus LD=ld.lld CLANG_TRIPLE=aarch64-linux-gnu- $CROSS_FLAGS -j$(nproc --all)
    fi
}

do_package() {
    info "=== 执行模式: 打包 boot.img（make_boot.sh / magiskboot）==="
    IMG="out/arch/arm64/boot/Image"
    if [ -f "$IMG" ]; then
        chmod +x make_boot.sh
        ./make_boot.sh "$IMG" "" "${BUILD_DEVICE:-oppo}_kona_$(date +%s).img"
        info "boot.img 打包完成。"
    else
        error "未找到 $IMG，请先编译内核。"
        exit 1
    fi
}

case "$ACTION" in
    get)
        do_get
        ;;
    build)
        do_build
        ;;
    package)
        do_package
        ;;
    all)
        do_get
        do_build
        do_package
        ;;
    *)
        error "内部错误: 未知操作 $ACTION"
        ;;
esac

info "操作已全部完成！"
exit 0