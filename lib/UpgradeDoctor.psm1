Set-StrictMode -Version Latest

function Get-OptionalProperty {
    param($Object, [string]$Name)
    if ($null -eq $Object) { return $null }
    $prop = $Object.PSObject.Properties[$Name]
    if ($null -eq $prop) { return $null }
    return $prop.Value
}

function Get-KnownIssuesData {
    param([Parameter(Mandatory = $true)][string]$Root)
    $path = Join-Path $Root 'data\known-issues.json'
    if (-not (Test-Path -LiteralPath $path)) {
        throw "Data file not found: $path"
    }
    return ((Get-Content -LiteralPath $path -Raw -Encoding UTF8) | ConvertFrom-Json)
}

function Test-AnyToken {
    param([string]$Text, $Tokens)
    if ([string]::IsNullOrEmpty($Text)) { return $false }
    foreach ($t in @($Tokens)) {
        if ($Text -match [regex]::Escape([string]$t)) { return $true }
    }
    return $false
}

function Get-SystemSnapshot {
    $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
    $cv = Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue
    $build = ''
    $ubr = $null
    $display = ''
    if ($null -ne $cv) {
        $build = [string](Get-OptionalProperty $cv 'CurrentBuild')
        $ubr = Get-OptionalProperty $cv 'UBR'
        $display = [string](Get-OptionalProperty $cv 'DisplayVersion')
    }
    $cpu = Get-CimInstance -ClassName Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1
    $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction SilentlyContinue
    $ramGb = 0
    if ($null -ne $cs -and $cs.TotalPhysicalMemory) {
        $ramGb = [math]::Round([double]$cs.TotalPhysicalMemory / 1GB, 1)
    }
    $sysDrive = [string]$env:SystemDrive
    $freeGb = $null
    $totalGb = $null
    try {
        $disk = Get-CimInstance -ClassName Win32_LogicalDisk -Filter ("DeviceID='{0}'" -f $sysDrive) -ErrorAction Stop
        if ($null -ne $disk) {
            $freeGb = [math]::Round([double]$disk.FreeSpace / 1GB, 1)
            $totalGb = [math]::Round([double]$disk.Size / 1GB, 1)
        }
    } catch {
        $freeGb = $null
    }

    $buildNumber = 0
    [void][int]::TryParse($build, [ref]$buildNumber)
    $target = 'unknown'
    if ($buildNumber -ge 26100) { $target = 'Windows 11 24H2 or later' }
    elseif ($buildNumber -ge 22621) { $target = 'Windows 11 22H2/23H2' }
    elseif ($buildNumber -ge 22000) { $target = 'Windows 11 21H2' }
    elseif ($buildNumber -eq 19045) { $target = 'Windows 10 22H2' }

    return [pscustomobject]@{
        Caption        = ([string]$os.Caption).Trim()
        DisplayVersion = $display
        Build          = $build
        UBR            = $ubr
        BuildFull      = ("{0}.{1}" -f $build, $ubr)
        Architecture   = [string]$env:PROCESSOR_ARCHITECTURE
        CpuName        = $(if ($null -ne $cpu) { ([string]$cpu.Name).Trim() } else { 'unknown' })
        RamGb          = $ramGb
        SystemDrive    = $sysDrive
        FreeGb         = $freeGb
        TotalGb        = $totalGb
        TargetFamily   = $target
    }
}

