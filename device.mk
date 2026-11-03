#
# Copyright (C) 2025 The LineageOS Project
#
# SPDX-License-Identifier: Apache-2.0
#
# OPD2101 / OPPO Pad / kona —— 基于 ColorOS V14 原厂 vendor 的移植
#

DEVICE_PATH := device/oppo/opd2101

# 由 extract_utils 生成（vendor/oppo/opd2101/opd2101-vendor.mk）
$(call inherit-product-if-exists, vendor/oppo/opd2101/opd2101-vendor.mk)

# ---------------------------------------------------------------- API / VNDK
# 原厂 ro.product.first_api_level = 30，运行 Android 14（SDK 34）
PRODUCT_SHIPPING_API_LEVEL := 30
# VNDK 在 Android 15 (API 35) 起废弃、Android 16 (lineage-23) 已移除，
# 因此不再设置 PRODUCT_TARGET_VNDK_VERSION / PRODUCT_EXTRA_VNDK_VERSIONS；
# vendor 侧的 ro.vndk.version=34 由原厂 manifest 自行声明。

# ---------------------------------------------------------------- 动态分区 / A/B
PRODUCT_USE_DYNAMIC_PARTITIONS := true
PRODUCT_BUILD_SUPER_PARTITION := false
PRODUCT_NOT_AB_DEVICE := true
AB_OTA_UPDATER := false
PRODUCT_VIRTUAL_AB_COMPRESSION := false

# ---------------------------------------------------------------- 形态 / 屏幕
PRODUCT_CHARACTERISTICS := tablet,nosdcard
TARGET_SCREEN_HEIGHT := 2560
TARGET_SCREEN_WIDTH := 1600
# 10.95" 2560x1600 -> 约 276 dpi；原厂 ro.sf.lcd_density 未取到，先留空由 ROM 决定
# TARGET_SCREEN_DENSITY := 320

# ---------------------------------------------------------------- 原厂属性
TARGET_SYSTEM_PROP += $(DEVICE_PATH)/system.prop
TARGET_ODM_PROP += $(DEVICE_PATH)/odm.prop

# ---------------------------------------------------------------- fstab
# 原厂 /vendor/etc/fstab.qcom 与 /vendor/etc/oplus.fstab 随 vendor 分区提供，
# 这里仅在需要重建 vendor 或打包 recovery 时使用（见 rootdir/README.md）
# PRODUCT_COPY_FILES += \
#     $(DEVICE_PATH)/rootdir/etc/fstab.qcom:$(TARGET_COPY_OUT_VENDOR)/etc/fstab.qcom

# ---------------------------------------------------------------- HAL（全部来自 vendor/odm blob）
# 原厂 VINTF 清单见 docs/HAL清单.md：
#   vendor: android.hardware.{atrace,cas,drm,graphics.allocator,graphics.composer,
#           graphics.mapper,health,light,neuralnetworks,power,radio,sensors,
#           thermal,usb,wifi,wifi.hostapd,wifi.supplicant}
#           + vendor.display.{allocator,color,config,composer,postproc}
#   odm:    OPPO 私有 HAL（cammidasservice、charger、cryptoeng、displaypanelfeature、
#           engcamera、face、gameopt、misc、olc2、oplusSensor、ormsHalService、
#           performance、power.powermonitor、riskdetect、rpmh、touch、transfer 等）
#
# 这些 HAL 的二进制在 proprietary-files.txt 中，无需在此添加 PRODUCT_PACKAGES。
# 下列为源码侧需要补的组件（按需取消注释）：
# PRODUCT_PACKAGES += \
#     libqdMetaData \
#     libgrallocusage \
#     libdisplayconfig.qti \
#     libqservice \
#     libsdmcore \
#     libsdmutils

# ---------------------------------------------------------------- 权限
PRODUCT_COPY_FILES += \
    $(DEVICE_PATH)/configs/permissions/privapp-permissions-oppo.xml:$(TARGET_COPY_OUT_SYSTEM)/etc/permissions/privapp-permissions-oppo.xml

# ---------------------------------------------------------------- 编译系统
$(call inherit-product, $(SRC_TARGET_DIR)/product/emulated_storage.mk)

# extract-files.py 生成的 Android.bp 落在 vendor/oppo/opd2101 下
PRODUCT_SOONG_NAMESPACES += \
    vendor/oppo/opd2101
