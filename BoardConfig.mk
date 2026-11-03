#
# Copyright (C) 2025 The LineageOS Project
#
# SPDX-License-Identifier: Apache-2.0
#
# OPD2101 (OPPO Pad / "OP5223") - Snapdragon 870 (SM8250 / kona)
#
# 所有数值均由原厂镜像实测得出，见 docs/OPD2101-设备树准备报告.md
#

DEVICE_PATH := device/oppo/opd2101

# ---------------------------------------------------------------- 平台 / 架构
TARGET_BOARD_PLATFORM := kona
TARGET_BOOTLOADER_BOARD_NAME := kona
TARGET_BOARD_PLATFORM_GPU := qcom-adreno650

TARGET_ARCH := arm64
TARGET_ARCH_VARIANT := armv8-2a
TARGET_CPU_ABI := arm64-v8a
TARGET_CPU_VARIANT := kryo
TARGET_CPU_VARIANT_RUNTIME := kryo385

TARGET_2ND_ARCH := arm
TARGET_2ND_ARCH_VARIANT := armv8-2a
TARGET_2ND_CPU_ABI := armeabi-v7a
TARGET_2ND_CPU_ABI2 := armeabi
TARGET_2ND_CPU_VARIANT := kryo
TARGET_2ND_CPU_VARIANT_RUNTIME := kryo385

TARGET_USES_64_BIT_BINDER := true
TARGET_SUPPORTS_64_BIT_APPS := true
TARGET_SUPPORTS_32_BIT_APPS := true

# ---------------------------------------------------------------- 内核 / boot
# 原厂 boot.img header version = 2，kernel = Image（未压缩），DTB 追加在 ramdisk 之后
BOARD_KERNEL_BASE        := 0x00000000
BOARD_KERNEL_OFFSET      := 0x00008000
BOARD_RAMDISK_OFFSET     := 0x01000000
BOARD_DTB_OFFSET         := 0x01f00000
BOARD_TAGS_OFFSET        := 0x00000100
BOARD_KERNEL_PAGESIZE    := 4096
BOARD_BOOT_HEADER_VERSION := 2
BOARD_KERNEL_IMAGE_NAME  := Image

# 原厂 boot.img 内含 522914 字节 dtb（Qualcomm Technologies, Inc. kona v2.1 SoC）
BOARD_INCLUDE_DTB_IN_BOOTIMG := true
BOARD_KERNEL_SEPARATED_DTBO := true
BOARD_INCLUDE_RECOVERY_DTBO := true
BOARD_FLASH_BLOCK_SIZE := 262144      # BOARD_KERNEL_PAGESIZE * 64

# boot.img 实测 cmdline（不含 buildvariant，由构建系统追加）
BOARD_KERNEL_CMDLINE := console=ttyMSM0,115200n8 earlycon=msm_geni_serial,0xa90000 androidboot.hardware=qcom androidboot.console=ttyMSM0 androidboot.memcg=1 lpm_levels.sleep_disabled=1 video=vfb:640x400,bpp=32,memsize=3072000 msm_rtb.filter=0x237 service_locator.enable=1 androidboot.usbcontroller=a600000.dwc3 swiotlb=2048 loop.max_part=7 cgroup.memory=nokmem,nosocket reboot=panic_warm kpti=off

BOARD_MKBOOTIMG_ARGS := --header_version $(BOARD_BOOT_HEADER_VERSION)

# 内核源码尚未取得：拿到 ColorOS 4.19.157 (kona) 源码后取消注释
# TARGET_KERNEL_SOURCE := kernel/oppo/kona
# TARGET_KERNEL_CONFIG := vendor/kona-perf_defconfig
# TARGET_KERNEL_CLANG_COMPILE := true
# BOARD_VENDOR_KERNEL_MODULES := ...
# 手头只有预编译产物时（临时方案）：
# BOARD_PREBUILT_DTBIMAGE_DIR := $(DEVICE_PATH)/prebuilt/dtb
# TARGET_PREBUILT_KERNEL := $(DEVICE_PATH)/prebuilt/Image
# BOARD_PREBUILT_DTBOIMAGE := $(DEVICE_PATH)/prebuilt/dtbo.img

