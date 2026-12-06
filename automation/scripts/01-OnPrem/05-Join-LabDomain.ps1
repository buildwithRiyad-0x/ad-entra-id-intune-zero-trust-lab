#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Run on CL01 (Windows 11): points DNS to DC01, renames the PC and joins it to OU=Windows11 (synced OU).
.DESCRIPTION
    Uses config\lab.config.psd1 when the repository is present, otherwise pass the parameters.
    After the reboot, sign in with a domain user (ex: CORP\emilie.roy): hybrid join and
    Intune auto-enrollment (GPO) start automatically.
.EXAMPLE
    PS C:\Lab> .\scripts\01-OnPrem\05-Join-LabDomain.ps1
.EXAMPLE
    PS C:\> .\05-Join-LabDomain.ps1 -DomainFqdn corp.zerotrust.internal -DcIPAddress 192.168.214.10 -ComputerName CL01 `
              -OUPath 'OU=Windows11,OU=Workstations,OU=CORP,DC=corp,DC=zerotrust,DC=internal'
#>
[CmdletBinding()]
param(
    [string]$DomainFqdn,
    [string]$DcIPAddress,
    [string]$ComputerName,
    [string]$OUPath
)

$ErrorActionPreference = 'Stop'
$cfgPath = Join-Path $PSScriptRoot '..\..\config\lab.config.psd1'
if (Test-Path $cfgPath) {
    $cfg = Import-PowerShellDataFile -Path $cfgPath
    if (-not $DomainFqdn)   { $DomainFqdn   = $cfg.OnPrem.DomainFqdn }
    if (-not $DcIPAddress)  { $DcIPAddress  = $cfg.OnPrem.DcIPAddress }
    if (-not $ComputerName) { $ComputerName = $cfg.OnPrem.ClientName }
    if (-not $OUPath) {
        $dcPart = ($DomainFqdn.Split('.') | ForEach-Object { "DC=$_" }) -join ','
        $OUPath = "OU=Windows11,OU=Workstations,OU=$($cfg.OnPrem.RootOU),$dcPart"
    }
}
foreach ($name in 'DomainFqdn', 'DcIPAddress', 'ComputerName', 'OUPath') {
    if (-not (Get-Variable -Name $name -ValueOnly)) { throw "Parameter -$name is required (no config file found)." }
}

$nic = Get-NetAdapter -Physical | Where-Object Status -eq 'Up' | Select-Object -First 1
Write-Host "==> DNS of '$($nic.Name)' -> $DcIPAddress" -ForegroundColor Cyan
Set-DnsClientServerAddress -InterfaceIndex $nic.ifIndex -ServerAddresses $DcIPAddress
Clear-DnsClientCache

Write-Host "==> Checking $DomainFqdn (DNS + LDAP)" -ForegroundColor Cyan
Resolve-DnsName -Name $DomainFqdn -Type A -ErrorAction Stop | Out-Null
if (-not (Test-NetConnection -ComputerName $DcIPAddress -Port 389 -InformationLevel Quiet)) { throw "LDAP 389 not reachable on $DcIPAddress" }

$cred = Get-Credential -Message "Account allowed to join $DomainFqdn (ex: $($DomainFqdn.Split('.')[0].ToUpper())\Administrator)"
$join = @{ DomainName = $DomainFqdn; OUPath = $OUPath; Credential = $cred; Force = $true; Restart = $true }
if ($env:COMPUTERNAME -ne $ComputerName) { $join.NewName = $ComputerName }

Write-Host "==> Joining $DomainFqdn as $ComputerName in $OUPath (reboot)" -ForegroundColor Cyan
Add-Computer @join
