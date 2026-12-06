<#
.SYNOPSIS
    Creates the emergency access (break-glass) accounts and the protected CA exclusion group.
.DESCRIPTION
    - SG-CA-Exclusion-EmergencyAccess : role-assignable security group (isAssignableToRole = true)
      -> only Privileged Role Administrators / Global Administrators can change its membership.
    - ea-breakglass01..N@<tenant>.onmicrosoft.com : cloud-only, permanent Global Administrator,
      password never expires, excluded from every Conditional Access policy.
    Passwords are displayed ONCE. Then register a FIDO2 key / passkey on each account
    (mandatory MFA for admin portals also applies to break-glass accounts).
    Sign-ins of these accounts raise an alert (infra\azuredeploy.json -> alert-breakglass-signin).
.EXAMPLE
    PS> .\scripts\02-Entra\11-New-EmergencyAccess.ps1
#>
[CmdletBinding(SupportsShouldProcess)]
param()

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..\..\src\ZTLab\ZTLab.psd1') -Force
$cfg = Get-ZTLabConfig
Assert-ZTGraphConnection

$c = $cfg.Cloud
$groupName = $cfg.Groups.EmergencyExclusion

# ------------------------------------------------------------------ Exclusion group
Write-ZTLog "Role-assignable exclusion group $groupName" -Level Step
$group = Get-ZTGroupByName -Name $groupName
if (-not $group -and $PSCmdlet.ShouldProcess($groupName, 'Create role-assignable group')) {
    $group = Invoke-ZTGraph -Method POST -Uri 'v1.0/groups' -Body @{
        displayName        = $groupName
        description        = 'Emergency access accounts - excluded from ALL Conditional Access policies. Role-assignable = protected membership.'
        mailEnabled        = $false
        mailNickname       = 'sg-ca-exclusion-ea'
        securityEnabled    = $true
        isAssignableToRole = $true
    }
    Write-ZTLog 'Group created (isAssignableToRole = true)' -Level Ok
}

$ga = Resolve-ZTDirectoryRole -DisplayName 'Global Administrator'
$secrets = @()

for ($i = 1; $i -le $c.EmergencyAccessCount; $i++) {
    $upn = '{0}{1:00}@{2}' -f $c.EmergencyAccessPrefix, $i, $c.TenantDomain
    Write-ZTLog "Emergency access account $upn" -Level Step

    $user = $null
    try { $user = Invoke-ZTGraph -Uri "v1.0/users/$($upn)?`$select=id,userPrincipalName,onPremisesSyncEnabled" } catch { $user = $null }

    if (-not $user -and $PSCmdlet.ShouldProcess($upn, 'Create emergency access account')) {
        $plain = New-ZTRandomPassword -Length 40
        $user = Invoke-ZTGraph -Method POST -Uri 'v1.0/users' -Body @{
            accountEnabled    = $true
            displayName       = ('Emergency Access {0:00}' -f $i)
            mailNickname      = ('{0}{1:00}' -f $c.EmergencyAccessPrefix, $i)
            userPrincipalName = $upn
            usageLocation     = $c.UsageLocation
            passwordPolicies  = 'DisablePasswordExpiration'
            passwordProfile   = @{ forceChangePasswordNextSignIn = $false; password = $plain }
        }
        $secrets += [pscustomobject]@{ Account = $upn; Password = $plain }
        Write-ZTLog 'Account created (cloud-only)' -Level Ok
        Start-Sleep -Seconds 5   # replication before role/group operations
    }
    if (-not $user) { continue }

    if (Add-ZTGroupMember -GroupId $group.id -MemberId $user.id) { Write-ZTLog "Added to $groupName" -Level Ok }

    $filter = "principalId eq '$($user.id)' and roleDefinitionId eq '$($ga.TemplateId)'"
    $assigned = @(Invoke-ZTGraph -Uri "v1.0/roleManagement/directory/roleAssignments?`$filter=$filter" -All)
    if ($assigned.Count -eq 0 -and $PSCmdlet.ShouldProcess($upn, 'Assign Global Administrator (permanent)')) {
        Invoke-ZTGraph -Method POST -Uri 'v1.0/roleManagement/directory/roleAssignments' -Body @{
            principalId      = $user.id
            roleDefinitionId = $ga.TemplateId
            directoryScopeId = '/'
        } | Out-Null
        Write-ZTLog 'Global Administrator assigned (permanent active - by design for break-glass)' -Level Ok
    }
}

if ($secrets.Count -gt 0) {
    Write-Host ''
    Write-Host '=== EMERGENCY ACCESS PASSWORDS - shown ONCE ===' -ForegroundColor Yellow
    Write-Host 'Store them offline (password manager vault + sealed paper copy). Then register a FIDO2 key / passkey on each account.' -ForegroundColor Yellow
    $secrets | Format-Table -AutoSize | Out-String | Write-Host
}
Write-ZTLog 'Next: 12-New-EntraGroups.ps1' -Level Info
