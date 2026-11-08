# BakaBuildPlatform (SandroneDevTeam)
SandroneDevTeam's Compilation Work Platform Repository

Welcome to the **SandroneDevTeam Compilation Work Platform Repository**.

本仓库是 SandroneTeamDev 团队的底层编译与源码管理平台。由于团队涉及多个设备、多种内核版本以及不同的 ROM 源码树，我们采用 **“单仓库多分支（Monorepo with Multi-branch）”** 架构进行隔离管理。

## 🏗️ 仓库架构说明

为了保证仓库的整洁与克隆效率，本仓库的 `main` 分支**不存放任何代码**。
- **`main` 分支**：仅包含本 `README.md` 和用于统一拉取的 `default.xml` 清单文件。
- **其他分支**：存放具体的 Linux 内核源码、设备树 (Device Tree)、TWRP 恢复源码或 LineageOS 源码树。

我们使用 Google 的 `repo` 工具配合 `default.xml`，将不同分支并发拉取到本地的不同目录中，实现**多设备并行编译、互不干扰**。

## 📂 拉取后的本地目录结构

通过 `repo sync` 拉取后，你的本地工作区将呈现如下结构：

```text
BakaBuildWorkspace/
├── .repo/                # Repo 工具的管理目录（包含所有 Git 对象，节省空间）
├── kernel/               # 内核源码目录
│   ├── 6.12-lisa/
│   ├── 6.12-odin/
│   ├── 6.12-daimier/
│   ├── 5.15-odin/
│   └── ...
├── recovery/             # TWRP 设备树与恢复源码
│   ├── opd2101-twrp/
│   ├── daimier-twrp/
│   └── ...
└── devicetree/           # ROM (LineageOS) 源码树
    ├── lineage-23-opd2101/
    ├── lineage-23-daimier/
    ├── daimier-twrp/
    └── ...
