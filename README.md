# Skyward Recovery 适配：Xiaomi 12 Pro Dimensity (daumier)

> **当前状态：v58 已导致设备无限重启，无法进入 recovery/fastboot。**  
> **恢复方法：** `fastboot flash vendor_boot vendor_boot_orgin.img` 或刷回 v55（最后一个已验证可进入 recovery 的版本）。  
> **测试协议（必须遵守）：** `fastboot flash` → `fastboot reboot`（验证系统）→ `adb reboot recovery`。**绝对不要**先执行 `fastboot reboot recovery`。

---

## 1. 概述

将 Rust 编写的 **Skyward recovery** 适配到 **Xiaomi 12 Pro Dimensity (daumier, MediaTek Dimensity 9000+ / mt6983)**。

设备特点：
- recovery ramdisk 位于 `vendor_boot`，没有独立的 recovery 分区
- AB slot 设备 (`md1img_a` 等)
- vendor 为 erofs，persist 为 ext4
- TEE 为联发科 beanpod (`ro.hardware.gatekeeper=beanpod`)

---

## 2. 构建环境

| 项目 | 路径/版本 |
|------|----------|
| Rust 工具链 | `/home/setsuneko/DSH-Workgroup/BakaBuildPlafrom/ACK-6.12/prebuilts/rust/linux-x86/1.83.0/bin` (Rust 1.83.0-dev) |
| NDK | r26, `aarch64-linux-android30-clang` |
| compiler-rt | `libclang_rt.builtins-aarch64-android.a` |
| 目标三元组 | `aarch64-linux-android` |
| 编译模式 | `--release` |
| RUSTFLAGS | `-C target-feature=+crt-static -C link-arg=<libclang_rt...a>` |

---

## 3. 核心代码修改

### 3.1 设备配置 `skyward/devices/daumier.toml`

- `[device]` codename daumier, brand Xiaomi, model "Xiaomi 12 Pro Dimensity", `ab = true`, `os_version_prop = "ro.mi.os.version.incremental"`
- `[display]` 1440×3200, density 560
- `[power] suspend = false`（MTK 从 mem 挂起后按键唤不醒，只关背光不挂起内核）
- `[modules] sources = ["vendor_boot", "vendor_dlkm", "vendor"]`, `load = ["fts_touch_spi", "haptic"]`
- `[touch] writes = [{ path = "/sys/class/touch/touch_dev/enable_touch_raw", value = "0" }]`
- `[haptics] resonance = "/sys/devices/platform/11d00000.i2c/i2c-1/1-005a/f0"`, `strength = { lightest = 0.5, strongest = 1.0 }`
- `[partitions] mounted = ["persist"]`
- `[firmware] partition = "md1img"`（后发现 md1img 是 MTK 固件容器，非普通文件系统，此项未生效）
- `[service]` 配置：init.kernel.post_boot.sh（后移除，daumier 无此脚本）、qseecomd（后移除，高通专用）、keymint-service-qti（后改为 beanpod）、boot@1.2-service

### 3.2 构建脚本 `tools/build_daumier.py`

`build(src_img, out_img, skyward_bin, system_init, config, font, mono, mono_license, extra_modules=(), extra_libs=(), isolated_libs=False, manager_bin=None, overlay_dir=None, overlay_paths=(), overlay_skip=(), apex_libs=(), system_libs=())`

处理流程：
1. 从 stock `vendor_boot` 提取 ramdisk（LZ4 legacy 帧 + newc cpio）
2. 替换 `system/bin/recovery` 为 skyward 二进制
3. 加入 `skyward/{device.toml,system-init,MiSansVF.ttf,KirkMono-Regular.ttf,KirkMono-OFL.txt,run/}`
4. 加入 `extra_modules` 到 `lib/modules/`
5. 加入 `extra_libs` 到 `system/lib64/` 或 `system/lib64/binderlibs/`（`isolated_libs=True` 时）
6. 给 servicemanager 包装脚本（init 不认 `env` 指令，需脚本内 `export LD_LIBRARY_PATH`）
7. 去掉 `servicemanager.rc` / `hwservicemanager.rc` 中的 `critical`（防止 init 因服务反复崩溃而重启整台设备）
8. 移除 `res/images`（11 MB）和 `system/bin/update_engine_sideload`（2.2 MB）腾出空间
9. 加入 TWRP 设备树 `recovery/root` overlay（HAL 二进制、库、vintf 清单等）
10. 加入 apex 与 system 库到 `system/lib64`
11. 重新打包 cpio + LZ4 legacy，按 `header → ramdisk → dtb → table → bootconfig` 布局，追加无签名 AVB footer

