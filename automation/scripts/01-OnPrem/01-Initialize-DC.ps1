#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Builds DC01. Stage 1: time zone, static IP, rename (reboot). Stage 2: AD DS + DNS, new forest (reboot).
.DESCRIPTION
    Idempotent - run it, let the VM reboot, log on, run it again.
    Run on the Windows Server VM, in Windows PowerShell 5.1 as Administrator.
.EXAMPLE
    PS C:\Lab> Set-ExecutionPolicy -Scope Process Bypass -Force
    PS C:\Lab> .\scripts\01-OnPrem\01-Initialize-DC.ps1
#>
[CmdletBinding()]
param([string]$ConfigPath)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..\..\src\ZTLab\ZTLab.psd1') -Force
$cfg = if ($ConfigPath) { Get-ZTLabConfig -Path $ConfigPath } else { Get-ZTLabConfig }
$op  = $cfg.OnPrem

$cs = Get-CimInstance -ClassName Win32_ComputerSystem
if ($cs.DomainRole -ge 4) {
    Write-ZTLog "$env:COMPUTERNAME is already a domain controller of '$($cs.Domain)'. Next: 02-New-ADTieredStructure.ps1" -Level Ok
    return
}
if ((Get-CimInstance -ClassName Win32_OperatingSystem).ProductType -eq 1) { throw 'Run this script on Windows Server, not on a client OS.' }

# ------------------------------------------------------------------ Stage 1
Write-ZTLog 'Stage 1 - time zone, static IP, computer name' -Level Step
Set-TimeZone -Id $cfg.Lab.TimeZone

$nic = Get-NetAdapter -Physical | Where-Object Status -eq 'Up' | Select-Object -First 1
if (-not $nic) { throw 'No connected network adapter found.' }

$currentIPs = @(Get-NetIPAddress -InterfaceIndex $nic.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue | ForEach-Object { $_.IPAddress })
if ($currentIPs -notcontains $op.DcIPAddress) {
    Write-ZTLog "Static IP $($op.DcIPAddress)/$($op.PrefixLength), gateway $($op.Gateway) on '$($nic.Name)'"
    Set-NetIPInterface -InterfaceIndex $nic.ifIndex -Dhcp Disabled
    Remove-NetIPAddress -InterfaceIndex $nic.ifIndex -AddressFamily IPv4 -Confirm:$false -ErrorAction SilentlyContinue
    Remove-NetRoute -InterfaceIndex $nic.ifIndex -AddressFamily IPv4 -Confirm:$false -ErrorAction SilentlyContinue
    New-NetIPAddress -InterfaceIndex $nic.ifIndex -IPAddress $op.DcIPAddress -PrefixLength $op.PrefixLength -DefaultGateway $op.Gateway | Out-Null
}
# Until the DNS role exists, resolve names through the VMware NAT DNS proxy
Set-DnsClientServerAddress -InterfaceIndex $nic.ifIndex -ServerAddresses $op.Gateway

if ($env:COMPUTERNAME -ne $op.DcName) {
    Rename-Computer -NewName $op.DcName -Force
    Write-ZTLog "Renamed to $($op.DcName). Rebooting in 15 s - log on again and re-run this script." -Level Warn
    Start-Sleep -Seconds 15
    Restart-Computer -Force
    return
}

# ------------------------------------------------------------------ Stage 2
Write-ZTLog 'Stage 2 - AD DS + DNS roles, new forest' -Level Step
Install-WindowsFeature -Name AD-Domain-Services, DNS, GPMC -IncludeManagementTools | Out-Null
Import-Module ADDSDeployment

$dsrm = Read-Host -AsSecureString 'Directory Services Restore Mode (DSRM) password'
Write-ZTLog "Creating forest $($op.DomainFqdn) (NetBIOS $($op.DomainNetBios)). The server reboots automatically." -Level Warn

Install-ADDSForest `
    -DomainName $op.DomainFqdn `
    -DomainNetbiosName $op.DomainNetBios `
    -ForestMode WinThreshold `
    -DomainMode WinThreshold `
    -InstallDns `
    -SafeModeAdministratorPassword $dsrm `
    -Force
