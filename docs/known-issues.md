# Windows 11 24H2 issues covered by this tool

Snapshot date: 2024-12-15. This page explains what each check in `data/known-issues.json` is based on and what the tool cannot check.

## Device-checkable issues

### Intel Smart Sound Technology audio driver

Older Intel SST audio controller drivers can trigger a blue screen after the 24H2 upgrade. Microsoft and Intel published fixed drivers through Windows Update, and devices that still had an affected driver were placed on a safeguard hold.

- Fixed driver versions: 10.29.00.5714 and newer, or 10.30.00.5714 and newer.
- What the tool checks: any signed driver whose device name contains "Smart Sound Technology"; reports Outdated when the version is lower than 10.29.00.5714.
- Action: update through Windows Update or the PC vendor before upgrading.

### WD / SanDisk NVMe SSD Host Memory Buffer firmware

Some DRAM-less NVMe drives use the Host Memory Buffer feature. The vendor notice lists 2 TB drives that could blue-screen on 24H2 until the firmware was updated.

| Model (2 TB) | Corrected firmware |
| --- | --- |
| WD_BLACK SN770 | 731130WD |
| WD_BLACK SN770M | 731130WD |
| WD Blue SN580 | 281050WD |
| WD Blue SN5000 | 291020WD |
| SanDisk Extreme M.2 NVMe | 731130WD |

- What the tool checks: physical disks whose model matches one of the tokens above and whose capacity is at least 1800 GB, then compares the firmware string with the corrected list.
- Action: back up the drive and update the firmware with SanDisk Dashboard. The update needs a full shutdown and power-on.
- Caveat: other capacities exist in these families and are not part of the vendor notice. If the firmware string is empty, check it in Dashboard instead of trusting the report.

### Easy Anti-Cheat games

Games protected by older Easy Anti-Cheat builds crashed with a blue screen on 24H2 until the anti-cheat component was updated. The tool only detects that the service exists and whether known titles appear in the uninstall registry. It cannot read the anti-cheat version.

- Action: update the game and its anti-cheat component, or wait for the vendor fix.

## Issues that are not device-checkable

### Mouse cursor disappears in Chromium-based apps

After upgrading, the cursor could disappear when hovering over text fields in Chrome, Edge, Slack, Spotify and other Chromium-based apps. Resetting the pointer scheme or waiting for the fixed update were the reported workarounds.

### Auto HDR colour problems

Microsoft confirmed incorrect colours on some displays with Auto HDR enabled and blocked the upgrade for affected devices. Turn Auto HDR off or update the display driver if colours look wrong after upgrading.

### Disk Cleanup reports about 8.63 GB of update cleanup

Disk Cleanup showed roughly 8.63 GB of "Windows Update Cleanup" that could not be removed. Microsoft described this as a reporting problem related to checkpoint cumulative updates, not 8.63 GB of space that can be reclaimed. Nothing needs to be fixed.

### December cumulative update KB5048667

Some users reported install failures with `0x800f081f` and `0x80070302`, games stuttering after installation, and blue screens with `INACCESSIBLE_BOOT_DEVICE`. The generic repair steps are in `rollback.md`. These reports did not affect every device.
