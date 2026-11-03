# OPD2101 设备树（准备阶段）

> **放置位置**：本目录内容 = LineageOS 源码树中的 `device/oppo/opd2101/`
> （即仓库根直接对应该路径，clone 到 `<lineage>/device/oppo/opd2101` 即可 `lunch lineage_opd2101-userdebug`）

OPPO Pad —— 型号 **OPD2101**，内部代号 **OP5223** / 项目名 **oslo**，项目号 **21027**
- SoC：Qualcomm Snapdragon 870 / SM8250（kona v2.1）
- 原厂系统：ColorOS **V14.0.0**，Android **14**（SDK 34，`UKQ1.230924.001`）
- 内核：**4.19.157-perf+**，boot header **v2**，dtb 追加在 boot.img 内（522,914 B）
- 屏幕：10.95" 2560×1600 120Hz（BOE + Novatek NT36523，面板与触摸同 IC）
- 分区：**A-only**，super 动态分区 15 个，全部 **EROFS(LZ4)**

> 所有数值来自对 `boot.img / dtbo.img / super.img` 的实测解析。
> 分析报告：`docs/OPD2101-设备树准备报告.md`；HAL 清单：`docs/HAL清单.md`
> 版本矩阵与风险：`docs/版本矩阵与风险.md`；刷机与 AVB：`docs/刷机与AVB方案.md`

## 内容

| 文件 | 说明 |
|---|---|
| `BoardConfig.mk` | 平台、分区大小、EROFS、header v2、AVB、实测 cmdline |
| `device.mk` | 产品配置（动态分区、平板特性、HAL 说明、属性） |
| `lineage_opd2101.mk` | 产品定义（品牌/型号/指纹） |
| `AndroidProducts.mk`, `vendorsetup.sh` | lunch 入口 |
| `proprietary-files.txt` | vendor / odm / system_ext / product：**6,902 条** = 6,846 个文件 + 56 组符号链接（覆盖 7,129 个原始条目） |
| `proprietary-files-system.txt` | system 分区候选 **3,114 条**（需人工剔除 AOSP 文件） |
| `my_partitions/proprietary-files-my.txt` | my_* 分区 **3,297** 条（默认保留原厂分区） |
| `rootdir/etc/fstab.qcom`, `oplus.fstab` | 从 ramdisk 取出的原厂 fstab |
| `system.prop`, `odm.prop` | 原厂属性 |
| `configs/permissions/privapp-permissions-oppo.xml` | 特权权限白名单（占位） |
| `configs/avb/` | 自签 RSA-2048 私钥 + 520 字节 AVB 公钥（替换原厂 `oplus_avb.pubkey`） |
| `extract-files.py`, `setup-makefiles.py` | **lineage-23 的 Python 版 extract-utils 入口** |

## 目标版本：lineage-23（Android 16）

lineage-23 起 `tools/extract-utils` 由 shell 重写为 Python 包（`extract_utils/*.py`），
设备树的入口变成 `extract-files.py` / `setup-makefiles.py`：

```bash
# 把原厂分区解包到一个目录（/<dump>/{vendor,odm,system_ext,product}/...）
./extract-files.py <dump>            # 提取 blob + 修 fixup
./setup-makefiles.py                 # 生成 vendor/oppo/opd2101/{Android.bp,opd2101-vendor.mk}
```

生成物才会出现 `install_symlink` 模块（`;SYMLINK=` 语法），574 个符号链接靠它落地。

## 提取流程（Windows 下全部用工作区 tools/ 的 Python）

```powershell
python tools\super_parse.py          # 解析 super.img 的 liblp，生成 work/lp.json
python tools\tree_dump.py            # 导出 15 个分区的完整文件树
python tools\gen_blobs.py            # 生成带大小的 blob 清单
python tools\split_blobs.py          # 按分区拆成三份清单
python tools\dumpz.py vendor "/path" out.bin    # 解出任意 EROFS 压缩文件
```

Linux 等价做法：`simg2img` → `lpunpack` → `fsck.erofs --extract`。

## 还缺

| 项 | 状态 |
|---|---|
| 内核源码（ColorOS 4.19.157 kona，含 dtsi） | ❌ 唯一硬阻塞 |
| 原厂分区解包目录（喂给 `extract-files.py`） | ⬜ vendor 363 MB / odm 828 MB / system_ext 1.1 GB / product 4.6 MB |
| 设备 sepolicy（.te） | ❌ 策略文件已解出，规则待写 |
| `/vendor/build.prop`、`/vendor/etc/fstab.qcom` | ⚠️ 镜像内块被清零，已用等效来源替代 |
| vbmeta 公钥 | ✅ 已生成自签密钥对（`configs/avb/`），可替换原厂 `oplus_avb.pubkey` |
| 重打包 vendor/odm 的刷机流程 | ✅ `docs/刷机与AVB方案.md` |