function Get-BaselineChecks {
    $checks = New-Object System.Collections.Generic.List[object]

    $tpmStatus = 'Warn'
    $tpmDetail = 'TPM information could not be read.'
    try {
        $tpm = Get-CimInstance -Namespace 'root/cimv2/security/microsofttpm' -ClassName Win32_Tpm -ErrorAction Stop | Select-Object -First 1
        if ($null -ne $tpm) {
            $spec = ([string]$tpm.SpecVersion).Trim()
            $enabled = $true
            $enabledRaw = Get-OptionalProperty $tpm 'IsEnabled_InitialValue'
            if ($null -ne $enabledRaw) { $enabled = [bool]$enabledRaw }
            if ($spec.StartsWith('2.0') -and $enabled) {
                $tpmStatus = 'OK'
            } else {
                $tpmStatus = 'Warn'
            }
            $tpmDetail = ("Spec {0}, enabled: {1}" -f $spec, $enabled)
        }
    } catch {
        $tpmDetail = 'Win32_Tpm is not available on this system.'
    }
    $checks.Add([pscustomobject]@{ Name = 'TPM 2.0'; Status = $tpmStatus; Detail = $tpmDetail })

    $sbStatus = 'Warn'
    $sbDetail = 'Secure Boot state could not be read (legacy BIOS or access denied).'
    try {
        $sb = Confirm-SecureBootUEFI -ErrorAction Stop
        if ($sb) { $sbStatus = 'OK'; $sbDetail = 'Secure Boot is on.' } else { $sbStatus = 'Warn'; $sbDetail = 'Secure Boot is off.' }
    } catch {
        $sbStatus = 'Warn'
    }
    $checks.Add([pscustomobject]@{ Name = 'Secure Boot'; Status = $sbStatus; Detail = $sbDetail })

    $archStatus = 'OK'
    if ([string]$env:PROCESSOR_ARCHITECTURE -notmatch 'AMD64|ARM64') { $archStatus = 'Warn' }
    $checks.Add([pscustomobject]@{ Name = 'Architecture'; Status = $archStatus; Detail = [string]$env:PROCESSOR_ARCHITECTURE })

    return $checks.ToArray()
}

function Get-ResourceChecks {
    param([Parameter(Mandatory = $true)]$Snapshot)
    $checks = New-Object System.Collections.Generic.List[object]

    $ramStatus = 'OK'
    if ($Snapshot.RamGb -lt 4) { $ramStatus = 'Warn' }
    $checks.Add([pscustomobject]@{ Name = 'Memory'; Status = $ramStatus; Detail = ("{0} GB installed (4 GB minimum)" -f $Snapshot.RamGb) })

    $diskStatus = 'OK'
    $diskDetail = 'Free space could not be read.'
    if ($null -ne $Snapshot.FreeGb) {
        $diskDetail = ("{0} GB free of {1} GB on {2}" -f $Snapshot.FreeGb, $Snapshot.TotalGb, $Snapshot.SystemDrive)
        if ($Snapshot.FreeGb -lt 20) { $diskStatus = 'Warn' }
    } else {
        $diskStatus = 'Warn'
    }
    $checks.Add([pscustomobject]@{ Name = 'System drive'; Status = $diskStatus; Detail = $diskDetail })

    $pending = @()
    $paths = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending',
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired'
    )
    foreach ($p in $paths) {
        if (Test-Path -LiteralPath $p) { $pending += (Split-Path -Leaf $p) }
    }
    $pendStatus = 'OK'
    if ($pending.Count -gt 0) { $pendStatus = 'Warn' }
    $pendDetail = 'No pending reboot detected.'
    if ($pending.Count -gt 0) { $pendDetail = 'Pending reboot: ' + ($pending -join ', ') }
    $checks.Add([pscustomobject]@{ Name = 'Pending reboot'; Status = $pendStatus; Detail = $pendDetail })

    return $checks.ToArray()
}

function New-Finding {
    param($Issue, [string]$Status, [string]$Detail, [string]$Action)
    return [pscustomobject]@{
        Id       = [string]$Issue.id
        Title    = [string]$Issue.title
        Severity = [string]$Issue.severity
        Status   = $Status
        Detail   = $Detail
        Summary  = [string]$Issue.summary
        Action   = $Action
    }
}