### 3.3 Skyward 代码修改

| 文件 | 修改内容 |
|------|---------|
| `crates/skyward-bootimg/src/vendor.rs` | 修复 vendor_boot 解析顺序（ramdisk→dtb→table），修复 header 偏移 2096/2100/2104/2112/2116/2120，`recovery()` 回退到索引 0 |
| `crates/skyward-bootimg/src/ramdisk.rs` | `decode()` 支持 LZ4 legacy (`0x184C2102`)、LZ4 标准帧 (`0x184D2C40`)、raw newc cpio；新增 `decompress_any()` |
| `crates/skyward-block/src/fstab.rs` | `device()` 自动探测 `_a`/`_b` slot 后缀；`mount()` 对 `filesystem == "emmc"` 走 `mount_ro()`（erofs/ext4/f2fs 自动探测） |
| `crates/skyward-sys/src/binderfs.rs` | 新增 `prepare()`：raw `libc::mount` 挂载 binderfs，symlink binder/hwbinder/vndbinder 到 `/dev`，chmod 666 |
| `crates/skyward/src/main.rs` | `binderfs::prepare()` 按配置 `cfg.binder.prepare` 决定是否执行；服务启动失败改为只记日志不中断；`publish_descriptions` 失败同样只记日志 |
| `crates/skyward/src/ui.rs` | MTK backlight 回退到 `/sys/class/leds/lcd-backlight`；`normal_max()` 无 `msm_drm` 参数时返回 `max`；haptics 失败非致命；`!cfg.power.suspend` 时跳过 `surface.rest()`/`turn_off()`；加入每 5 秒心跳日志 `alive X.Xs` |
| `crates/skyward/src/secure.rs` | `servicemanager` 没跑时用 `ctl.start`，跑了时用 `ctl.restart`；`directory_running()` 同时接受 `/system/bin/servicemanager` 和 `/system/bin/servicemanager.real` |
| `crates/skyward-config/src/lib.rs` | 新增 `Power { suspend: bool }` 和 `Binder { prepare: bool }` 配置项 |
| `crates/skyward-binder/src/parcel.rs` | 新增 `call_classic()`（1 int + token）和 `call_bare()`（仅 token） |
| `crates/skyward-binder/src/service.rs` | `find()` 按新格式→classic→bare 三种头格式回退；新增 `probe()` 和 `describe()` 诊断函数 |

---

## 4. 关键版本演进

