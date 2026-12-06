<#
.SYNOPSIS
    Intune foundation as code: assignment filter, Windows 11 compliance policy, Windows Update rings.
.DESCRIPTION
    - FLT-Windows11-Corporate : assignment filter used with "All devices" assignments (no dynamic-group latency)
    - CP-Win11-Baseline       : compliance policy (encryption, firewall, Defender, TPM, min OS) -> consumed by CA007
    - WUfB-Ring0-Pilot / WUfB-Ring1-Broad : update rings (pilot first, broad deployment 7 days later)
    Device Health Attestation settings (BitLocker / Secure Boot / Code integrity) are opt-in (-IncludeHealthAttestation)
    because DHA is measured at boot and is unreliable on virtual machines.
    Idempotent: objects are matched by display name; assignments are re-applied.
.EXAMPLE
    PS> Import-Module .\src\ZTLab\ZTLab.psd1; Connect-ZTLab
    PS> .\scripts\03-Intune\20-New-IntuneFoundation.ps1
#>
[CmdletBinding(SupportsShouldProcess)]
param([switch]$IncludeHealthAttestation)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..\..\src\ZTLab\ZTLab.psd1') -Force
$cfg = Get-ZTLabConfig
Assert-ZTGraphConnection

$gAll   = Get-ZTGroupByName -Name $cfg.Groups.AllStaff
$gPilot = Get-ZTGroupByName -Name $cfg.Groups.Pilot
if (-not $gAll -or -not $gPilot) {
    throw "Synced groups '$($cfg.Groups.AllStaff)' / '$($cfg.Groups.Pilot)' not found in Entra ID - run an Entra Connect sync first."
}

function New-GroupTarget([string]$GroupId, [switch]$Exclude) {
    $type = if ($Exclude) { '#microsoft.graph.exclusionGroupAssignmentTarget' } else { '#microsoft.graph.groupAssignmentTarget' }
    @{ target = @{ '@odata.type' = $type; groupId = $GroupId } }
}

# ------------------------------------------------------------------ 1. Assignment filter
Write-ZTLog "Assignment filter $($cfg.Intune.FilterName)" -Level Step
$filterRule = '(device.operatingSystemVersion -ge 10.0.22000.0) and (device.deviceOwnership -eq "Corporate")'
$filter = Find-ZTGraphObject -Uri 'beta/deviceManagement/assignmentFilters' -Name $cfg.Intune.FilterName
if (-not $filter -and $PSCmdlet.ShouldProcess($cfg.Intune.FilterName, 'Create assignment filter')) {
    $filter = Invoke-ZTGraph -Method POST -Uri 'beta/deviceManagement/assignmentFilters' -Body @{
        displayName = $cfg.Intune.FilterName
        description = 'Windows 11 corporate devices (hybrid + Entra joined). Use with "All devices" assignments.'
        platform    = 'windows10AndLater'
        rule        = $filterRule
    }
    Write-ZTLog "Filter created: $filterRule" -Level Ok
}

