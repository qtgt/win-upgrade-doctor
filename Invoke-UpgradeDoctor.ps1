[CmdletBinding()]
param(
    [string[]]$Fix,
    [switch]$DryRun,
    [string]$ReportPath,
    [switch]$Json
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
Import-Module (Join-Path $root 'lib\UpgradeDoctor.psm1') -Force

$actions = @()
foreach ($entry in @($Fix)) {
    foreach ($part in ([string]$entry -split ',')) {
        $name = $part.Trim()
        if ($name) { $actions += $name }
    }
}
$validActions = @('UpdateCache', 'SystemFiles')
foreach ($name in $actions) {
    if ($validActions -notcontains $name) {
        throw ("Unknown fix action '{0}'. Valid values: {1}" -f $name, ($validActions -join ', '))
    }
}

if ($actions.Count -gt 0) {
    foreach ($action in $actions) {
        if ($action -eq 'UpdateCache') {
            Reset-UpdateCache -DryRun:$DryRun
        }
        if ($action -eq 'SystemFiles') {
            Repair-SystemFiles -DryRun:$DryRun
        }
    }
    if ($DryRun) {
        exit 0
    }
}

$result = Invoke-UpgradeDoctor -Root $root

if ($Json) {
    $result | ConvertTo-Json -Depth 6
} else {
    Write-Summary -Result $result
}

if ($ReportPath) {
    if ([System.IO.Path]::IsPathRooted($ReportPath)) {
        $full = [System.IO.Path]::GetFullPath($ReportPath)
    } else {
        $full = [System.IO.Path]::GetFullPath((Join-Path (Get-Location).Path $ReportPath))
    }
    $result.Report | Set-Content -LiteralPath $full -Encoding UTF8
    Write-Host ('Report written to {0}' -f $full)
}

if ($result.Risk -eq 'High') {
    exit 1
}
exit 0
