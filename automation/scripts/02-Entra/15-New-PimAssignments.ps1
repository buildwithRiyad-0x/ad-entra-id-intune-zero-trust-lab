<#
.SYNOPSIS
    Zero standing access: cloud-only admin account with PIM-eligible roles (Entra ID P2).
.DESCRIPTION
    Creates adm.cloudops@<tenant> (cloud-only, separate from the daily synced account) and makes it
    ELIGIBLE (not active) for the roles listed in Cloud.CloudAdmin.EligibleRoles for 180 days.
    Activation settings (MFA / justification / approval for Global Administrator) are set in the portal:
    Entra admin center > Identity Governance > Privileged Identity Management > Microsoft Entra roles > Settings.
.EXAMPLE
    PS> .\scripts\02-Entra\15-New-PimAssignments.ps1
#>
[CmdletBinding(SupportsShouldProcess)]
param([string]$Duration = 'P180D')

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..\..\src\ZTLab\ZTLab.psd1') -Force
$cfg = Get-ZTLabConfig
Assert-ZTGraphConnection

if (-not (Test-ZTServicePlan -ServicePlanName 'AAD_PREMIUM_P2')) {
    Write-ZTLog 'No active Entra ID P2 service plan (AAD_PREMIUM_P2) in this tenant - PIM skipped. Activate an Entra ID P2 / Microsoft 365 E5 trial.' -Level Warn
    return
}

$ca  = $cfg.Cloud.CloudAdmin
$upn = "$($ca.UserName)@$($cfg.Cloud.TenantDomain)"

Write-ZTLog "Cloud-only admin $upn" -Level Step
$user = $null
try { $user = Invoke-ZTGraph -Uri "v1.0/users/$($upn)?`$select=id,userPrincipalName" } catch { $user = $null }
if (-not $user -and $PSCmdlet.ShouldProcess($upn, 'Create cloud-only admin')) {
    $plain = New-ZTRandomPassword -Length 24
    $user = Invoke-ZTGraph -Method POST -Uri 'v1.0/users' -Body @{
        accountEnabled    = $true
        displayName       = $ca.DisplayName
        mailNickname      = ($ca.UserName -replace '[^a-zA-Z0-9]', '')
        userPrincipalName = $upn
        usageLocation     = $cfg.Cloud.UsageLocation
        passwordProfile   = @{ forceChangePasswordNextSignIn = $true; password = $plain }
    }
    Write-Host "Initial password for $upn (change at first sign-in, then register MFA + passkey): $plain" -ForegroundColor Yellow
    Start-Sleep -Seconds 5
}
if (-not $user) { return }

$existing = @(Invoke-ZTGraph -Uri "v1.0/roleManagement/directory/roleEligibilitySchedules?`$filter=principalId eq '$($user.id)'" -All |
        ForEach-Object { $_.roleDefinitionId })

foreach ($role in Resolve-ZTDirectoryRole -DisplayName $ca.EligibleRoles -SkipMissing) {
    if ($existing -contains $role.TemplateId) { Write-ZTLog "Already eligible: $($role.DisplayName)"; continue }
    if (-not $PSCmdlet.ShouldProcess($upn, "Eligible for $($role.DisplayName) ($Duration)")) { continue }
    Invoke-ZTGraph -Method POST -Uri 'v1.0/roleManagement/directory/roleEligibilityScheduleRequests' -Body @{
        action           = 'adminAssign'
        justification    = 'ZT Lab - just-in-time administration (zero standing access)'
        roleDefinitionId = $role.TemplateId
        directoryScopeId = '/'
        principalId      = $user.id
        scheduleInfo     = @{
            startDateTime = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
            expiration    = @{ type = 'afterDuration'; duration = $Duration }
        }
    } | Out-Null
    Write-ZTLog "Eligible: $($role.DisplayName)" -Level Ok
}

Write-Host ''
Write-Host 'Portal (2 min): PIM > Microsoft Entra roles > Settings > Global Administrator > Edit:' -ForegroundColor Cyan
Write-Host '  Activation max duration 2 h | Require MFA (or authentication context) | Require justification | Require approval (approver: you)' -ForegroundColor Cyan
Write-Host 'Demo: sign in as adm.cloudops > PIM > My roles > Activate Intune Administrator > screenshot.' -ForegroundColor Cyan
