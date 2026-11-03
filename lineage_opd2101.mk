#
# Copyright (C) 2025 The LineageOS Project
#
# SPDX-License-Identifier: Apache-2.0
#

# Inherit from those products. Most specific first.
$(call inherit-product, $(SRC_TARGET_DIR)/product/core_64_bit.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/full_base.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/emulated_storage.mk)

# Inherit from opd2101 device
$(call inherit-product, device/oppo/opd2101/device.mk)

# 平板形态的 lineage 公共配置（lineage-23 里对应 vendor/lineage/config/common_full_tablet.mk）
$(call inherit-product, vendor/lineage/config/common_full_tablet.mk)

PRODUCT_NAME := lineage_opd2101
PRODUCT_DEVICE := opd2101
PRODUCT_BRAND := OPPO
PRODUCT_MODEL := OPD2101
PRODUCT_MANUFACTURER := OPPO
PRODUCT_CHARACTERISTICS := tablet,nosdcard

PRODUCT_GMS_CLIENTID_BASE := android-oppo

PRODUCT_BUILD_PROP_OVERRIDES += \
    PRIVATE_BUILD_DESC="OPD2101-user 14 UKQ1.230924.001 R.1cf6ed2-1-635f7 release-keys"

# 原厂 fingerprint（ro.build.fingerprint）
BUILD_FINGERPRINT := OPPO/OPD2101/OP5223:14/UKQ1.230924.001/R.1cf6ed2-1-635f7:user/release-keys
