<#
.SYNOPSIS
    Prepares the admin workstation (your Windows 11 host): PowerShell 7 + PowerShell modules.
.DESCRIPTION
    Run once in Windows PowerShell (installs PowerShell 7 via winget), then run again from pwsh
    to install the modules in the PowerShell 7 scope. Everything is installed for the current user.
      - Microsoft.Graph.Authentication : Connect-MgGraph / Invoke-MgGraphRequest (all Graph calls)
      - Az.Accounts / Az.Resources     : ARM deployment + Entra diagnostic settings
      - Pester 5 / PSScriptAnalyzer    : tests and linting (same as the GitHub Actions pipeline)
.EXAMPLE
    PS> .\scripts\00-Host\Install-LabPrerequisites.ps1
#>
[CmdletBinding()]
param([switch]$SkipPowerShell7)

$ErrorActionPreference = 'Stop'

if ($PSVersionTable.PSVersion.Major -lt 7) {
    if (-not $SkipPowerShell7 -and -not (Get-Command pwsh -ErrorAction SilentlyContinue)) {
        Write-Host '==> Installing PowerShell 7 (winget)...' -ForegroundColor Cyan
        winget install --id Microsoft.PowerShell --source winget --accept-package-agreements --accept-source-agreements
    }
    Write-Host '[!] Open a NEW "PowerShell 7" (pwsh) window and run this script again to install the modules.' -ForegroundColor Yellow
    return
}

[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
Set-PSRepository -Name PSGallery -InstallationPolicy Trusted

$modules = @(
    @{ Name = 'Microsoft.Graph.Authentication'; Min = '2.25.0' }
    @{ Name = 'Az.Accounts';                    Min = '3.0.0' }
    @{ Name = 'Az.Resources';                   Min = '7.0.0' }
    @{ Name = 'Pester';                         Min = '5.6.0' }
    @{ Name = 'PSScriptAnalyzer';               Min = '1.22.0' }
)

foreach ($m in $modules) {
    $installed = Get-Module -ListAvailable -Name $m.Name | Sort-Object Version -Descending | Select-Object -First 1
    if ($installed -and $installed.Version -ge [version]$m.Min) {
        Write-Host ("[+] {0} {1} already installed" -f $m.Name, $installed.Version) -ForegroundColor Green
        continue
    }
    Write-Host ("==> Installing {0} (>= {1})" -f $m.Name, $m.Min) -ForegroundColor Cyan
    $params = @{ Name = $m.Name; MinimumVersion = $m.Min; Scope = 'CurrentUser'; Force = $true; AllowClobber = $true }
    if ($m.Name -eq 'Pester') { $params.SkipPublisherCheck = $true }
    Install-Module @params
}

Write-Host ''
Write-Host 'Optional tools:' -ForegroundColor Cyan
Write-Host '  - Win32 Content Prep Tool (IntuneWinAppUtil.exe): https://github.com/microsoft/Microsoft-Win32-Content-Prep-Tool'
Write-Host '  - Azure CLI / Bicep are NOT required (ARM JSON template is deployed with Az PowerShell or Cloud Shell).'
Write-Host ''
Write-Host '[+] Host ready. Next: edit config\lab.config.psd1 (TenantDomain / UpnSuffix).' -ForegroundColor Green
