# BakaBuildPlafrom

> **SandroneDevTeam 底层编译与源码管理平台**  
> 面向多设备、多内核版本、多 ROM 源码树的 **Monorepo with Multi-branch** 编译工作区

---

## 1. 项目简介

BakaBuildPlafrom 是 SandroneDevTeam 的底层编译基础设施。团队同时维护多个设备的 Linux 内核、TWRP 恢复源码树以及 LineageOS ROM 源码树。本仓库采用 **“单仓库多分支”** 架构，通过 Google 的 `repo` 工具配合 `default.xml`，将不同分支并发拉取到本地不同目录，实现**多设备并行编译、互不干扰**。

---

## 2. 仓库架构

```text
BakaBuildPlafrom (远程仓库)
│
├── main 分支
│   ├── README.md          ← 本文件
│   ├── default.xml         ← repo 清单，定义各分支的远程地址与拉取路径
│   └── .github/workflows/  ← GitHub Actions 自动化构建定义
│
├── 内核源码分支（按设备/版本划分）
├── TWRP 设备树分支
└── LineageOS 源码树分支
```

**设计原则**：

- **`main` 分支保持“空代码”状态**，仅包含 `README.md`、`default.xml` 和 `.github/workflows/`。
- 每个设备或内核版本拥有独立分支，分支之间代码完全隔离。
- `default.xml` 是本地工作区结构的唯一真相来源，`repo sync` 按清单将各分支映射到 `kernel/`、`recovery/`、`devicetree/` 等目录[reference:0]。

---

## 3. 核心机制：`repo` + `default.xml`

本仓库不直接通过 `git clone` 使用。正确的工作流是安装 **Google `repo`** 工具，然后从 `main` 分支获取清单并同步。

`default.xml` 的职责：

- 声明每个远程仓库的 `name`、`path`、`remote`。
- 将不同分支映射到本地工作区的固定子目录。
- 使 `repo sync` 能够并发拉取所有设备/内核的源码，而无需手动逐个 `git clone`。

> 由于 `default.xml` 直接决定本地目录结构和拉取范围，**修改 `default.xml` 属于基础设施变更**，应经过团队评审后再合入 `main`。

---

## 4. 本地工作区结构

执行 `repo sync` 后，本地工作区呈现如下结构（以 `default.xml` 当前映射为准）：

```text
BakaBuildWorkspace/
├── .repo/                  # repo 工具管理目录（共享 Git 对象，节省空间）
├── kernel/                 # Linux 内核源码
│   ├── 6.12-lisa/
│   ├── 6.12-odin/
│   ├── 6.12-daimier/
│   ├── 5.15-odin/
│   └── ...                 # 按设备和内核版本继续扩展
├── recovery/               # TWRP 设备树与恢复源码
│   ├── daimier-twrp/
│   └── ...                 # 随设备支持情况更新
└── devicetree/             # LineageOS ROM 源码树
    ├── lineage-23-daimier/
    ├── daimier-twrp/
    └── ...
```

> 目录中的子项由 `default.xml` 的 `path` 映射动态决定。若某设备已停止支持，其对应条目会从清单中移除，工作区同步后相应目录不再出现。**请以 `default.xml` 实际内容为准，不要依赖历史 README 中的示例目录。**

**目录约定**：

| 目录 | 内容类型 | 命名模式 |
|---|---|---|
| `kernel/` | Linux 内核源码 | `<major>.<minor>-<device>` |
| `recovery/` | TWRP 设备树 / 恢复源码 | `<device>-twrp` |
| `devicetree/` | LineageOS ROM 源码树 | `lineage-<version>-<device>` |

---

## 5. 快速开始

### 5.1 前置依赖

- **Python 3**（`repo` 工具依赖）
- **Git**（建议 `2.30+`）
- **Google `repo`**：按官方方式安装并加入 `PATH`
- 足够的磁盘空间（多设备内核 + ROM 源码树通常需要数十 GB）

### 5.2 初始化工作区

```bash
mkdir BakaBuildWorkspace
cd BakaBuildWorkspace

# 使用 main 分支的 default.xml 初始化
repo init -u https://github.com/SandroneTeamDev/BakaBuildPlafrom.git -b main -m default.xml
```

### 5.3 同步所有分支

```bash
repo sync -j$(nproc)
```

### 5.4 验证工作区

同步完成后，检查 `kernel/`、`recovery/`、`devicetree/` 下是否出现预期目录。若某个目录缺失，优先检查 `default.xml` 中对应条目的 `path` 与分支映射是否仍然存在。

---

## 6. 分支命名与生命周期

本仓库的分支不遵循“功能分支合并到 main”的传统模式。**`main` 只承载清单和文档**，源码分支本身是长期存在的独立编译单元。

### 内核分支

命名模式：`<major>.<minor>-<device>` 或 `<major>.<minor>-<codename>`

当前工作区示例：`6.12-lisa`、`6.12-odin`、`6.12-daimier`、`5.15-odin` 等[reference:1]。

### TWRP / Recovery 分支

命名模式：`<device>-twrp`

