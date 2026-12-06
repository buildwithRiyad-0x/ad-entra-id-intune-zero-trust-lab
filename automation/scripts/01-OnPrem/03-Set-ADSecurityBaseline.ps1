#Requires -RunAsAdministrator
#Requires -Modules ActiveDirectory, GroupPolicy
<#
.SYNOPSIS
    AD DS security baseline + GPOs that bridge to Intune.
.DESCRIPTION
    - DNS client / forwarders
    - AD Recycle Bin
    - Default domain password policy + Fine-Grained Password Policy for Tier 0
    - Tier 0 admins -> Protected Users (RID 525)
    - KDS root key (gMSA / DPAPI-NG prerequisite)
    - Windows LAPS schema + AD-backed LAPS GPO for servers (workstations use Entra-backed LAPS via Intune)
    - GPO "MDM auto-enrollment" (hybrid joined -> Intune) and "Workstation hardening" (LLMNR off, PowerShell logging)
    Idempotent.
.EXAMPLE
    PS C:\Lab> .\scripts\01-OnPrem\03-Set-ADSecurityBaseline.ps1
#>
[CmdletBinding()]
param([string]$ConfigPath)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..\..\src\ZTLab\ZTLab.psd1') -Force
Import-Module ActiveDirectory, GroupPolicy
$cfg = if ($ConfigPath) { Get-ZTLabConfig -Path $ConfigPath } else { Get-ZTLabConfig }
$op  = $cfg.OnPrem

$domain   = Get-ADDomain
$domainDN = $domain.DistinguishedName
$rootDN   = "OU=$($op.RootOU),$domainDN"
$wksOU    = "OU=Workstations,$rootDN"
$srvOU    = "OU=Servers,$rootDN"

function Get-OrNewGPO([string]$Name, [string]$Comment) {
    try { return Get-GPO -Name $Name -ErrorAction Stop }
    catch {
        Write-ZTLog "GPO created: $Name" -Level Ok
        return New-GPO -Name $Name -Comment $Comment
    }
}
function Set-GPOLink([string]$Name, [string]$Target) {
    $links = @((Get-GPInheritance -Target $Target).GpoLinks | ForEach-Object { $_.DisplayName })
    if ($links -notcontains $Name) {
        New-GPLink -Name $Name -Target $Target -LinkEnabled Yes | Out-Null
        Write-ZTLog "GPO '$Name' linked to $Target" -Level Ok
    }
}

# ------------------------------------------------------------------ DNS
Write-ZTLog 'DNS client and forwarders' -Level Step
$nic = Get-NetAdapter -Physical | Where-Object Status -eq 'Up' | Select-Object -First 1
Set-DnsClientServerAddress -InterfaceIndex $nic.ifIndex -ServerAddresses @($op.DcIPAddress, '127.0.0.1')
Set-DnsServerForwarder -IPAddress $op.DnsForwarders | Out-Null

# ------------------------------------------------------------------ Recycle Bin
Write-ZTLog 'AD Recycle Bin' -Level Step
$rb = Get-ADOptionalFeature -Filter "Name -eq 'Recycle Bin Feature'"
if (@($rb.EnabledScopes).Count -eq 0) {
    Enable-ADOptionalFeature -Identity $rb -Scope ForestOrConfigurationSet -Target (Get-ADForest).Name -Confirm:$false
    Write-ZTLog 'AD Recycle Bin enabled' -Level Ok
}

# ------------------------------------------------------------------ Password policies
Write-ZTLog 'Password policies (domain + Tier 0 FGPP)' -Level Step
Set-ADDefaultDomainPasswordPolicy -Identity $domain.DNSRoot -MinPasswordLength 14 -ComplexityEnabled $true `
    -LockoutThreshold 10 -LockoutDuration '00:15:00' -LockoutObservationWindow '00:15:00' -PasswordHistoryCount 24

if (-not (Get-ADFineGrainedPasswordPolicy -Filter "Name -eq 'FGPP-Tier0-Admins'")) {
    New-ADFineGrainedPasswordPolicy -Name 'FGPP-Tier0-Admins' -Precedence 10 -MinPasswordLength 20 -ComplexityEnabled $true `
        -PasswordHistoryCount 24 -MinPasswordAge '1.00:00:00' -MaxPasswordAge '180.00:00:00' `
        -LockoutThreshold 5 -LockoutDuration '00:30:00' -LockoutObservationWindow '00:30:00' `
        -ReversibleEncryptionEnabled $false -ProtectedFromAccidentalDeletion $true
    Write-ZTLog 'FGPP-Tier0-Admins created (20 chars min, lockout 5)' -Level Ok
}
Add-ADFineGrainedPasswordPolicySubject -Identity 'FGPP-Tier0-Admins' -Subjects 'GG-T0-Admins' -ErrorAction SilentlyContinue