function Get-KnownIssueFindings {
    param([Parameter(Mandatory = $true)]$Data)

    $findings = New-Object System.Collections.Generic.List[object]

    foreach ($issue in @($Data.issues)) {
        $id = [string]$issue.id
        if ($id -eq 'intel-sst-audio') {
            $devices = @()
            try {
                $devices = @(Get-CimInstance -ClassName Win32_PnPSignedDriver -ErrorAction Stop | Where-Object {
                        Test-AnyToken -Text ([string]$_.DeviceName) -Tokens $issue.device_match
                    })
            } catch {
                $devices = @()
            }
            if ($devices.Count -eq 0) {
                $findings.Add((New-Finding -Issue $issue -Status 'Not found' -Detail 'No Intel Smart Sound Technology device was found.' -Action ''))
                continue
            }
            $min = [version]([string]$issue.min_safe_version)
            foreach ($dev in $devices) {
                $verText = ([string]$dev.DriverVersion).Trim()
                $ver = $null
                $parsed = [version]::TryParse($verText, [ref]$ver)
                if (-not $parsed) {
                    $findings.Add((New-Finding -Issue $issue -Status 'Check manually' -Detail ("{0}: driver version '{1}' could not be parsed." -f $dev.DeviceName, $verText) -Action ([string]$issue.action)))
                } elseif ($ver -lt $min) {
                    $findings.Add((New-Finding -Issue $issue -Status 'Outdated' -Detail ("{0}: driver {1} is older than {2}." -f $dev.DeviceName, $verText, $issue.min_safe_version) -Action ([string]$issue.action)))
                } else {
                    $findings.Add((New-Finding -Issue $issue -Status 'OK' -Detail ("{0}: driver {1}." -f $dev.DeviceName, $verText) -Action ''))
                }
            }
            continue
        }

        if ($id -eq 'wd-hmb-ssd') {
            $disks = @()
            try {
                $physical = @(Get-PhysicalDisk -ErrorAction Stop)
                foreach ($p in $physical) {
                    $sizeGb = 0
                    if ($p.Size) { $sizeGb = [math]::Round([double]$p.Size / 1GB, 0) }
                    $disks += [pscustomobject]@{
                        Name     = ("{0} {1}" -f [string]$p.FriendlyName, [string]$p.Model).Trim()
                        Firmware = ([string]$p.FirmwareVersion).Trim()
                        SizeGb   = $sizeGb
                    }
                }
            } catch {
                try {
                    $wmiDisks = @(Get-CimInstance -ClassName Win32_DiskDrive -ErrorAction Stop)
                    foreach ($d in $wmiDisks) {
                        $sizeGb = 0
                        if ($d.Size) { $sizeGb = [math]::Round([double]$d.Size / 1GB, 0) }
                        $disks += [pscustomobject]@{
                            Name     = ([string]$d.Model).Trim()
                            Firmware = ([string]$d.FirmwareRevision).Trim()
                            SizeGb   = $sizeGb
                        }
                    }
                } catch {
                    $disks = @()
                }
            }

            $matches = @($disks | Where-Object {
                    (Test-AnyToken -Text $_.Name -Tokens $issue.model_tokens) -and ($_.SizeGb -ge [double]$issue.min_capacity_gb)
                })
            if ($matches.Count -eq 0) {
                $findings.Add((New-Finding -Issue $issue -Status 'Not found' -Detail 'No matching 2 TB WD or SanDisk NVMe model was found.' -Action ''))
                continue
            }
            foreach ($d in $matches) {
                $fw = ($d.Firmware -replace '\s', '').ToUpperInvariant()
                $fixed = @($issue.fixed_firmware | ForEach-Object { ([string]$_).ToUpperInvariant() })
                if ($fixed -contains $fw) {
                    $findings.Add((New-Finding -Issue $issue -Status 'OK' -Detail ("{0} ({1} GB): firmware {2} is a corrected build." -f $d.Name, $d.SizeGb, $d.Firmware) -Action ''))
                } else {
                    $findings.Add((New-Finding -Issue $issue -Status 'Update needed' -Detail ("{0} ({1} GB): firmware {2} is not in the corrected list." -f $d.Name, $d.SizeGb, $d.Firmware) -Action ([string]$issue.action)))
                }
            }
            continue
        }

        if ($id -eq 'easy-anti-cheat') {
            $services = @()
            foreach ($n in @($issue.service_names)) {
                $svc = Get-Service -Name ([string]$n) -ErrorAction SilentlyContinue
                if ($null -ne $svc) { $services += [string]$svc.Name }
            }
            if ($services.Count -eq 0) {
                $findings.Add((New-Finding -Issue $issue -Status 'Not found' -Detail 'No Easy Anti-Cheat service is installed.' -Action ''))
                continue
            }
            $games = @()
            $uninstallPaths = @(
                'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
                'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
                'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
            )
            try {
                $apps = @(Get-ItemProperty -Path $uninstallPaths -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName })
                foreach ($app in $apps) {
                    $dn = [string](Get-OptionalProperty $app 'DisplayName')
                    if (Test-AnyToken -Text $dn -Tokens $issue.game_tokens) { $games += $dn }
                }
            } catch {
                $games = @()
            }
            $detail = 'Easy Anti-Cheat service present: ' + ($services -join ', ')
            if ($games.Count -gt 0) { $detail = $detail + '. Matching installed titles: ' + (($games | Select-Object -Unique) -join ', ') }
            $findings.Add((New-Finding -Issue $issue -Status 'Check' -Detail $detail -Action ([string]$issue.action)))
            continue
        }
    }

    return $findings.ToArray()
}

