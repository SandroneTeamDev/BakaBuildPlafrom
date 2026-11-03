#!/usr/bin/env -S PYTHONPATH=../../../tools/extract-utils python3
#
# SPDX-FileCopyrightText: The LineageOS Project
# SPDX-License-Identifier: Apache-2.0
#
# lineage-23 起 extract-utils 改为 Python 实现（tools/extract-utils/extract_utils/）
# 用法：把原厂分区解包目录放到一个目录下（内含 vendor/ odm/ system_ext/ product/），
#       ./extract-files.py <解包目录>
#

import os

from extract_utils.file import File
from extract_utils.fixups_blob import (
    BlobFixupCtx,
    blob_fixup,
    blob_fixups_user_type,
)
from extract_utils.main import (
    ExtractUtils,
    ExtractUtilsModule,
)

namespace_imports = [
    'device/oppo/opd2101',
    'hardware/qcom-caf/sm8250',
    'hardware/qcom-caf/wlan',
    'vendor/qcom/opensource/commonsys-intf/display',
    'vendor/qcom/opensource/display',
]


def blob_fixup_avb_pubkey(
    ctx: BlobFixupCtx,
    file: File,
    file_path: str,
    *args,
    **kwargs,
):
    """用自签 AVB 公钥替换原厂 /vendor/etc/oplus_avb.pubkey

    原厂 fstab/oplus.fstab 里写着 avb_keys=/vendor/etc/oplus_avb.pubkey，
    重打包 vendor 后哈希变了，必须换成配套的公钥，否则 first stage mount 失败。
    """
    src = os.path.join(
        os.path.dirname(os.path.abspath(__file__)),
        'configs/avb/oplus_avb.pubkey',
    )
    with open(src, 'rb') as f:
        data = f.read()
    with open(file_path, 'wb') as f:
        f.write(data)


blob_fixups: blob_fixups_user_type = {
    # 自签 AVB 公钥（520 字节，与原厂同格式）
    'vendor/etc/oplus_avb.pubkey': blob_fixup()
        .call(blob_fixup_avb_pubkey),
}

module = ExtractUtilsModule(
    'opd2101',
    'oppo',
    blob_fixups=blob_fixups,
    namespace_imports=namespace_imports,
)

# vendor / odm / system_ext / product 的 6,902 条（含 56 组符号链接）
module.add_proprietary_file('proprietary-files.txt')

# system 分区候选（3,114 条）：与源码编译产物冲突，默认不打包，
# 需要某个文件时再单独加进 proprietary-files.txt
# module.add_proprietary_file('proprietary-files-system.txt')

# my_* 分区默认保留原厂（不重打包），清单见 my_partitions/proprietary-files-my.txt

if __name__ == '__main__':
    utils = ExtractUtils.device(module)
    utils.run()
