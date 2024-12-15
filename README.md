# win-upgrade-doctor

[简体中文](README.zh-CN.md)

A PowerShell script for Windows that checks the signals behind common Windows 11 24H2 upgrade problems before you upgrade: OS build, TPM and Secure Boot, Intel Smart Sound Technology audio driver version, WD / SanDisk NVMe firmware, Easy Anti-Cheat presence and recent updates. It prints a summary, writes a Markdown report, and offers two opt-in repair actions for update failures.

The default run is read-only. Nothing is changed unless you pass `-Fix`.

## Background

Windows 11 24H2 (build 26100) started rolling out on 1 October 2024. Between October and December 2024 Microsoft placed compatibility holds on some devices and documented several issues:

- Older Intel Smart Sound Technology audio drivers caused a blue screen after upgrading.
- Certain 2 TB WD and SanDisk NVMe drives could blue-screen because of a Host Memory Buffer handling issue; corrected firmware was published.
- Some Easy Anti-Cheat protected games crashed on launch until the anti-cheat component was updated.
- The December cumulative update KB5048667 failed to install on some systems with errors such as `0x800f081f` and `0x80070302`, and some users reported slowdowns or blue screens afterwards.

This tool looks for the device-side signals that you can check yourself before upgrading. It does not replace the official PC Health Check or Microsoft's safeguard decisions.

## What it checks

- OS version, build and which Windows family it belongs to.
- TPM 2.0, Secure Boot, architecture, memory, free space on the system drive, pending reboot flags.
- Intel Smart Sound Technology driver version against 10.29.00.5714.
- WD / SanDisk NVMe models named in the vendor firmware notice (2 TB SKUs) and whether the installed firmware is one of the corrected builds.
- Whether an Easy Anti-Cheat service is installed, and whether known titles were found in the uninstall registry.
- The five most recent hotfixes reported by `Win32_QuickFixEngineering`.

## Requirements

- Windows 10 or Windows 11
- Windows PowerShell 5.1 or PowerShell 7+
- Administrator rights only for `-Fix`; the default check runs as a standard user

## Usage

```powershell
# Read-only check, console summary
powershell -ExecutionPolicy Bypass -File .\Invoke-UpgradeDoctor.ps1

# Write a Markdown report
powershell -ExecutionPolicy Bypass -File .\Invoke-UpgradeDoctor.ps1 -ReportPath .\report.md

# Preview repair actions without changing anything
powershell -ExecutionPolicy Bypass -File .\Invoke-UpgradeDoctor.ps1 -Fix UpdateCache,SystemFiles -DryRun

# Repair actions, run from an elevated PowerShell window
powershell -ExecutionPolicy Bypass -File .\Invoke-UpgradeDoctor.ps1 -Fix UpdateCache
powershell -ExecutionPolicy Bypass -File .\Invoke-UpgradeDoctor.ps1 -Fix SystemFiles
```

`-Fix UpdateCache` stops the Windows Update services, renames `SoftwareDistribution` to a timestamped backup and starts the services again. `-Fix SystemFiles` runs `DISM /Online /Cleanup-Image /RestoreHealth` followed by `sfc /scannow`. Both change system state; read `docs/rollback.md` first and keep a backup.

Exit code is `1` when the overall risk is High, otherwise `0`.

## Project structure

```
win-upgrade-doctor/
  Invoke-UpgradeDoctor.ps1     entry script
  lib/UpgradeDoctor.psm1       checks, report builder and repair actions
  data/known-issues.json       device checks and version thresholds
  docs/known-issues.md         notes on the 24H2 issues covered
  docs/rollback.md             how to roll back an upgrade or a bad update
```

## Limitations

- The rules are a snapshot of December 2024 information stored in `data/known-issues.json`. Microsoft and vendors change safeguard holds and driver versions over time.
- The SSD check only covers the 2 TB models named in the vendor notice. Other capacities and models are reported as not found, which does not mean they are unaffected by every issue.
- Several 24H2 problems are not device-checkable (for example the missing mouse cursor in Chromium-based apps or Auto HDR colour problems) and are only described in `docs/known-issues.md`.
- The report is a snapshot of configuration; it cannot predict whether Windows Update will offer the upgrade.
- `-Fix` actions are generic Windows Update repairs, not a fix for every error code. Back up personal files and keep the BitLocker recovery key before running them.

## License

MIT