# ---------------------------------------------------------------- 分区大小（实测字节数）
# 物理分区
BOARD_BOOTIMAGE_PARTITION_SIZE     := 167772160      # 160 MB
BOARD_DTBOIMAGE_PARTITION_SIZE     := 25165824       # 24 MB

# 动态分区（liblp，group = qti_dynamic_partitions）
BOARD_SYSTEMIMAGE_PARTITION_SIZE     := 829726720
BOARD_SYSTEM_EXTIMAGE_PARTITION_SIZE := 1148071936
BOARD_PRODUCTIMAGE_PARTITION_SIZE    := 4841472
BOARD_VENDORIMAGE_PARTITION_SIZE     := 380497920
BOARD_ODMIMAGE_PARTITION_SIZE        := 868401152
BOARD_MY_PRODUCTIMAGE_PARTITION_SIZE := 410124288
BOARD_MY_STOCKIMAGE_PARTITION_SIZE   := 1680338944
BOARD_MY_HEYTAPIMAGE_PARTITION_SIZE  := 1069043712
BOARD_MY_BIGBALLIMAGE_PARTITION_SIZE := 593309696
BOARD_MY_PRELOADIMAGE_PARTITION_SIZE := 607985664
BOARD_MY_REGIONIMAGE_PARTITION_SIZE  := 798720
BOARD_MY_CARRIERIMAGE_PARTITION_SIZE := 335872
BOARD_MY_COMPANYIMAGE_PARTITION_SIZE := 348160
BOARD_MY_ENGINEERINGIMAGE_PARTITION_SIZE := 335872
BOARD_MY_MANIFESTIMAGE_PARTITION_SIZE := 606208

# super 分区（实测 super.img 大小 = 10200547328 字节）
BOARD_SUPER_PARTITION_SIZE := 10200547328
BOARD_SUPER_PARTITION_GROUPS := qti_dynamic_partitions
BOARD_QTI_DYNAMIC_PARTITIONS_PARTITION_LIST := \
    system \
    system_ext \
    product \
    vendor \
    odm \
    my_product \
    my_stock \
    my_heytap \
    my_bigball \
    my_preload \
    my_region \
    my_carrier \
    my_company \
    my_engineering \
    my_manifest
BOARD_QTI_DYNAMIC_PARTITIONS_SIZE := 10200547328

# ---------------------------------------------------------------- 文件系统
# 原厂：system/system_ext/product/vendor/odm/my_* 全部为 EROFS（lz4 压缩 + 0padding），
#       my_preload / my_company 为 ext4，/data 为 f2fs
TARGET_USERIMAGES_USE_EXT4 := true
TARGET_USERIMAGES_USE_F2FS := true
BOARD_SYSTEMIMAGE_FILE_SYSTEM_TYPE     := erofs
BOARD_SYSTEM_EXTIMAGE_FILE_SYSTEM_TYPE := erofs
BOARD_PRODUCTIMAGE_FILE_SYSTEM_TYPE    := erofs
BOARD_VENDORIMAGE_FILE_SYSTEM_TYPE     := erofs
BOARD_ODMIMAGE_FILE_SYSTEM_TYPE        := erofs
BOARD_MY_PRODUCTIMAGE_FILE_SYSTEM_TYPE := erofs
BOARD_MY_STOCKIMAGE_FILE_SYSTEM_TYPE   := erofs
BOARD_MY_HEYTAPIMAGE_FILE_SYSTEM_TYPE  := erofs
BOARD_MY_BIGBALLIMAGE_FILE_SYSTEM_TYPE := erofs
BOARD_MY_PRELOADIMAGE_FILE_SYSTEM_TYPE := ext4
BOARD_MY_REGIONIMAGE_FILE_SYSTEM_TYPE  := erofs
BOARD_MY_CARRIERIMAGE_FILE_SYSTEM_TYPE := erofs
BOARD_MY_COMPANYIMAGE_FILE_SYSTEM_TYPE := ext4
BOARD_MY_ENGINEERINGIMAGE_FILE_SYSTEM_TYPE := erofs
BOARD_MY_MANIFESTIMAGE_FILE_SYSTEM_TYPE    := erofs

