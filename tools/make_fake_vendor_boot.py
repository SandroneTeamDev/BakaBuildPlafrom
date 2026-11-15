#!/usr/bin/env python3
"""造一个最小的 vendor_boot v4 stock 镜像，用于端到端验证 skyward-pack vendor-boot。

recovery 分片放一个裸 newc cpio（未压缩，含 prop.default 与 system/bin/recovery），
platform 分片放一个小的裸 cpio。尾部按分区形态补 AVBf footer，总长 64 MiB
（daumier 的 vendor_boot 分区大小）。
"""
import struct, sys, os

PAGE = 4096
PARTITION_SIZE = 64 * 1024 * 1024  # 67108864，daumier vendor_boot

def cpio_entry(name: str, data: bytes, mode: int, ino: int) -> bytes:
    fields = [ino, mode, 0, 0, 1, 0, len(data), 0, 0, 0, 0, len(name) + 1, 0]
    head = b"070701" + b"".join(b"%08X" % f for f in fields)
    out = head + name.encode() + b"\0"
    out += b"\0" * ((4 - len(out) % 4) % 4)
    out += data
    out += b"\0" * ((4 - len(out) % 4) % 4)
    return out

def make_cpio(files) -> bytes:
    out = b""
    ino = 300000
    dirs = set()
    for name, data, mode in files:
        for i in range(len(name)):
            if name[i] == "/" and name[:i] not in dirs:
                d = name[:i]
                dirs.add(d)
                out += cpio_entry(d, b"", 0o040755, ino)
                ino += 1
        out += cpio_entry(name, data, mode, ino)
        ino += 1
    out += cpio_entry("TRAILER!!!", b"", 0, 0)
    return out

def align(n: int) -> int:
    return (n + PAGE - 1) // PAGE * PAGE

def entry(size: int, offset: int, rtype: int, name: str) -> bytes:
    e = struct.pack("<III", size, offset, rtype)
    e += name.encode().ljust(32, b"\0")
    e += b"\0" * 64  # board_id
    assert len(e) == 108
    return e

def main(out_path: str, recovery_cpio: bytes, platform_cpio: bytes):
    header = bytearray(2128)
    header[0:8] = b"VNDRBOOT"
    struct.pack_into("<I", header, 8, 4)             # header_version
    struct.pack_into("<I", header, 12, PAGE)         # page_size
    struct.pack_into("<I", header, 16, 0)            # kernel_addr（占位）
    struct.pack_into("<I", header, 20, 0)            # ramdisk_addr（占位）

    ramdisks = [platform_cpio, recovery_cpio]
    ramdisk_size = sum(len(r) for r in ramdisks)
    struct.pack_into("<I", header, 24, ramdisk_size) # vendor_ramdisk_size
    header[28:2076] = b"androidboot.hardware=mt6983\0".ljust(2048, b"\0")  # vendor_args
    struct.pack_into("<I", header, 2076, 1)          # tag_build_vernum
    struct.pack_into("<I", header, 2080, 1)          # tag_os_vernum
    struct.pack_into("<I", header, 2084, 2128)       # header_size
    struct.pack_into("<I", header, 2088, 2)          # entry_num
    struct.pack_into("<I", header, 2092, 108)        # entry_size
    struct.pack_into("<I", header, 2096, 216)        # table_size
    struct.pack_into("<I", header, 2100, 0)          # dtb_size
    struct.pack_into("<Q", header, 2104, 0x4A706000) # dtb_addr

    img = bytes(header)
    img = img.ljust(align(len(img)), b"\0")
    offsets = []
    for r in ramdisks:
        offsets.append(len(img) - align(2128))
        img += r
    img = img.ljust(align(len(img)), b"\0")
    base = align(2128)
    img += entry(len(platform_cpio), offsets[0], 1, "first_stage_ramdisk")
    img += entry(len(recovery_cpio), offsets[1], 2, "recovery")
    img = img.ljust(align(len(img)), b"\0")
    # dtb_size=0，无 dtb 区

    img = img.ljust(PARTITION_SIZE - 64, b"\0")
    footer = b"AVBf" + struct.pack(">II", 1, 0) + struct.pack(">QQQ", 0, 0, 0)
    img += footer.ljust(64, b"\0")

    assert len(img) == PARTITION_SIZE, len(img)
    with open(out_path, "wb") as f:
        f.write(img)
    print(f"已生成 {out_path}: {len(img)} 字节，recovery 分片 {len(recovery_cpio)} 字节")

if __name__ == "__main__":
    out = sys.argv[1]
    recovery = make_cpio([
        ("prop.default", b"ro.build.version.release=13\nro.build.version.security_patch=2099-12-31\nro.vendor.build.security_patch=2099-12-31\n", 0o100644),
        ("system/bin/recovery", b"\x7fELF-stock-recovery-placeholder\n" * 1000, 0o100750),
        ("init.recovery.mt6983.rc", b"on init\n    setprop sys.usb.configfs 1\n", 0o100644),
    ])
    platform = make_cpio([
        ("lib/modules/mtk-kpd.ko", b"placeholder-module\n", 0o100644),
        ("first_stage_ramdisk/fstab.mt6983", b"system /system erofs ro wait,slotselect\n", 0o100644),
    ])
    main(out, recovery, platform)