function Get-RecentUpdates {
    $updates = @()
    try {
        $updates = @(Get-CimInstance -ClassName Win32_QuickFixEngineering -ErrorAction Stop |
                Where-Object { $_.HotFixID } |
                Sort-Object -Property @{ Expression = { $_.InstalledOn }; Descending = $true } |
                Select-Object -First 5)
    } catch {
        $updates = @()
    }
    $out = @()
    foreach ($u in $updates) {
        $installed = 'unknown'
        try {
            if ($u.InstalledOn) { $installed = ([datetime]$u.InstalledOn).ToString('yyyy-MM-dd') }
        } catch {
            $installed = 'unknown'
        }
        $out += [pscustomobject]@{
            Id          = [string]$u.HotFixID
            Description = [string]$u.Description
            InstalledOn = $installed
        }
    }
    return $out
}

function Invoke-UpgradeDoctor {
    param([Parameter(Mandatory = $true)][string]$Root)

    $data = Get-KnownIssuesData -Root $Root
    $snapshot = Get-SystemSnapshot
    $baseline = Get-BaselineChecks
    $resources = Get-ResourceChecks -Snapshot $snapshot
    $findings = Get-KnownIssueFindings -Data $data
    $updates = Get-RecentUpdates

    $warnCount = 0
    foreach ($c in @($baseline) + @($resources)) {
        if ($c.Status -ne 'OK') { $warnCount++ }
    }
    foreach ($f in $findings) {
        if ($f.Status -in @('Outdated', 'Update needed', 'Check', 'Check manually')) { $warnCount++ }
    }

    $risk = 'Low'
    if ($warnCount -ge 1) { $risk = 'Medium' }
    foreach ($f in $findings) {
        if ($f.Status -in @('Outdated', 'Update needed') -and $f.Severity -eq 'high') { $risk = 'High' }
    }

    $nextSteps = New-Object System.Collections.Generic.List[string]
    foreach ($f in $findings) {
        if ($f.Status -in @('Outdated', 'Update needed', 'Check', 'Check manually') -and $f.Action) {
            $nextSteps.Add(('[{0}] {1}' -f $f.Status, $f.Action))
        }
    }
    foreach ($c in @($baseline) + @($resources)) {
        if ($c.Status -ne 'OK') {
            $nextSteps.Add(('[{0}] {1}: {2}' -f $c.Name, $c.Status, $c.Detail))
        }
    }
    if ($nextSteps.Count -eq 0) {
        $nextSteps.Add('No blocking compatibility signals were found. Keep a backup and a BitLocker recovery key before starting the upgrade.')
    }

    $result = [pscustomobject]@{
        GeneratedAt = Get-Date
        Target      = [string]$data.target
        Snapshot    = $snapshot
        Baseline    = $baseline
        Resources   = $resources
        Findings    = $findings
        Updates     = $updates
        Risk        = $risk
        NextSteps   = $nextSteps.ToArray()
    }
    $result | Add-Member -NotePropertyName Report -NotePropertyValue (New-MarkdownReport -Result $result)
    return $result
}