| 版本 | 大小 | 主要变更 | 状态 |
|------|------|---------|------|
| v20 | ~43.9 MB | 稳定基线（屏幕、触摸、振动、不睡死） | ✅ 稳定 |
| v25 | ~43.9 MB | v20 + fstab 修复，persist 挂载 | ✅ 稳定 |
| v27 | ~45.5 MB | 16 个隔离库 + binderlibs + LD_LIBRARY_PATH | 未测 |
| v28 | ~45.5 MB | 去掉 servicemanager/hwservicemanager 的 `critical` | ✅ 解决自动重启 |
| v29 | ~45.5 MB | 加入每 5 秒心跳日志 `alive X.Xs` | 诊断用 |
| v30 | ~43.0 MB | 干净基线（去掉 binder，去库，去 overlay） | ✅ 稳定 |
| v31 | ~43.0 MB | v30 + `binder.prepare = true` | ✅ binderfs 无害 |
| v32 | ~45.5 MB | v31 + 隔离库 + `LD_LIBRARY_PATH` | ⚠️ servicemanager 仍不启动 |
| v33 | ~45.5 MB | `ctl.start` 启动 servicemanager；移除 post_boot 脚本；服务失败容错 | ⚠️ servicemanager 仍秒退 |
| v34 | ~45.5 MB | servicemanager 包装脚本（init 不认 `env` 指令） | ✅ servicemanager 启动 |
| v35 | ~45.5 MB | Skyward 接受 `servicemanager.real` 进程名 | ⚠️ 10 秒超时，publish 失败 |
| v36 | ~45.5 MB | 双格式 binder 头；HAL 服务名改为 beanpod | ⚠️ `BAD_TYPE` |
| v37 | ~45.5 MB | 系统版 servicemanager（137KB 完整版 vs ramdisk 67KB 精简版） | ⚠️ 缺 libperfetto_c.so |
| v38 | ~46.0 MB | 加 `libperfetto_c.so` | ⚠️ 仍 `BAD_TYPE` |
| v39 | ~46.0 MB | 三种调用头格式探针 | ⚠️ 全部 `BAD_TYPE` |
| v40 | ~46.0 MB | 接口名诊断（servicemanager 自报 `"android.os.IServiceManager"`） | 接口名一致 |
| v41 | ~46.0 MB | 诊断移到超时分支 | 接口名一致 |
| v42 | ~46.0 MB | 事务码探针（code 1-12 全部 `BAD_TYPE`） | 不是事务码问题 |
| v43 | ~46.0 MB | 六种 token 排布探针 | 全部 `BAD_TYPE` |
| v44 | ~46.0 MB | 服务端原始 60 字节 token | 仍 `BAD_TYPE` |
| v45 | ~46.3 MB | TWRP HAL overlay（keymint/gatekeeper/teei/库/vintf），拷贝 29 文件 | keymint 开始启动 |
| v46 | ~46.3 MB | 加 `keymint-V1-ndk_platform.so` | keymint 缺 sharedsecret |
| v47 | ~46.3 MB | 加 `sharedsecret-V1-ndk_platform.so` | keymint 缺 secureclock |
| v48 | ~46.3 MB | 加 `secureclock-V1-ndk_platform.so` | keymint 权限不足（无 x 位） |
| v49 | ~46.3 MB | 修复 overlay 二进制文件权限（强制加 x 位） | keymint 缺 libbinder_ndk.so |
| v50 | ~46.4 MB | 加 `libbinder_ndk.so` 到 system_libs | keymint 缺 libbinder.so |
| v51 | ~46.8 MB | 加 `libbinder.so` 到 system_libs | keymint 缺 libapexsupport.so |
| v52 | ~46.9 MB | 加 `libapexsupport.so` 到 system_libs | keymint 缺 libvndksupport.so |
| v53 | ~46.9 MB | 加 `libvndksupport.so` 到 system_libs | keymint 缺 libdl_android.so |
| v54 | ~46.9 MB | 加 `libdl_android.so` 到 system_libs | keymint 缺 libc++ 符号 |
| v55 | ~47.1 MB | 加 `libc++.so` 到 system_libs | ✅ 最后一个能进 recovery 的版本 |
| v56 | ~47.1 MB | 使用系统分区的 libbinder.so | ❌ 缺 String16 符号 |
| v57 | ~47.1 MB | 加 `libutils.so` 到 system_libs | ❌ 缺 memset_explicit |
| v58 | ~47.2 MB | 加系统分区 `libc.so` 到 system_libs | ❌ **设备无限重启，无法进 recovery/fastboot** |

---

## 5. 关键技术问题与解决方案

### 5.1 自动重启进 fastboot（已解决）

**原因**：`servicemanager.rc` 中有 `critical` 服务属性。AOSP init 规则：`critical` 服务在 4 分钟内崩溃 4 次，init 直接 `reboot()`。Skyward 反复尝试重启 servicemanager，导致 init 重启整台设备，屏幕黑掉，最后掉进 fastboot。

**修复**：
1. 从 `servicemanager.rc` 和 `hwservicemanager.rc` 中去掉独立的 `critical` 行（保留 `shutdown critical`，含义不同，无害）
2. Skyward 只在 servicemanager 本来就在跑时才 `ctl.restart`，没跑时用 `ctl.start`

### 5.2 servicemanager 不启动（已解决）

**原因**：
1. 该机型的 init **不支持** service 块中的 `env` 指令（报 `Invalid keyword 'env'`），所以 `LD_LIBRARY_PATH` 没传下去
2. `servicemanager` 属于 `class core animation`，而 init 只执行 `class_start default`，不会自动启动它
3. ramdisk 里的 servicemanager 是**精简版**（67KB），系统分区的是**完整版**（137KB），两者不是同一套构建，导致 AIDL 接口查询返回 `BAD_TYPE`

**修复**：
1. 给 servicemanager 做**包装脚本**：脚本内 `export LD_LIBRARY_PATH=/system/lib64/binderlibs`，再 `exec /system/bin/servicemanager.real`
2. 用 `ctl.start` 而非 `ctl.restart` 启动它
3. Skyward 同时接受 `/system/bin/servicemanager` 和 `/system/bin/servicemanager.real` 两个进程名
4. 用系统分区的完整版 servicemanager 替换 ramdisk 里的精简版

