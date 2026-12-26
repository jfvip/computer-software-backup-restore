# 电脑软件备份和恢复

一套面向 Windows 的**软件配置备份与按清单恢复**工具。不用记配置文件的具体位置，只给软件名或文件名即可自动发现并备份；恢复时按清单逐项还原，覆盖前自动备份现有配置。

> 本工具只处理软件的配置与设置，不含软件安装包、程序文件和日志。

## 功能特性

- **自动备份**：只输入软件名（或配置文件名），自动在 `AppData\Roaming`、`AppData\Local`、`ProgramData` 和用户主目录中发现配置，支持自定义目标位置
- **按清单恢复**：`配置备份清单.csv` 记录每项配置的相对路径、原始绝对路径与类型，恢复程序严格按清单逐项写入
- **覆盖前自动备份**：恢复前把现有目标文件复制到 `_pre_restore\<时间戳>\`，可随时回退
- **安全默认**：恢复默认只预览，需显式 `-执行` 才写入；`.reg` 注册表文件默认不自动导入
- **注册表导出**：支持通过 `regedit /e` 导出软件注册表配置，并以 `registry` 类型登记进清单
- **菜单与命令行双模式**：双击 `.cmd` 出中文菜单，也支持全中文参数命令行调用（保留英文别名兼容）
- **批量删除**：菜单按软件名批量清理清单记录与磁盘副本；命令行另支持按序号、相对路径删除单条，并自动清理空目录

## 文件说明

| 文件 | 用途 |
|---|---|
| `config-tool.cmd` / `backup-menu.ps1` / `config-tool.ps1` | 备份入口、中文菜单、备份核心 |
| `restore-config.cmd` / `restore-menu.ps1` / `restore-config.ps1` | 恢复入口、中文菜单、恢复核心 |
| `自动备份.cmd` | 双击只填软件名，直接备份到本目录 |
| `使用说明.md` | 完整使用说明（含注册表导出、向日葵 ID/密钥说明、中文选项对照表） |

## 快速开始

### 方式一：双击菜单（推荐）

- 双击 `config-tool.cmd` → 选 `2`「按软件名自动备份（免填路径）」→ 输入软件名或配置文件名 → 目标位置直接回车即默认本目录
- 双击 `自动备份.cmd` → 只输入软件名，直接保存到本目录
- 双击 `restore-config.cmd` → 先选 `1` 预览，确认无误再选 `2`/`3`/`4` 执行恢复

### 方式二：命令行

```bat
:: 只读扫描已安装软件与配置候选
powershell -NoProfile -ExecutionPolicy Bypass -File ".\config-tool.ps1" -动作 扫描 -名称 "PotPlayer"

:: 只给软件名，自动备份到本目录（加 -预览 先看候选）
powershell -NoProfile -ExecutionPolicy Bypass -File ".\config-tool.ps1" -动作 自动备份 -名称 "PotPlayer" -预览
powershell -NoProfile -ExecutionPolicy Bypass -File ".\config-tool.ps1" -动作 自动备份 -名称 "PotPlayer"

:: 备份到指定位置
powershell -NoProfile -ExecutionPolicy Bypass -File ".\config-tool.ps1" -动作 自动备份 -名称 "PotPlayer" -目标位置 "D:\我的配置备份"

:: 刷新 / 查看 / 删除
powershell -NoProfile -ExecutionPolicy Bypass -File ".\config-tool.ps1" -动作 刷新 -名称 "PotPlayer"
powershell -NoProfile -ExecutionPolicy Bypass -File ".\config-tool.ps1" -动作 列表
powershell -NoProfile -ExecutionPolicy Bypass -File ".\config-tool.ps1" -动作 删除 -名称 "PotPlayer"

:: 恢复：预览 / 全量 / 单软件 / 连注册表一起导入
powershell -NoProfile -ExecutionPolicy Bypass -File ".\restore-config.ps1"
powershell -NoProfile -ExecutionPolicy Bypass -File ".\restore-config.ps1" -执行
powershell -NoProfile -ExecutionPolicy Bypass -File ".\restore-config.ps1" -执行 -筛选 "PotPlayer"
powershell -NoProfile -ExecutionPolicy Bypass -File ".\restore-config.ps1" -执行 -导入注册表
```

从自定义位置恢复时，给 `restore-config.ps1` 加 `-备份目录 "<目标位置>"`；导入写 `HKLM` 的注册表文件时请以管理员身份运行。

## 编码说明

`.cmd` 为纯 ASCII 启动器，中文菜单由 PowerShell 脚本（UTF-8 BOM）输出。这样仓库中所有文件都能以 UTF-8 保存，在 Windows PowerShell 5.1 与 cmd.exe 下也不会出现中文乱码。

## 安全提醒

- 配置文件与 `.reg` 注册表导出**可能包含设备密钥、主机密钥、会话凭据**，请勿上传公网或发给他人；本仓库只包含程序与文档，不含任何真实配置备份。
- 备份或恢复前建议先退出对应客户端，避免配置被程序回写覆盖。
- 自动发现会排除日志、缓存、快捷方式、个人文档目录及大于 20 MB 的文件；若自动发现结果不合适，可用 `-动作 备份 -名称 <软件名> -路径 <实际路径>` 精确指定。

完整说明见 [`使用说明.md`](使用说明.md)。
