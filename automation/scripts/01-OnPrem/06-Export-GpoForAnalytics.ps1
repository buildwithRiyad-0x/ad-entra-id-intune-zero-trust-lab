#Requires -Modules GroupPolicy
<#
.SYNOPSIS
    Exports the lab GPOs as XML for Intune "Group Policy analytics" (GPO -> Intune migration readiness).
.DESCRIPTION
    Intune admin center > Devices > Manage devices > Group Policy analytics > Import > select the XML files.
    The report shows which settings have an MDM equivalent (settings catalog) and can be migrated.
.EXAMPLE
    PS C:\Lab> .\scripts\01-OnPrem\06-Export-GpoForAnalytics.ps1
#>
[CmdletBinding()]
param(
    [string]$OutputPath = (Join-Path $PSScriptRoot '..\..\exports\gpo'),
    [string[]]$Name
)

$ErrorActionPreference = 'Stop'
Import-Module GroupPolicy
if (-not (Test-Path $OutputPath)) { New-Item -ItemType Directory -Path $OutputPath -Force | Out-Null }

$gpos = if ($Name) { $Name | ForEach-Object { Get-GPO -Name $_ } }
        else { Get-GPO -All | Where-Object { $_.DisplayName -like 'GPO-*' -or $_.DisplayName -eq 'Default Domain Policy' } }

foreach ($g in $gpos) {
    $file = Join-Path $OutputPath (($g.DisplayName -replace '[\\/:*?"<>|]', '_') + '.xml')
    Get-GPOReport -Guid $g.Id -ReportType Xml -Path $file
    Write-Host "[+] $($g.DisplayName) -> $file" -ForegroundColor Green
}
Write-Host "Import these XML files in Intune > Devices > Group Policy analytics." -ForegroundColor Cyan
