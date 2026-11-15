#!/usr/bin/env python3
"""把 Skyward 打进 daumier 的 vendor_boot，产出一个可刷的分区镜像。

    python3 tools/build_daumier.py <原厂 vendor_boot> <输出 img>

做四件事：
  1. 从原厂镜像里取出 vendor ramdisk（LZ4 legacy 帧包的 newc cpio）
  2. 解开，换掉 system/bin/recovery、放入 skyward/ 下的文件，
     拿掉原厂 recovery 用不到的大件（res/images、update_engine_sideload）
  3. 重新打成 newc + LZ4 legacy，按真机布局摆好：
     header → ramdisk → dtb → vendor_ramdisk_table → bootconfig
  4. 补上无签名的 AVB footer，填满整个分区

daumier 的 vendor_boot 分区是 64 MiB；ramdisk 压缩后要留在 50 MiB 以内，
超过约 50 MiB 时 MTK 的 bootloader 会加载失败，机器一屏重启。
"""
import hashlib
import os
import shutil
import struct
import subprocess
import sys
import tempfile

PAGE = 4096
HEADER_SIZE = 2128
ENTRY_SIZE = 108
NAME_SIZE = 32

# 原厂镜像里各段的位置（daumier，小米 MTK 定制布局）：
# header(2128) → pad → ramdisk → pad → dtb → pad → table → pad → bootconfig
# 表项字段在 v4 头的尾部：header_size@2096, dtb_size@2100, dtb_addr@2104,
# table_size@2112, entry_num@2116, entry_size@2120, bootconfig_size@2124


def aligned(n, page=PAGE):
    return (n + page - 1) // page * page


def u32_at(b, at):
    return struct.unpack_from('<I', b, at)[0]


def u64_at(b, at):
    return struct.unpack_from('<Q', b, at)[0]


def read_vendor_boot(path):
    b = open(path, 'rb').read()
    assert b[:8] == b'VNDRBOOT', 'not a vendor_boot image'
    assert u32_at(b, 8) == 4, 'header version is not 4'
    page = u32_at(b, 12)
    vrs = u32_at(b, 24)
    header_size = u32_at(b, 2096)
    dtb_size = u32_at(b, 2100)
    dtb_addr = u64_at(b, 2104)
    table_size = u32_at(b, 2112)
    entry_num = u32_at(b, 2116)
    entry_size = u32_at(b, 2120)
    bootconfig_size = u32_at(b, 2124)
    assert header_size == HEADER_SIZE, f'header_size {header_size}'
    assert entry_size == ENTRY_SIZE, f'entry_size {entry_size}'

    ramdisk_at = aligned(HEADER_SIZE, page)
    ramdisk = b[ramdisk_at:ramdisk_at + vrs]

    dtb_at = aligned(ramdisk_at + vrs, page)
    dtb = b[dtb_at:dtb_at + dtb_size]

    table_at = aligned(dtb_at + dtb_size, page)
    table = b[table_at:table_at + table_size]

    bootconfig_at = aligned(table_at + table_size, page)
    bootconfig = b[bootconfig_at:bootconfig_at + bootconfig_size]

    return {
        'header': b[:HEADER_SIZE],
        'page': page,
        'vrs': vrs,
        'ramdisk': ramdisk,
        'dtb': dtb,
        'dtb_addr': dtb_addr,
        'table': table,
        'entry_num': entry_num,
        'bootconfig': bootconfig,
        'total': len(b),
    }


def lz4_decompress(data):
    p = subprocess.run(['lz4', '-d', '-c'], input=data, capture_output=True, check=True)
    return p.stdout


def lz4_compress(data):
    # legacy 帧（-l），内核的 initramfs 解包器只认这个
    p = subprocess.run(['lz4', '-l', '-12', '--favor-decSpeed', '-c'], input=data, capture_output=True, check=True)
    return p.stdout