function New-MarkdownReport {
    param([Parameter(Mandatory = $true)]$Result)

    $s = $Result.Snapshot
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('# Windows upgrade readiness report')
    $lines.Add('')
    $lines.Add(('Generated: {0}' -f $Result.GeneratedAt.ToString('yyyy-MM-dd HH:mm:ss')))
    $lines.Add(('Target: {0}' -f $Result.Target))
    $lines.Add(('Overall risk: {0}' -f $Result.Risk))
    $lines.Add('')
    $lines.Add('## System')
    $lines.Add('')
    $lines.Add('| Item | Value |')
    $lines.Add('| --- | --- |')
    $lines.Add(('| OS | {0} |' -f $s.Caption))
    $lines.Add(('| Version | {0} (build {1}) |' -f $s.DisplayVersion, $s.BuildFull))
    $lines.Add(('| Detected family | {0} |' -f $s.TargetFamily))
    $lines.Add(('| CPU | {0} |' -f $s.CpuName))
    $lines.Add(('| Architecture | {0} |' -f $s.Architecture))
    $lines.Add(('| Memory | {0} GB |' -f $s.RamGb))
    if ($null -ne $s.FreeGb) {
        $lines.Add(('| System drive | {0} GB free of {1} GB |' -f $s.FreeGb, $s.TotalGb))
    }
    $lines.Add('')
    $lines.Add('## Baseline checks')
    $lines.Add('')
    $lines.Add('| Check | Status | Detail |')
    $lines.Add('| --- | --- | --- |')
    foreach ($c in @($Result.Baseline) + @($Result.Resources)) {
        $lines.Add(('| {0} | {1} | {2} |' -f $c.Name, $c.Status, $c.Detail))
    }
    $lines.Add('')
    $lines.Add('## Known 24H2 compatibility checks')
    $lines.Add('')
    $lines.Add('| Check | Status | Detail |')
    $lines.Add('| --- | --- | --- |')
    foreach ($f in $Result.Findings) {
        $lines.Add(('| {0} | {1} | {2} |' -f $f.Title, $f.Status, $f.Detail))
    }
    $lines.Add('')
    $lines.Add('## Recent updates')
    $lines.Add('')
    if (@($Result.Updates).Count -eq 0) {
        $lines.Add('No hotfix entries were returned by Win32_QuickFixEngineering.')
    } else {
        $lines.Add('| Hotfix | Description | Installed |')
        $lines.Add('| --- | --- | --- |')
        foreach ($u in $Result.Updates) {
            $lines.Add(('| {0} | {1} | {2} |' -f $u.Id, $u.Description, $u.InstalledOn))
        }
    }
    $lines.Add('')
    $lines.Add('## Next steps')
    $lines.Add('')
    foreach ($step in $Result.NextSteps) {
        $lines.Add('- ' + $step)
    }
    $lines.Add('')
    $lines.Add('## Notes')
    $lines.Add('')
    $lines.Add('- This report is a read-only snapshot of Windows configuration and device data. It does not replace the official PC Health Check or Windows Update safeguard decisions.')
    $lines.Add('- Rules come from data/known-issues.json (updated 2024-12-15) and cover a subset of issues reported for Windows 11 24H2. Microsoft changes safeguard holds over time.')
    $lines.Add('- Back up personal files and keep the BitLocker recovery key before upgrading or rolling back.')
    return ($lines -join "`n")
}