### 5.3 binder BAD_TYPE（未解决）

**现象**：Skyward 向 servicemanager 发 `check_service` 查询 keymint，返回 `-2147483647`（`BAD_TYPE`）。

**已排除**：
- 接口名错误：servicemanager 自报 `"android.os.IServiceManager"`，与 token 一致
- 事务码错误：code 1~12 全部 `BAD_TYPE`
- 编码问题：连服务端自己产出的 60 字节原始 token 当头再发，仍 `BAD_TYPE`
- 服务端不存在：`_NTF` (INTERFACE_TRANSACTION) 事务成功，说明 handle 0 确实是 servicemanager

**推测**：Skyward 是为 Android 16/17 编写的 binder 客户端，与 Android 12 的 `libbinder`/`servicemanager` 在 AIDL 协议细节上存在深层不兼容（`Status` 头处理、`String16` 编码、stable ABI 版本化等）。本机无 AOSP `frameworks/native` 源码，无法逐字节核对。

**影响**：servicemanager 能跑，keymint 能注册，但 Skyward 查询 `IKeyMintDevice/default` 时被拒，data 分区解密无法通过 AIDL keymint 完成。

### 5.4 keymint 缺库链（已解决）

原厂 recovery 不跑任何 HAL。TWRP 设备树 `recovery/root` 里额外带了 keymint/gatekeeper/teei 等 HAL，逐个拉库：

1. `keymint@1.0-service.beanpod` → 缺 `keymint-V1-ndk_platform.so`
2. → 缺 `sharedsecret-V1-ndk_platform.so`
3. → 缺 `secureclock-V1-ndk_platform.so`
4. → 文件无执行权限（overlay 保留了 TWRP 设备树的权限，需强制加 `0o111`）
5. → 缺 `libbinder_ndk.so`、`libbinder.so`、`libapexsupport.so`、`libvndksupport.so`、`libdl_android.so`、`libc++.so`、`libutils.so`、`libc.so`

这些库从系统分区 `/mnt/system/system/lib64/` 和 `/apex/com.android.vndk.v31/lib64/` pull 到本地，放入 `system_libs`（非 binderlibs，因为 keymint 没有 `LD_LIBRARY_PATH`）。

### 5.5 文件权限

overlay 拷贝时保留了 TWRP 设备树文件的原始权限，`android.hardware.security.keymint@1.0-service.beanpod` 是 `-rw-rw-r--`，无执行位。修复：overlay 文件若无扩展名或以 `.service` 结尾，强制加 `0o111`。

### 5.6 ramdisk 大小上限

MTK bootloader 对 vendor_boot ramdisk 压缩后大小有上限，**约 50 MiB**。超过会导致“一屏重启”。当前 v55~v58 都是 47.1~47.2 MB，安全但接近上限。TA 文件（21 个，13 MB）未放入 ramdisk，因为正常系统的 `/vendor/thh/ta` 里本来就有，且已挂载 `/vendor`。

---

## 6. 当前状态（v58 已 brick）

**v58 引入了系统分区的 `libc.so`、`libbinder.so`、`libutils.so` 等全局系统库到 `system/lib64/`**，导致：
- 设备无限重启
- 无法进入 recovery
- 无法进入 fastboot（volume-down 失效）
- adb 也连不上

**恢复方法**：
```bash
# 在能进入 system 的设备上执行
adb reboot bootloader

# 设备进入 fastboot 后
fastboot flash vendor_boot vendor_boot_orgin.img
# 或刷回最后一个已验证可进入 recovery 的版本
fastboot flash vendor_boot skyward-daumier-v55.img

fastboot reboot
```

**教训**：不要在 recovery ramdisk 里放全局系统库（`libc.so`、`libm.so`、`libdl.so`、`libc++.so` 等）。init、adbd、hwservicemanager 都依赖这些库，替换会导致系统无法启动。隔离库只能放在 `binderlibs` 并仅供 servicemanager 使用。

---

## 7. 测试协议与安全警告

### 测试顺序（必须遵守）

1. `fastboot flash vendor_boot 图`
2. `fastboot reboot` —— 验证系统正常启动
3. `adb reboot recovery` —— 进入 recovery 测试

**绝对不要**先执行 `fastboot reboot recovery`。daumier 是 MTK 设备，如果 recovery 无法进入，设备会循环重启，且 `volume-down` 无法进入 fastboot，fastboot 变得不可达，只能通过 BROM 刷机（曾花费 ¥9.5 解锁 BROM 权限）。