def build(src_img, out_img, skyward_bin, system_init, config, font, mono, mono_license,
          extra_modules=(), extra_libs=(), isolated_libs=False, manager_bin=None,
          overlay_dir=None, overlay_paths=(), overlay_skip=(), apex_libs=(),
          system_libs=()):
    """isolated_libs: 把 extra_libs 放进 system/lib64/binderlibs 而不是
    system/lib64，只在 servicemanager.rc 里给它自己加 LD_LIBRARY_PATH。
    init、adbd、hwservicemanager 都用 libc++，换掉全局那份会让它们起不来。

    apex_libs: 从系统分区的 apex 目录里拷进来的库（比如
    android.hardware.security.keymint-V1-ndk_platform.so），放进
    system/lib64 让 keymint/gatekeeper 这类 HAL 能链接到。

    system_libs: 从系统分区的 system/lib64 里拷进来的库，放进
    system/lib64（非 binderlibs），供没有 LD_LIBRARY_PATH 的 HAL 服务
    用（比如 keymint 需要的 libbinder_ndk.so）。"""
    vb = read_vendor_boot(src_img)
    print(f'原厂 ramdisk: {vb["vrs"]} 字节, dtb: {len(vb["dtb"])} 字节, '
          f'表项: {vb["entry_num"]} 个')

    cpio = lz4_decompress(vb['ramdisk'])
    work = tempfile.mkdtemp(prefix='skyward-daumier-')
    try:
        subprocess.run(['cpio', '-idm', '--no-absolute-filenames'],
                       input=cpio, cwd=work, capture_output=True, check=True)

        # 换掉 recovery 二进制
        rec = os.path.join(work, 'system/bin/recovery')
        os.makedirs(os.path.dirname(rec), exist_ok=True)
        shutil.copyfile(skyward_bin, rec)
        os.chmod(rec, 0o755)

        # Skyward 自己的文件
        sk = os.path.join(work, 'skyward')
        os.makedirs(os.path.join(sk, 'run'), exist_ok=True)
        shutil.copyfile(config, os.path.join(sk, 'device.toml'))
        os.chmod(os.path.join(sk, 'device.toml'), 0o644)
        shutil.copyfile(system_init, os.path.join(sk, 'system-init'))
        os.chmod(os.path.join(sk, 'system-init'), 0o755)
        shutil.copyfile(font, os.path.join(sk, 'MiSansVF.ttf'))
        os.chmod(os.path.join(sk, 'MiSansVF.ttf'), 0o644)
        shutil.copyfile(mono, os.path.join(sk, 'KirkMono-Regular.ttf'))
        shutil.copyfile(mono_license, os.path.join(sk, 'KirkMono-OFL.txt'))

        # 额外的内核模块（原厂 recovery 的 modules.load.recovery 里没有、
        # 但 Skyward 的 [modules] load 要用的，比如 haptic.ko）
        mods_dir = os.path.join(work, 'lib/modules')
        os.makedirs(mods_dir, exist_ok=True)
        for src in extra_modules:
            shutil.copyfile(src, os.path.join(mods_dir, os.path.basename(src)))

        # 额外的运行库。servicemanager 要的新版 libbinder/libvintf 以及和它们
        # 配套的 libc++、bionic，原厂 recovery 里都没有（它不用 binder）。
        libs_rel = 'system/lib64/binderlibs' if isolated_libs else 'system/lib64'
        libs_dir = os.path.join(work, libs_rel)
        os.makedirs(libs_dir, exist_ok=True)
        for src in extra_libs:
            dst = os.path.join(libs_dir, os.path.basename(src))
            shutil.copyfile(src, dst)
            os.chmod(dst, 0o644)
            print(f'  {"隔离加入" if isolated_libs else "换入"} {os.path.basename(src)}')

        if isolated_libs:
            # 只给 servicemanager 指过去；init/adbd 仍用 system/lib64 里的旧库。
            #
            # init 的 `env` 指令在这台机器上没能把 LD_LIBRARY_PATH 传下去
            # （手动带它跑同一个二进制就正常），所以改用 shell 包装：脚本
            # 自己设好环境再 exec 真身，run 的还是同一个 pid。
            real = os.path.join(work, 'system/bin/servicemanager.real')
            shutil.move(os.path.join(work, 'system/bin/servicemanager'), real)
            if manager_bin:
                # 用系统分区那份 servicemanager：它和系统分区的 libbinder 是
                # 同一套构建，ramdisk 里那份是精简过的另一版。
                shutil.copyfile(manager_bin, real)
                print(f'  servicemanager 真身换成 {os.path.basename(manager_bin)}')
            os.chmod(real, 0o755)
            wrapper = os.path.join(work, 'system/bin/servicemanager')
            with open(wrapper, 'w') as f:
                f.write('#!/system/bin/sh\n')
                f.write('echo "<6>skyward: servicemanager wrapper up" > /dev/kmsg\n')
                f.write(f'LD_LIBRARY_PATH=/{libs_rel}\n')
                f.write(f'export LD_LIBRARY_PATH\n')
                f.write('exec /system/bin/servicemanager.real "$@"\n')
            os.chmod(wrapper, 0o755)
            print(f'  servicemanager 换成包装脚本，指向 /{libs_rel}')
            # 这个 init 不认 service 块里的 env（会报 Invalid keyword），
            # 所以只靠包装脚本设环境，rc 不动。

        # 去掉这两个服务的 critical：init 见 critical 服务反复退出会重启
        # 整台设备（4 分钟内 4 次），屏幕就黑掉、机器反复重启，最后掉进
        # fastboot。recovery 里少了它们只是读不了加密的 data，远好过重启。
        for name in ('servicemanager', 'hwservicemanager'):
            rc = os.path.join(work, f'system/etc/init/{name}.rc')
            if not os.path.exists(rc):
                continue
            lines = open(rc).read().split('\n')
            kept = [l for l in lines if l.strip() != 'critical']
            if len(kept) != len(lines):
                open(rc, 'w').write('\n'.join(kept))
                print(f'  {name}.rc 去掉 critical')

        # 原厂 recovery 用不到的大件，拿掉给字体腾地方
        for junk in ['res/images', 'system/bin/update_engine_sideload']:
            p = os.path.join(work, junk)
            if os.path.isdir(p):
                shutil.rmtree(p)
            elif os.path.exists(p):
                os.remove(p)

        # 把一份现成的 overlay（TWRP 设备树里的 recovery/root 就是）拷进去。
        # 原厂 recovery 不跑任何 HAL，解密要用的 keymint/gatekeeper、TEE 守护
        # 进程和它们的库都是 TWRP 后来加的，这里照搬同一套。
        if overlay_dir and overlay_paths:
            copied = 0
            skip = set(overlay_skip)
            for rel in overlay_paths:
                src = os.path.join(overlay_dir, rel)
                if not os.path.exists(src):
                    continue
                for root_, dirs, files in os.walk(src):
                    for f in files:
                        full = os.path.join(root_, f)
                        relf = os.path.relpath(full, overlay_dir)
                        if relf in skip or any(relf.startswith(x + '/') for x in skip):
                            continue
                        dst = os.path.join(work, relf)
                        os.makedirs(os.path.dirname(dst), exist_ok=True)
                        shutil.copyfile(full, dst)
                        mode = os.stat(full).st_mode & 0o777
                        # TWRP 设备树里的可执行文件常丢失 x 位，强制加上：
                        # 库、配置、资源不需要；没有扩展名的二进制（如
                        # android.hardware.security.keymint@1.0-service.beanpod）
                        # 需要 0o755。
                        if '.' not in os.path.basename(dst) or os.path.basename(dst).endswith('.service'):
                            mode |= 0o111
                        os.chmod(dst, mode)
                        copied += 1
            print(f'  overlay 拷入 {copied} 个文件')

        # 系统分区 apex 里的库（比如 keymint 的 V1 ndk platform 库），原厂
        # recovery 没有，HAL 服务起不来。放进 system/lib64 让链接器找到。
        for src in apex_libs:
            dst = os.path.join(work, 'system/lib64', os.path.basename(src))
            shutil.copyfile(src, dst)
            os.chmod(dst, 0o644)
            print(f'  apex 库 {os.path.basename(src)}')

        # system_libs 放进 system/lib64（非 binderlibs），供没有
        # LD_LIBRARY_PATH 的 HAL 服务用。
        for src in system_libs:
            dst = os.path.join(work, 'system/lib64', os.path.basename(src))
            shutil.copyfile(src, dst)
            os.chmod(dst, 0o644)
            print(f'  system 库 {os.path.basename(src)}')

        # 重新打包
        listing = subprocess.run(['find', '.', '-print0'], cwd=work,
                                 capture_output=True, check=True).stdout
        new_cpio = subprocess.run(['cpio', '-o', '-H', 'newc', '--null', '--quiet'],
                                  input=listing, cwd=work,
                                  capture_output=True, check=True).stdout
    finally:
        shutil.rmtree(work, ignore_errors=True)

    ramdisk = lz4_compress(new_cpio)
    print(f'新 ramdisk: {len(ramdisk)} 字节 ({len(ramdisk)/1024/1024:.1f} MB)')
    if len(ramdisk) > 50 * 1024 * 1024:
        print(f'  !! 超过 50 MiB，MTK bootloader 会加载失败', file=sys.stderr)

    # 按真机布局摆：header → ramdisk → dtb → table → bootconfig
    page = vb['page']
    total = vb['total']
    img = bytearray(total)

    header = bytearray(vb['header'])
    struct.pack_into('<I', header, 24, len(ramdisk))
    struct.pack_into('<I', header, 2100, len(vb['dtb']))
    struct.pack_into('<I', header, 2112, len(vb['table']))
    img[0:HEADER_SIZE] = header

    at = aligned(HEADER_SIZE, page)
    img[at:at + len(ramdisk)] = ramdisk
    at = aligned(at + len(ramdisk), page)

    img[at:at + len(vb['dtb'])] = vb['dtb']
    at = aligned(at + len(vb['dtb']), page)

    # 表项里的 size 跟着新 ramdisk 走；表是原厂那份，只改第一条的 size
    table = bytearray(vb['table'])
    if vb['entry_num'] >= 1:
        struct.pack_into('<I', table, 0, len(ramdisk))
    img[at:at + len(table)] = table
    at = aligned(at + len(table), page)

    img[at:at + len(vb['bootconfig'])] = vb['bootconfig']

    # 无签名的 AVB footer
    fo = total - 64
    img[fo:fo + 4] = b'AVBf'
    struct.pack_into('>I', img, fo + 4, 1)
    struct.pack_into('>I', img, fo + 8, 0)
    struct.pack_into('>Q', img, fo + 12, 0)
    struct.pack_into('>Q', img, fo + 20, total - 64)
    img[fo + 28:fo + 60] = hashlib.sha256(bytes(img[:fo])).digest()

    open(out_img, 'wb').write(img)
    print(f'已写出 {out_img} ({len(img)} 字节)')


