#Requires -RunAsAdministrator
#Requires -Modules ActiveDirectory
<#
.SYNOPSIS
    Creates a tiered AD DS structure: OUs (Tier 0/1/2 admin model), users from CSV,
    AGDLP groups, separate admin accounts and helpdesk delegation.
.DESCRIPTION
    Idempotent - existing objects are skipped.

    OU=CORP
    ├── Admin            (NOT synchronized - tier model)
    │   ├── Tier0        Accounts / Groups   (Domain Admins via GG-T0-Admins, Protected Users)
    │   ├── Tier1        Accounts / Groups   (server admins)
    │   └── Tier2        Accounts / Groups   (helpdesk - delegated password reset on OU=Users)
    ├── Users\<Dept>     (synchronized)
    ├── Groups\Security  (synchronized - licensing, Intune targeting)
    ├── Groups\Resource  (NOT synchronized - domain local groups, AGDLP)
    ├── Workstations\Windows11 (synchronized - hybrid join)
    ├── Servers, ServiceAccounts, Disabled
.EXAMPLE
    PS C:\Lab> .\scripts\01-OnPrem\02-New-ADTieredStructure.ps1
#>
[CmdletBinding()]
param(
    [string]$ConfigPath,
    [string]$UsersCsv = (Join-Path $PSScriptRoot '..\..\config\users.csv'),
    [securestring]$DefaultPassword
)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..\..\src\ZTLab\ZTLab.psd1') -Force
Import-Module ActiveDirectory
$cfg = if ($ConfigPath) { Get-ZTLabConfig -Path $ConfigPath } else { Get-ZTLabConfig }
$op  = $cfg.OnPrem

$domain   = Get-ADDomain
$domainDN = $domain.DistinguishedName
$root     = $op.RootOU
$users    = @(Import-Csv -Path $UsersCsv -Encoding UTF8)
$depts    = @($users | ForEach-Object { $_.Department } | Sort-Object -Unique)

function ConvertTo-OUDN([string]$Path) {
    # 'CORP/Admin/Tier0' -> 'OU=Tier0,OU=Admin,OU=CORP,DC=corp,DC=...'
    $parts = $Path.Split('/')
    [array]::Reverse($parts)
    (($parts | ForEach-Object { "OU=$_" }) -join ',') + ",$domainDN"
}