当前工作区示例：`daimier-twrp` 等[reference:2]。

### LineageOS / ROM 分支

命名模式：`lineage-<version>-<device>`

当前工作区示例：`lineage-23-daimier` 等[reference:3]。

### 分支创建与废弃

- 新设备或新内核版本**从零创建分支**，不从其他设备分支“复制粘贴”历史，避免污染 Git 对象图。
- 内核分支的提交历史应尽量线性、清晰，便于 `git bisect` 和代码审查。
- 设备停止支持后，从 `default.xml` 移除对应条目，相关分支可归档或删除，**不要保留在清单中**。

---

## 7. 自动化构建（GitHub Actions）

`.github/workflows/` 下当前配置了以下构建工作流[reference:4]：

| 工作流文件 | 用途 |
|---|---|
| `build-5.10.yml` | 面向 5.10 内核的构建流水线 |
| `build-6.6-liuqin.yaml` | 面向 6.6 内核、`liuqin` 设备的构建流水线 |

新增设备或内核版本时，可参照现有 workflow 的结构创建对应文件。建议：

- 在 workflow 中显式检出所需分支，避免拉取无关源码。
- 编译产物（内核镜像、dtb、TWRP 镜像等）作为 workflow artifact 上传，便于分发。

---

## 8. 目录结构详解

### `kernel/`

每个子目录对应一个内核源码分支。目录名直接反映内核版本和目标设备。内核分支应包含完整内核源码、该设备的 `defconfig` 以及必要的 `.dts` / `.dtsi`。

### `recovery/`

存放 TWRP 设备树和恢复源码，每个设备一个独立目录。TWRP 设备树通常包含 `BoardConfig.mk`、`device.mk`、`recovery.fstab` 等，与 `kernel/` 下对应内核分支存在编译期依赖关系。

### `devicetree/`

存放 LineageOS 源码树（或设备树仓库）。该目录下的源码树通过 `repo` 清单中的 `path` 映射到本地，与 AOSP/Lineage 的构建体系配合使用。

### `.repo/`

由 `repo` 工具自动生成和维护。**不要手动修改或删除 `.repo/` 内部文件**；若工作区异常，优先使用 `repo sync --force-sync` 或重新初始化。

---

## 9. 贡献指南

### 9.1 修改源码分支

1. 在目标分支上工作（`repo start <topic> <project>` 或直接 `git checkout`）。
2. 提交信息清晰说明设备/内核版本和改动目的，例如：`kernel: odin: enable CONFIG_FOO for 6.12`。
3. 推送分支后，通过 Pull Request 或直接推送到对应分支（视团队权限模型而定）。

### 9.2 修改 `default.xml` 或 `README.md`

- 这两类文件位于 `main` 分支，属于**平台级配置**。
- 修改 `default.xml` 前，先在本地 `repo sync` 验证清单语法正确，且不会破坏现有目录映射。
- 建议通过 Pull Request 提交，便于其他成员审查目录结构变更。
- **移除设备支持时，务必同步更新 `default.xml` 并检查 `README.md` 中是否还有该设备的残留引用。**

### 9.3 新增 workflow

新增 `.github/workflows/` 文件时，保持命名约定（`build-<kernel-version>-<device>.yml`），并在 PR 描述中说明触发条件和构建目标。

---

## 10. 常见问题

**Q：`repo sync` 后某些目录为空？**  
A：检查 `default.xml` 中对应条目的 `path` 是否与预期目录一致，以及分支名是否在远程仓库中存在。该设备可能已从清单中移除。

**Q：`main` 分支为什么没有代码？**  
A：这是有意设计。`main` 只承载清单和文档，源码全部在功能分支中，避免主分支膨胀和拉取冲突。

**Q：可以直接 `git clone` 这个仓库来编译吗？**  
A：不建议。本仓库的价值在于 `default.xml` 驱动的多分支并发拉取，单独 `git clone` 只能得到 `main` 分支的文档、清单和 workflow 配置，无法获取编译源码。

**Q：`kernel/` 下的内核分支和 `devicetree/` 下的 LineageOS 分支如何配合？**  
A：LineageOS 构建时通常通过 `TARGET_KERNEL_SOURCE` 或类似变量指向 `kernel/` 下的对应目录。具体路径约定以 `default.xml` 和团队构建脚本为准。

**Q：某设备已经停止支持，但 README 或工作区里还有它的目录？**  
A：以 `default.xml` 为准。如果清单中已移除，重新 `repo sync` 后工作区中对应目录会消失；如果 README 中仍有残留，请提交 PR 清理。

---

## 11. 许可协议

本仓库的许可协议目前未在仓库根目录显式声明。如果团队有统一的许可策略（如 GPL-2.0 用于内核、Apache-2.0 用于工具链等），建议在 `main` 分支补充 `LICENSE` 文件，并按分支类型区分说明。

---

*本文档基于仓库 `main` 分支的 `README.md`、`default.xml` 当前状态及 `.github/workflows/` 实际文件整理，已移除所有已废弃设备的引用。若清单或工作流发生变更，请同步更新本 README。*