if __name__ == '__main__':
    if len(sys.argv) != 3:
        print(__doc__)
        sys.exit(1)
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    sky = os.path.join(root, 'skyward')
    build(
        src_img=sys.argv[1],
        out_img=sys.argv[2],
        skyward_bin=os.path.join(sky, 'target/aarch64-linux-android/release/skyward'),
        system_init=os.path.join(sky, 'target/system-init/aarch64-linux-android/release/system-init'),
        config=os.path.join(sky, 'devices/daumier.toml'),
        font=os.path.join(root, 'work/MiSansVF-subset.ttf'),
        mono=os.path.join(sky, 'resources/fonts/KirkMono-Regular.ttf'),
        mono_license=os.path.join(sky, 'resources/fonts/KirkMono-OFL.txt'),
        extra_modules=[os.path.join(root, 'work/haptic.ko')],
        extra_libs=[
            os.path.join(root, 'work/libbinder.so'),
            os.path.join(root, 'work/libvintf.so'),
            os.path.join(root, 'work/libapexsupport.so'),
            os.path.join(root, 'work/libvndksupport.so'),
            os.path.join(root, 'work/libdl_android.so'),
            os.path.join(root, 'work/libc++.so'),
            os.path.join(root, 'work/libbase.so'),
            os.path.join(root, 'work/libutils.so'),
            os.path.join(root, 'work/liblog.so'),
            os.path.join(root, 'work/libcutils.so'),
            os.path.join(root, 'work/libselinux.so'),
            os.path.join(root, 'work/libz.so'),
            os.path.join(root, 'work/libtinyxml2.so'),
            os.path.join(root, 'work/libc.so'),
            os.path.join(root, 'work/libm.so'),
            os.path.join(root, 'work/libdl.so'),
        ],
        isolated_libs=True,
    )
