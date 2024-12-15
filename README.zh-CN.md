# win-upgrade-doctor

[English](README.md)

一个 Windows PowerShell 脚本，在升级 Windows 11 24H2 之前检查常见升级问题的设备侧信号：系统版本、TPM 与安全启动、Intel 智能声音技术（SST）音频驱动版本、WD / SanDisk NVMe 固件、Easy Anti-Cheat 是否存在，以及最近的更新记录。脚本输出摘要，可生成 Markdown 报告，并提供两个需要显式开启的更新修复动作。

默认运行是只读的，只有传入 `-Fix` 才会改动系统。

## 背景

Windows 11 24H2（build 26100）于 2024 年 10 月 1 日开始推送。2024 年 10 月至 12 月间，微软对部分设备设置了兼容性阻止，并确认了若干问题：

- 较旧的 Intel 智能声音技术音频驱动在升级后会导致蓝屏。
- 部分 2 TB 的 WD 和 SanDisk NVMe 硬盘因主机内存缓冲区（HMB）处理问题可能蓝屏，厂商已发布修复固件。
- 部分使用 Easy Anti-Cheat 的游戏在启动时崩溃，直到反作弊组件更新。
- 2024 年 12 月累积更新 KB5048667 在部分系统上安装失败（如 `0x800f081f`、`0x80070302`），也有用户反馈安装后变慢或蓝屏。

这个工具检查的是升级前你自己能确认的设备侧信号，不能替代官方的电脑健康状况检查或微软的兼容性阻止判断。

## 检查内容

- 系统版本、build 号以及所属的 Windows 版本系列。
- TPM 2.0、安全启动、处理器架构、内存、系统盘剩余空间、待重启标记。
- Intel SST 驱动版本是否低于 10.29.00.5714。
- 厂商固件公告中点名的 WD / SanDisk NVMe 型号（2 TB 规格），以及当前固件是否属于已修复版本。
- 是否安装了 Easy Anti-Cheat 服务，以及卸载注册表里是否能找到已知游戏。
- `Win32_QuickFixEngineering` 返回的最近五条补丁记录。

## 环境要求

- Windows 10 或 Windows 11
- Windows PowerShell 5.1 或 PowerShell 7+
- 只有 `-Fix` 需要管理员权限，默认检查用普通用户即可

## 用法

```powershell
# 只读检查，输出控制台摘要
powershell -ExecutionPolicy Bypass -File .\Invoke-UpgradeDoctor.ps1

# 生成 Markdown 报告
powershell -ExecutionPolicy Bypass -File .\Invoke-UpgradeDoctor.ps1 -ReportPath .\report.md

# 预演修复动作，不做任何改动
powershell -ExecutionPolicy Bypass -File .\Invoke-UpgradeDoctor.ps1 -Fix UpdateCache,SystemFiles -DryRun

# 在管理员 PowerShell 窗口中执行修复
powershell -ExecutionPolicy Bypass -File .\Invoke-UpgradeDoctor.ps1 -Fix UpdateCache
powershell -ExecutionPolicy Bypass -File .\Invoke-UpgradeDoctor.ps1 -Fix SystemFiles
```

`-Fix UpdateCache` 会停止 Windows 更新相关服务，把 `SoftwareDistribution` 改名为带时间戳的备份，再重新启动服务。`-Fix SystemFiles` 依次运行 `DISM /Online /Cleanup-Image /RestoreHealth` 和 `sfc /scannow`。两者都会改动系统状态，执行前请先读 `docs/rollback.md` 并做好备份。

综合风险为 High 时退出码为 `1`，其余情况为 `0`。

## 项目结构

```
win-upgrade-doctor/
  Invoke-UpgradeDoctor.ps1     入口脚本
  lib/UpgradeDoctor.psm1       检查、报告生成与修复动作
  data/known-issues.json       设备检查项与版本阈值
  docs/known-issues.md         本文覆盖的 24H2 问题说明
  docs/rollback.md             如何回滚升级或问题更新
```

## 局限

- 规则是 2024 年 12 月信息的快照，保存在 `data/known-issues.json`。微软和厂商会不断调整兼容性阻止与驱动版本。
- 硬盘检查只覆盖厂商公告点名的 2 TB 型号。其他容量和型号会显示为未发现，这不代表它们不受任何问题影响。
- 有些 24H2 问题无法从设备侧检查（例如 Chromium 内核应用中鼠标光标消失、Auto HDR 偏色），只在 `docs/known-issues.md` 中说明。
- 报告只是配置快照，无法预测 Windows Update 是否会推送升级。
- `-Fix` 是通用的 Windows 更新修复手段，不针对某个具体错误码。执行前请备份个人文件并保管好 BitLocker 恢复密钥。

## 许可

MIT
