# Rolling back an upgrade or a bad update

Keep a backup of personal files and the BitLocker recovery key before any of these steps. Changing firmware or boot settings can trigger a BitLocker recovery prompt.

## Go back to the previous version (10-day window)

After a feature update, Windows keeps the previous installation for 10 days.

1. Open Settings > System > Recovery.
2. Choose "Go back" and follow the prompts.

After the window expires the option disappears. Removing files in `Windows.old` also removes the ability to go back.

## Uninstall a cumulative update from Windows

```powershell
# List installed updates and find the KB number
Get-CimInstance Win32_QuickFixEngineering | Sort-Object InstalledOn -Descending | Select-Object -First 10 HotFixID, InstalledOn

# Uninstall a specific update (opens the Windows Update Standalone Installer)
wusa.exe /uninstall /kb:5048667
```

If the update cannot be uninstalled from Windows, use Windows Recovery Environment: Troubleshoot > Advanced options > Uninstall Updates.

## When an update fails to install (for example 0x800f081f, 0x80070302)

Try the steps in this order and stop when the update installs:

1. Run the Windows Update troubleshooter (Settings > System > Troubleshoot > Other troubleshooters).
2. Clear the update cache: `Invoke-UpgradeDoctor.ps1 -Fix UpdateCache` from an elevated prompt, then run Windows Update again.
3. Repair system files: `Invoke-UpgradeDoctor.ps1 -Fix SystemFiles`, then reboot.
4. Download the update manually from the Microsoft Update Catalog and install it.
5. If the update still fails or causes blue screens, uninstall it and wait for the next cumulative update.

## If the PC does not boot after an update

1. Windows may enter the Recovery Environment automatically after repeated failed boots.
2. Go to Troubleshoot > Advanced options > Uninstall Updates and remove the latest quality update.
3. If that is not enough, use System Restore or reset the PC while keeping personal files.

## Before you upgrade again

- Run `Invoke-UpgradeDoctor.ps1` and resolve any Outdated or Update needed result.
- Update the BIOS, SSD firmware and audio drivers from the PC or motherboard vendor.
- Keep at least 20 GB free on the system drive.
- Pause updates only as a short-term measure; install the next cumulative update once it is offered.