function Write-Summary {
    param([Parameter(Mandatory = $true)]$Result)
    $s = $Result.Snapshot
    Write-Host ''
    Write-Host 'Windows upgrade doctor (read-only)' -ForegroundColor Cyan
    Write-Host ('  OS        : {0} {1} (build {2})' -f $s.Caption, $s.DisplayVersion, $s.BuildFull)
    Write-Host ('  Target    : {0}' -f $Result.Target)
    Write-Host ('  CPU       : {0}' -f $s.CpuName)
    $riskColor = 'Green'
    if ($Result.Risk -eq 'Medium') { $riskColor = 'Yellow' }
    elseif ($Result.Risk -eq 'High') { $riskColor = 'Red' }
    Write-Host ('  Risk      : {0}' -f $Result.Risk) -ForegroundColor $riskColor
    Write-Host ''
    Write-Host 'Baseline:'
    foreach ($c in @($Result.Baseline) + @($Result.Resources)) {
        $color = 'Green'
        if ($c.Status -ne 'OK') { $color = 'Yellow' }
        Write-Host ('  [{0}] {1}: {2}' -f $c.Status, $c.Name, $c.Detail) -ForegroundColor $color
    }
    Write-Host ''
    Write-Host 'Known 24H2 compatibility checks:'
    foreach ($f in $Result.Findings) {
        $color = 'Green'
        if ($f.Status -in @('Outdated', 'Update needed')) { $color = 'Red' }
        elseif ($f.Status -in @('Check', 'Check manually')) { $color = 'Yellow' }
        Write-Host ('  [{0}] {1}: {2}' -f $f.Status, $f.Title, $f.Detail) -ForegroundColor $color
    }
    Write-Host ''
    Write-Host 'Next steps:'
    foreach ($step in $Result.NextSteps) {
        Write-Host ('  - ' + $step)
    }
    Write-Host ''
}

function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Reset-UpdateCache {
    param([switch]$DryRun)
    $services = @('wuauserv', 'bits', 'cryptsvc')
    $sd = Join-Path $env:SystemRoot 'SoftwareDistribution'
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $backup = $sd + '.bak-' + $stamp

    if ($DryRun) {
        Write-Host ('[dry-run] would stop {0}, rename {1} to {2}, then start the services again' -f ($services -join ', '), $sd, $backup)
        return
    }
    if (-not (Test-IsAdministrator)) {
        throw 'Resetting the update cache requires an elevated PowerShell session.'
    }
    foreach ($name in $services) {
        Stop-Service -Name $name -Force -ErrorAction SilentlyContinue
    }
    try {
        if (Test-Path -LiteralPath $sd) {
            Rename-Item -LiteralPath $sd -NewName (Split-Path -Leaf $backup) -ErrorAction Stop
            Write-Host ('Renamed {0} to {1}' -f $sd, $backup)
        } else {
            Write-Host ('{0} does not exist; nothing to rename.' -f $sd)
        }
    } finally {
        foreach ($name in $services) {
            Start-Service -Name $name -ErrorAction SilentlyContinue
        }
    }
    Write-Host 'Update cache reset. Run Windows Update again to download fresh copies of the updates.'
}

function Repair-SystemFiles {
    param([switch]$DryRun)
    $dism = Join-Path $env:SystemRoot 'System32\dism.exe'
    $sfc = Join-Path $env:SystemRoot 'System32\sfc.exe'
    if ($DryRun) {
        Write-Host ('[dry-run] would run: "{0}" /Online /Cleanup-Image /RestoreHealth /NoRestart' -f $dism)
        Write-Host ('[dry-run] would run: "{0}" /scannow' -f $sfc)
        return
    }
    if (-not (Test-IsAdministrator)) {
        throw 'System file repair requires an elevated PowerShell session.'
    }
    Write-Host 'Running DISM RestoreHealth. This can take several minutes...'
    $dismProc = Start-Process -FilePath $dism -ArgumentList '/Online', '/Cleanup-Image', '/RestoreHealth', '/NoRestart' -Wait -PassThru -NoNewWindow
    Write-Host ('DISM exit code: {0}' -f $dismProc.ExitCode)
    Write-Host 'Running sfc /scannow...'
    $sfcProc = Start-Process -FilePath $sfc -ArgumentList '/scannow' -Wait -PassThru -NoNewWindow
    Write-Host ('SFC exit code: {0}' -f $sfcProc.ExitCode)
    Write-Host 'Repair pass finished. Review the output above and reboot if DISM or SFC reported changes.'
}

Export-ModuleMember -Function Invoke-UpgradeDoctor, Write-Summary, Reset-UpdateCache, Repair-SystemFiles