# ------------------------------------------------------------------ Protected Users
Write-ZTLog 'Tier 0 accounts -> Protected Users' -Level Step
$protectedUsers = Get-ADGroup -Identity "$($domain.DomainSID)-525"
$t0Members = @(Get-ADGroupMember -Identity 'GG-T0-Admins' | Where-Object objectClass -eq 'user')
if ($t0Members.Count -gt 0) { Add-ADGroupMember -Identity $protectedUsers -Members $t0Members -ErrorAction SilentlyContinue }

# ------------------------------------------------------------------ KDS root key
if (-not (Get-KdsRootKey)) {
    # Lab only: back-dated so it is usable immediately (production: wait 10 h for replication)
    Add-KdsRootKey -EffectiveTime ((Get-Date).AddHours(-10)) | Out-Null
    Write-ZTLog 'KDS root key created (gMSA / LAPS encryption prerequisite)' -Level Ok
}

# ------------------------------------------------------------------ Windows LAPS (AD) for servers
Write-ZTLog 'Windows LAPS - AD schema + server GPO (workstations use Entra-backed LAPS via Intune)' -Level Step
if (Get-Command Update-LapsADSchema -ErrorAction SilentlyContinue) {
    Update-LapsADSchema -Confirm:$false
    Set-LapsADComputerSelfPermission -Identity $srvOU | Out-Null

    $lapsGpo = 'GPO-Servers-WindowsLAPS'
    Get-OrNewGPO $lapsGpo 'Windows LAPS - back up the local admin password to AD DS (encrypted)' | Out-Null
    $lapsKey = 'HKLM\Software\Microsoft\Windows\CurrentVersion\Policies\LAPS'
    Set-GPRegistryValue -Name $lapsGpo -Key $lapsKey -ValueName 'BackupDirectory'             -Type DWord -Value 2  | Out-Null
    Set-GPRegistryValue -Name $lapsGpo -Key $lapsKey -ValueName 'PasswordAgeDays'             -Type DWord -Value 30 | Out-Null
    Set-GPRegistryValue -Name $lapsGpo -Key $lapsKey -ValueName 'PasswordLength'              -Type DWord -Value 20 | Out-Null
    Set-GPRegistryValue -Name $lapsGpo -Key $lapsKey -ValueName 'PasswordComplexity'          -Type DWord -Value 4  | Out-Null
    Set-GPRegistryValue -Name $lapsGpo -Key $lapsKey -ValueName 'ADPasswordEncryptionEnabled' -Type DWord -Value 1  | Out-Null
    Set-GPOLink $lapsGpo $srvOU
}
else { Write-ZTLog 'Windows LAPS cmdlets not found (install the latest cumulative update) - skipped' -Level Warn }

# ------------------------------------------------------------------ GPO: MDM auto-enrollment
Write-ZTLog 'GPO - automatic MDM enrollment (hybrid joined devices -> Intune)' -Level Step
$mdmGpo = 'GPO-Workstations-MDM-AutoEnrollment'
Get-OrNewGPO $mdmGpo 'Enable automatic MDM enrollment using default Microsoft Entra credentials (User Credential)' | Out-Null
$mdmKey = 'HKLM\SOFTWARE\Policies\Microsoft\Windows\CurrentVersion\MDM'
Set-GPRegistryValue -Name $mdmGpo -Key $mdmKey -ValueName 'AutoEnrollMDM'        -Type DWord -Value 1 | Out-Null
Set-GPRegistryValue -Name $mdmGpo -Key $mdmKey -ValueName 'UseAADCredentialType' -Type DWord -Value 1 | Out-Null
Set-GPOLink $mdmGpo $wksOU

# ------------------------------------------------------------------ GPO: workstation hardening
Write-ZTLog 'GPO - workstation hardening (LLMNR off, PowerShell logging)' -Level Step
$hardGpo = 'GPO-Workstations-Hardening'
Get-OrNewGPO $hardGpo 'Disable LLMNR (poisoning / Responder) + PowerShell script block and module logging' | Out-Null
Set-GPRegistryValue -Name $hardGpo -Key 'HKLM\Software\Policies\Microsoft\Windows NT\DNSClient' -ValueName 'EnableMulticast' -Type DWord -Value 0 | Out-Null
Set-GPRegistryValue -Name $hardGpo -Key 'HKLM\Software\Policies\Microsoft\Windows\PowerShell\ScriptBlockLogging' -ValueName 'EnableScriptBlockLogging' -Type DWord -Value 1 | Out-Null
Set-GPRegistryValue -Name $hardGpo -Key 'HKLM\Software\Policies\Microsoft\Windows\PowerShell\ModuleLogging' -ValueName 'EnableModuleLogging' -Type DWord -Value 1 | Out-Null
Set-GPRegistryValue -Name $hardGpo -Key 'HKLM\Software\Policies\Microsoft\Windows\PowerShell\ModuleLogging\ModuleNames' -ValueName '*' -Type String -Value '*' | Out-Null
Set-GPOLink $hardGpo $wksOU

Write-ZTLog 'Security baseline applied. Next: 04-Set-HybridIdentityPrereqs.ps1' -Level Ok
