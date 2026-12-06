#Requires -RunAsAdministrator
#Requires -Modules ActiveDirectory
<#
.SYNOPSIS
    Prepares AD DS for Microsoft Entra Connect Sync: routable UPN suffix, UPN/mail remediation,
    IdFix-style checks and the list of OUs to select in the Entra Connect wizard.
.DESCRIPTION
    The forest uses a non-routable name (corp.zerotrust.internal). Users get the tenant UPN suffix
    so that their on-prem UPN = their cloud sign-in name (required for SSO / PRT / Intune auto-enrollment).
    Admin accounts (OU=Admin) keep the internal suffix and are NOT synchronized.
.EXAMPLE
    PS C:\Lab> .\scripts\01-OnPrem\04-Set-HybridIdentityPrereqs.ps1
#>
[CmdletBinding()]
param([string]$ConfigPath)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..\..\src\ZTLab\ZTLab.psd1') -Force
Import-Module ActiveDirectory
$cfg = if ($ConfigPath) { Get-ZTLabConfig -Path $ConfigPath } else { Get-ZTLabConfig }
if ($cfg.Cloud.UpnSuffix -match 'CHANGEME') { throw 'Set Cloud.UpnSuffix in config\lab.config.psd1 first.' }

$suffix   = $cfg.Cloud.UpnSuffix
$domainDN = (Get-ADDomain).DistinguishedName
$rootDN   = "OU=$($cfg.OnPrem.RootOU),$domainDN"
$usersOU  = "OU=Users,$rootDN"

# ------------------------------------------------------------------ UPN suffix
Write-ZTLog "Forest UPN suffix: $suffix" -Level Step
$forest = Get-ADForest
if ($forest.UPNSuffixes -notcontains $suffix) {
    Set-ADForest -Identity $forest -UPNSuffixes @{ Add = $suffix }
    Write-ZTLog "UPN suffix '$suffix' added" -Level Ok
}

# ------------------------------------------------------------------ UPN + mail remediation
Write-ZTLog 'UPN / mail remediation for users in sync scope' -Level Step
$changed = 0
foreach ($u in Get-ADUser -SearchBase $usersOU -Filter * -Properties mail, displayName) {
    $target = "$($u.SamAccountName)@$suffix"
    if ($u.UserPrincipalName -ne $target -or $u.mail -ne $target) {
        Set-ADUser -Identity $u -UserPrincipalName $target -EmailAddress $target
        $changed++
    }
}
Write-ZTLog "$changed account(s) updated to *@$suffix" -Level Ok

# ------------------------------------------------------------------ IdFix-style checks
Write-ZTLog 'Pre-sync checks (IdFix-style)' -Level Step
$scope = @(Get-ADUser -SearchBase $usersOU -Filter * -Properties mail, displayName, proxyAddresses)
$issues = New-Object System.Collections.Generic.List[string]
foreach ($u in $scope) {
    $local = $u.UserPrincipalName.Split('@')[0]
    if ($local -notmatch "^[A-Za-z0-9.!#^~'_\-]+$") { $issues.Add("Invalid characters in UPN: $($u.UserPrincipalName)") }
    if ([string]::IsNullOrWhiteSpace($u.displayName)) { $issues.Add("Empty displayName: $($u.SamAccountName)") }
    if ($u.UserPrincipalName.Length -gt 113) { $issues.Add("UPN too long: $($u.UserPrincipalName)") }
}
$scope | Group-Object mail | Where-Object { $_.Name -and $_.Count -gt 1 } | ForEach-Object { $issues.Add("Duplicate mail: $($_.Name)") }
if ($issues.Count -eq 0) { Write-ZTLog "No blocking issue on $($scope.Count) users" -Level Ok }
else { $issues | ForEach-Object { Write-ZTLog $_ -Level Warn } }

# ------------------------------------------------------------------ Sync scope summary
$syncOUs = @(
    $usersOU
    "OU=Security,OU=Groups,$rootDN"
    "OU=Workstations,$rootDN"
)
Write-Host ''
Write-Host 'Entra Connect > Domain and OU filtering > select ONLY these OUs:' -ForegroundColor Cyan
$syncOUs | ForEach-Object {
    $count = @(Get-ADObject -SearchBase $_ -Filter "objectClass -eq 'user' -or objectClass -eq 'group' -or objectClass -eq 'computer'").Count
    Write-Host ("   [x] {0}   ({1} objects)" -f $_, $count)
}
Write-Host '   [ ] OU=Admin, OU=Groups\Resource, OU=Servers, OU=ServiceAccounts, OU=Disabled  -> NOT synchronized' -ForegroundColor DarkGray
Write-Host ''
Write-ZTLog 'Ready for Microsoft Entra Connect Sync (see automation\GUIDE-AUTOMATISE.md, phase 3)' -Level Ok