# ------------------------------------------------------------------ 2. Compliance policy
Write-ZTLog "Compliance policy $($cfg.Intune.CompliancePolicy)" -Level Step
$cp = Find-ZTGraphObject -Uri 'beta/deviceManagement/deviceCompliancePolicies' -Name $cfg.Intune.CompliancePolicy
if (-not $cp -and $PSCmdlet.ShouldProcess($cfg.Intune.CompliancePolicy, 'Create compliance policy')) {
    $body = [ordered]@{
        '@odata.type'            = '#microsoft.graph.windows10CompliancePolicy'
        displayName              = $cfg.Intune.CompliancePolicy
        description              = 'Zero Trust device baseline for Windows 11 - evaluated by Conditional Access (CA007).'
        osMinimumVersion         = $cfg.Intune.MinimumOsVersion
        storageRequireEncryption = $true
        activeFirewallRequired   = $true
        defenderEnabled          = $true
        rtpEnabled               = $true
        antivirusRequired        = $true
        antiSpywareRequired      = $true
        tpmRequired              = $true
        passwordRequired         = $false
        scheduledActionsForRule  = @(
            @{
                ruleName                      = 'PasswordRequired'
                scheduledActionConfigurations = @(
                    @{ actionType = 'block'; gracePeriodHours = 0; notificationTemplateId = ''; notificationMessageCCList = @() }
                )
            }
        )
    }
    if ($IncludeHealthAttestation) {
        $body.bitLockerEnabled     = $true
        $body.secureBootEnabled    = $true
        $body.codeIntegrityEnabled = $true
    }
    $cp = Invoke-ZTGraph -Method POST -Uri 'beta/deviceManagement/deviceCompliancePolicies' -Body $body
    Write-ZTLog 'Compliance policy created' -Level Ok
}
if ($cp -and $PSCmdlet.ShouldProcess($cp.displayName, "Assign to $($gAll.displayName)")) {
    Invoke-ZTGraph -Method POST -Uri "beta/deviceManagement/deviceCompliancePolicies/$($cp.id)/assign" `
        -Body @{ assignments = @(New-GroupTarget $gAll.id) } | Out-Null
    Write-ZTLog "Assigned to $($gAll.displayName) (synced AD group)" -Level Ok
}

# ------------------------------------------------------------------ 3. Update rings
Write-ZTLog 'Windows Update rings' -Level Step
function New-UpdateRingBody {
    param([string]$Name, [string]$Description, [int]$QualityDeferral, [int]$FeatureDeferral,
          [int]$QualityDeadline, [int]$FeatureDeadline, [int]$GracePeriod)
    [ordered]@{
        '@odata.type'                       = '#microsoft.graph.windowsUpdateForBusinessConfiguration'
        displayName                         = $Name
        description                         = $Description
        deliveryOptimizationMode            = 'userDefined'
        prereleaseFeatures                  = 'userDefined'
        automaticUpdateMode                 = 'autoInstallAtMaintenanceTime'
        installationSchedule                = @{
            '@odata.type'    = '#microsoft.graph.windowsUpdateActiveHoursInstall'
            activeHoursStart = '08:00:00'
            activeHoursEnd   = '17:00:00'
        }
        microsoftUpdateServiceAllowed       = $true
        driversExcluded                     = $false
        qualityUpdatesDeferralPeriodInDays  = $QualityDeferral
        featureUpdatesDeferralPeriodInDays  = $FeatureDeferral
        qualityUpdatesPaused                = $false
        featureUpdatesPaused                = $false
        businessReadyUpdatesOnly            = 'userDefined'
        skipChecksBeforeRestart             = $false
        featureUpdatesRollbackWindowInDays  = 10
        deadlineForQualityUpdatesInDays     = $QualityDeadline
        deadlineForFeatureUpdatesInDays     = $FeatureDeadline
        deadlineGracePeriodInDays           = $GracePeriod
        postponeRebootUntilAfterDeadline    = $false
        autoRestartNotificationDismissal    = 'notConfigured'
        userPauseAccess                     = 'enabled'
        userWindowsUpdateScanAccess         = 'enabled'
        updateNotificationLevel             = 'defaultNotifications'
        allowWindows11Upgrade               = $true
    }
}

$rings = @(
    @{ Body = (New-UpdateRingBody -Name 'WUfB-Ring0-Pilot' -Description 'Pilot ring - no deferral, 2-day quality deadline' `
                -QualityDeferral 0 -FeatureDeferral 0 -QualityDeadline 2 -FeatureDeadline 7 -GracePeriod 1)
       Assignments = @(New-GroupTarget $gPilot.id) }
    @{ Body = (New-UpdateRingBody -Name 'WUfB-Ring1-Broad' -Description 'Broad ring - 7-day quality / 30-day feature deferral' `
                -QualityDeferral 7 -FeatureDeferral 30 -QualityDeadline 3 -FeatureDeadline 7 -GracePeriod 2)
       Assignments = @((New-GroupTarget $gAll.id), (New-GroupTarget $gPilot.id -Exclude)) }
)

$configs = @(Invoke-ZTGraph -Uri 'beta/deviceManagement/deviceConfigurations' -All)
foreach ($ring in $rings) {
    $name = $ring.Body.displayName
    $existing = $configs | Where-Object { $_.displayName -eq $name } | Select-Object -First 1
    if (-not $existing -and $PSCmdlet.ShouldProcess($name, 'Create update ring')) {
        $existing = Invoke-ZTGraph -Method POST -Uri 'beta/deviceManagement/deviceConfigurations' -Body $ring.Body
        Write-ZTLog "Update ring created: $name" -Level Ok
    }
    if ($existing -and $PSCmdlet.ShouldProcess($name, 'Assign update ring')) {
        Invoke-ZTGraph -Method POST -Uri "beta/deviceManagement/deviceConfigurations/$($existing.id)/assign" `
            -Body @{ assignments = $ring.Assignments } | Out-Null
    }
}

Write-ZTLog 'Intune foundation ready.' -Level Ok
Write-Host ''
Write-Host 'Next (portal, see automation\GUIDE-AUTOMATISE.md phase 5): Endpoint security profiles (BitLocker, LAPS, Antivirus, ASR, Firewall)' -ForegroundColor Cyan
Write-Host "assigned to 'All devices' + filter '$($cfg.Intune.FilterName)' (Include)." -ForegroundColor Cyan