### 其他风险点

- **低电量**：recovery 耗电快，电量过低时 MTK 会强制关机或进入异常状态，看起来像“自动重启进 fastboot”。测试前请充到 50% 以上。
- **多次刷机**：v14 曾因一次性做 3 个改动（haptic.ko + fstab 编辑 + binder 服务）导致 brick，每次只改一个变量，验证后再组合。
- **md1img 固件**：daumier 的 `md1img_a` 是 MTK 固件容器，不是 erofs/ext4/f2fs，无法作为普通文件系统挂载，此问题未解决但不影响 core 功能。

---

## 8. 文件清单

### 源码
- `skyward/devices/daumier.toml` — 设备配置
- `tools/build_daumier.py` — 一句话镜像构建脚本
- `tools/subset_font.py` — MiSansVF TTF 子集化（修复了 `numberOfHMetrics == numGlyphs` 的 hmtx Bug）
- `tools/capture.sh` — adb 自动抓日志脚本
- `skyward/crates/skyward-bootimg/src/vendor.rs` — VendorBoot 解析/打包
- `skyward/crates/skyward-bootimg/src/ramdisk.rs` — ramdisk 解压/压缩
- `skyward/crates/skyward-block/src/fstab.rs` — fstab 自动探测与挂载
- `skyward/crates/skyward-sys/src/binderfs.rs` — binderfs 挂载与节点创建
- `skyward/crates/skyward/src/main.rs` — 入口与服务编排
- `skyward/crates/skyward/src/ui.rs` — UI、背光、振动、熄屏逻辑
- `skyward/crates/skyward/src/secure.rs` — servicemanager/keymint 交互
- `skyward/crates/skyward-config/src/lib.rs` — 配置结构体（Power, Binder）
- `skyward/crates/skyward-pack/src/main.rs` — vendor-boot 打包命令
- `skyward/crates/skyward-binder/src/parcel.rs` — binder Parcel 构造（新增 call_classic/call_bare）
- `skyward/crates/skyward-binder/src/service.rs` — binder 服务查询（新增 probe/describe）

### 构建输入（work/ 目录）
- `vendor_boot_orgin.img` — stock vendor_boot（64 MB，ramdisk 44,321,709 字节）
- `haptic.ko` — AW8697 振动驱动
- `libbinder.so`, `libvintf.so`, `libapexsupport.so`, `libvndksupport.so`, `libdl_android.so`, `libc++.so`, `libbase.so`, `libutils.so`, `liblog.so`, `libcutils.so`, `libselinux.so`, `libz.so`, `libtinyxml2.so`, `libc.so`, `libm.so`, `libdl.so` — 隔离库（binderlibs）
- `MiSansVF-subset.ttf` — 完整 CJK 字体（28,851 字符，8,749,668 字节）
- `apex/` — 系统分区拉取的库（keymint-V1-ndk_platform.so, sharedsecret-V1-ndk_platform.so, secureclock-V1-ndk_platform.so, libbinder_ndk.so, libbinder.so, libutils.so, libc.so）

### 参考设备树
- `twrptree-daumier/` — TWRP 设备树，提供 HAL overlay（keymint/gatekeeper/teei/库/vintf 清单/thh TA）

---

## 9. 教训与建议

1. **不要在 recovery 里放全局系统库**：`libc.so`、`libm.so`、`libdl.so`、`libc++.so` 等被 init/adbd/hwservicemanager 依赖，替换会导致系统无法启动。隔离库只能放在 `binderlibs` 并仅供特定服务使用。
2. **每次只改一个变量**：v14 的多改动 brick 是惨痛教训。v20/v25 是稳定基线，后续改动应基于它们。
3. **TWRP 的 recovery/root 是宝贵的 HAL 来源**：原厂 recovery 不跑任何 HAL，解密需要的 keymint/gatekeeper/teei 等全在 TWRP 设备树里。
4. **MTK 的 init 有特殊性**：不支持 `env` 指令，`critical` 服务会导致整机重启，backlight 路径是 `/sys/class/leds/lcd-backlight` 而非 `/sys/class/backlight`。
5. **binder BAD_TYPE 是深层协议不兼容**：Skyward 面向 Android 16/17，Android 12 的 binder 客户端协议细节差异导致 AIDL 查询失败，这可能是解密无法完全打通的根本原因，需要 AOSP 源码对照才能进一步修复。
6. **测试前请充电**：低电量可能被误判为系统崩溃。