function New-LabGroup {
    param([string]$Name, [ValidateSet('Global', 'DomainLocal', 'Universal')][string]$Scope, [string]$OUPath, [string]$Description)
    $g = Get-ADGroup -Filter "Name -eq '$Name'" -ErrorAction SilentlyContinue
    if (-not $g) {
        $g = New-ADGroup -Name $Name -SamAccountName $Name -GroupScope $Scope -GroupCategory Security `
            -Path (ConvertTo-OUDN $OUPath) -Description $Description -PassThru
        Write-ZTLog "Group created: $Name ($Scope)" -Level Ok
    }
    return $g
}

# ------------------------------------------------------------------ OUs
Write-ZTLog 'Organizational units' -Level Step
$ouPaths = New-Object System.Collections.Generic.List[string]
@(
    $root
    "$root/Admin", "$root/Admin/Tier0", "$root/Admin/Tier0/Accounts", "$root/Admin/Tier0/Groups"
    "$root/Admin/Tier1", "$root/Admin/Tier1/Accounts", "$root/Admin/Tier1/Groups"
    "$root/Admin/Tier2", "$root/Admin/Tier2/Accounts", "$root/Admin/Tier2/Groups"
    "$root/Users"
    "$root/Groups", "$root/Groups/Security", "$root/Groups/Resource"
    "$root/Workstations", "$root/Workstations/Windows11"
    "$root/Servers", "$root/ServiceAccounts", "$root/Disabled"
) | ForEach-Object { $ouPaths.Add($_) }
foreach ($d in $depts) { $ouPaths.Add("$root/Users/$d") }

foreach ($p in $ouPaths) {
    $dn = ConvertTo-OUDN $p
    if (Get-ADOrganizationalUnit -Filter "DistinguishedName -eq '$dn'" -ErrorAction SilentlyContinue) { continue }
    $name   = $p.Split('/')[-1]
    $parent = $dn.Substring($dn.IndexOf(',') + 1)
    New-ADOrganizationalUnit -Name $name -Path $parent -ProtectedFromAccidentalDeletion $true
    Write-ZTLog "OU created: $dn" -Level Ok
}

# ------------------------------------------------------------------ Groups
Write-ZTLog 'Groups (AGDLP + tiering)' -Level Step
$gAll   = New-LabGroup -Name $cfg.Groups.AllStaff -Scope Global -OUPath "$root/Groups/Security" -Description 'All employees - group-based licensing + Intune compliance (synced)'
$gPilot = New-LabGroup -Name $cfg.Groups.Pilot    -Scope Global -OUPath "$root/Groups/Security" -Description 'Intune pilot ring (synced)'
$gT0    = New-LabGroup -Name 'GG-T0-Admins'       -Scope Global -OUPath "$root/Admin/Tier0/Groups" -Description 'Tier 0 - forest/domain admins (NOT synced)'
$gT1    = New-LabGroup -Name 'GG-T1-ServerAdmins' -Scope Global -OUPath "$root/Admin/Tier1/Groups" -Description 'Tier 1 - server admins (NOT synced)'
$gT2    = New-LabGroup -Name 'GG-T2-Helpdesk'     -Scope Global -OUPath "$root/Admin/Tier2/Groups" -Description 'Tier 2 - helpdesk, delegated password reset (NOT synced)'
$tierGroups = @{ 0 = $gT0; 1 = $gT1; 2 = $gT2 }

$deptGroups = @{}
foreach ($d in $depts) {
    $gg = New-LabGroup -Name "GG-ZT-Dept-$d"   -Scope Global      -OUPath "$root/Groups/Security" -Description "Department $d (synced)"
    $dl = New-LabGroup -Name "DL-ZT-FS-$d-RW"  -Scope DomainLocal -OUPath "$root/Groups/Resource" -Description "File share $d - Modify (AGDLP, not synced)"
    Add-ADGroupMember -Identity $dl -Members $gg -ErrorAction SilentlyContinue
    $deptGroups[$d] = $gg
}

# Tier 0 group -> Domain Admins (well-known RID 512, works on any OS language)
$domainAdmins = Get-ADGroup -Identity "$($domain.DomainSID)-512"
Add-ADGroupMember -Identity $domainAdmins -Members $gT0 -ErrorAction SilentlyContinue

# ------------------------------------------------------------------ Users
Write-ZTLog 'Standard user accounts' -Level Step
if (-not $DefaultPassword) {
    $DefaultPassword = Read-Host -AsSecureString 'Initial password for the lab users (passphrase, 16+ characters)'
}
$created = 0
foreach ($u in $users) {
    $sam = Get-ZTSamAccountName -GivenName $u.GivenName -Surname $u.Surname
    $display = "$($u.GivenName) $($u.Surname)"
    $adUser = Get-ADUser -Filter "SamAccountName -eq '$sam'" -ErrorAction SilentlyContinue
    if (-not $adUser) {
        $adUser = New-ADUser -Name $display -GivenName $u.GivenName -Surname $u.Surname -DisplayName $display `
            -SamAccountName $sam -UserPrincipalName "$sam@$($op.DomainFqdn)" `
            -Department $u.Department -Title $u.Title -Office $u.Office -City $u.Office -Country 'CA' `
            -Company $cfg.Lab.Name -Path (ConvertTo-OUDN "$root/Users/$($u.Department)") `
            -AccountPassword $DefaultPassword -Enabled $true -ChangePasswordAtLogon $false -PassThru
        $created++
    }
    Add-ADGroupMember -Identity $gAll -Members $adUser -ErrorAction SilentlyContinue
    Add-ADGroupMember -Identity $deptGroups[$u.Department] -Members $adUser -ErrorAction SilentlyContinue
    if ($u.Pilot -eq 'Y') { Add-ADGroupMember -Identity $gPilot -Members $adUser -ErrorAction SilentlyContinue }
}
Write-ZTLog "$created user(s) created, $($users.Count) in CSV" -Level Ok

# ------------------------------------------------------------------ Admin accounts (separate identities)
Write-ZTLog 'Tiered admin accounts (separate from daily accounts, never synced)' -Level Step
$adminSecrets = @()
foreach ($u in ($users | Where-Object { $_.AdminTier -match '^[0-2]$' })) {
    $tier = [int]$u.AdminTier
    $sam = ('t{0}-{1}{2}' -f $tier, (Remove-ZTDiacritic $u.GivenName).Substring(0, 1), (Remove-ZTDiacritic $u.Surname)).ToLowerInvariant() -replace '[^a-z0-9\-]', ''
    if ($sam.Length -gt 20) { $sam = $sam.Substring(0, 20) }

    $adm = Get-ADUser -Filter "SamAccountName -eq '$sam'" -ErrorAction SilentlyContinue
    if (-not $adm) {
        $plain = New-ZTRandomPassword -Length 24
        $adm = New-ADUser -Name "ADM T$tier - $($u.GivenName) $($u.Surname)" -DisplayName "ADM T$tier - $($u.GivenName) $($u.Surname)" `
            -SamAccountName $sam -UserPrincipalName "$sam@$($op.DomainFqdn)" `
            -Description "Tier $tier admin account - NOT synchronized to Entra ID" `
            -Path (ConvertTo-OUDN "$root/Admin/Tier$tier/Accounts") `
            -AccountPassword (ConvertTo-ZTSecureString $plain) -Enabled $true -AccountNotDelegated $true -PassThru
        $adminSecrets += [pscustomobject]@{ Account = "$($op.DomainNetBios)\$sam"; Tier = $tier; Password = $plain }
    }
    Add-ADGroupMember -Identity $tierGroups[$tier] -Members $adm -ErrorAction SilentlyContinue
}

# ------------------------------------------------------------------ Delegation (Tier 2 helpdesk)
Write-ZTLog 'Delegation: GG-T2-Helpdesk can reset passwords / unlock accounts in OU=Users' -Level Step
$usersOU = ConvertTo-OUDN "$root/Users"
$helpdesk = "$($op.DomainNetBios)\GG-T2-Helpdesk"
foreach ($ace in @("${helpdesk}:CA;Reset Password;user", "${helpdesk}:RPWP;pwdLastSet;user", "${helpdesk}:RPWP;lockoutTime;user")) {
    & dsacls.exe $usersOU /I:S /G $ace | Out-Null
    if ($LASTEXITCODE -ne 0) { Write-ZTLog "dsacls failed for '$ace' (exit $LASTEXITCODE)" -Level Warn }
}

# ------------------------------------------------------------------ Summary
Write-ZTLog 'AD structure ready' -Level Ok
if ($adminSecrets.Count -gt 0) {
    Write-Host ''
    Write-Host 'NEW ADMIN ACCOUNTS - shown ONCE, store them in your password manager:' -ForegroundColor Yellow
    $adminSecrets | Format-Table -AutoSize | Out-String | Write-Host
}
Write-ZTLog 'Next: 03-Set-ADSecurityBaseline.ps1' -Level Info