TARGET_COPY_OUT_SYSTEM     := system
TARGET_COPY_OUT_SYSTEM_EXT := system_ext
TARGET_COPY_OUT_PRODUCT    := product
TARGET_COPY_OUT_VENDOR     := vendor
TARGET_COPY_OUT_ODM        := odm

# ---------------------------------------------------------------- 杂项 / 特性
BOARD_USES_METADATA_PARTITION := true
TARGET_USES_ION := true
USE_OPENGL_RENDERER := true
TARGET_RECOVERY_PIXEL_FORMAT := RGBX_8888
TARGET_NO_RECOVERY := true          # Android 14 起使用 ramdisk 内 recovery（recovery-as-boot）
BOARD_BUILD_SYSTEM_ROOT_IMAGE := false

# /my_* 目录需要在 ramdisk 根下存在，才能被 fstab 的 bind mount 挂上
BOARD_ROOT_EXTRA_FOLDERS := \
    my_product my_stock my_heytap my_bigball my_preload \
    my_region my_carrier my_company my_engineering my_manifest \
    my_custom my_reserve my_version

# ---------------------------------------------------------------- AVB（自签名，B 路径必需）
# 原厂 fstab 里有 avb_keys=/vendor/etc/oplus_avb.pubkey，重打包 vendor 后哈希变了，
# 必须换成我们自己的公钥（configs/avb/oplus_avb.pubkey，520 字节，格式一致）。
BOARD_AVB_ALGORITHM := SHA256_RSA2048
BOARD_AVB_KEY_PATH := $(DEVICE_PATH)/configs/avb/oppo_opd2101.pem
BOARD_AVB_ENABLE := true
BOARD_AVB_VBMETA_SYSTEM := system system_ext product
BOARD_AVB_VBMETA_SYSTEM_ALGORITHM := SHA256_RSA2048
BOARD_AVB_VBMETA_SYSTEM_KEY_PATH := $(DEVICE_PATH)/configs/avb/oppo_opd2101.pem
BOARD_AVB_VBMETA_SYSTEM_ROLLBACK_INDEX := $(PLATFORM_SECURITY_PATCH_TIMESTAMP)
BOARD_AVB_VBMETA_SYSTEM_ROLLBACK_INDEX_LOCATION := 1
BOARD_AVB_VBMETA_VENDOR := vendor odm
BOARD_AVB_VBMETA_VENDOR_ALGORITHM := SHA256_RSA2048
BOARD_AVB_VBMETA_VENDOR_KEY_PATH := $(DEVICE_PATH)/configs/avb/oppo_opd2101.pem
BOARD_AVB_VBMETA_VENDOR_ROLLBACK_INDEX := $(PLATFORM_SECURITY_PATCH_TIMESTAMP)
BOARD_AVB_VBMETA_VENDOR_ROLLBACK_INDEX_LOCATION := 2
# 调试期关闭校验（与 LineageOS 现有 kona 设备树写法一致）
# 稳定后删掉这两行，改为逐分区签名 + 保留 oplus_avb.pubkey 替换
BOARD_AVB_MAKE_VBMETA_IMAGE_ARGS += --set_hashtree_disabled_flag
BOARD_AVB_MAKE_VBMETA_IMAGE_ARGS += --set_verification_disabled_flag

# ---------------------------------------------------------------- 内核 / sepolicy 路径
TARGET_USES_QCOM_HARDWARE := true

# 设备专用 sepolicy：原厂策略已解出（work/extracted/vendor/etc/selinux/*），
# 待补充需要的 .te 之后再打开下面两行
# BOARD_SEPOLICY_DIRS += $(DEVICE_PATH)/sepolicy
# BOARD_VENDOR_SEPOLICY_DIRS += $(DEVICE_PATH)/sepolicy/vendor

# 原厂 vendor 的 plat_sepolicy_vers.txt = 30.0，而平台是 lineage-23(API 36)。
# 保留 vendor 分区时必须让平台侧按 30.0 生成兼容映射，否则 vendor 域会全部被拒。
BOARD_PLATFORM_SEPOLICY_VERSION := 30.0

# 首版先跳过严格检查
BUILD_BROKEN_DUP_RULES := true
BUILD_BROKEN_ELF_PREBUILT_PRODUCT_COPY_FILES := true
BUILD_BROKEN_MISSING_REQUIRED_MODULES := true
