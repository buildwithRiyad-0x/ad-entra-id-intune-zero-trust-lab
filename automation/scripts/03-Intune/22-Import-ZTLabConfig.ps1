<#
.SYNOPSIS
    Restores Intune objects from an export (21-Export-ZTLabConfig.ps1): DR / rebuild / tenant-to-tenant.
.DESCRIPTION
    Imports assignment filters, compliance policies, device configurations and settings catalog /
    endpoint security policies. Objects that already exist (same name) are skipped.
    Assignments are re-mapped by group / filter DISPLAY NAME, so the target tenant only needs groups with the same names.
    Conditional Access is NOT imported here: it is deployed from the tokenized templates
    (config\conditional-access) by 14-New-ConditionalAccess.ps1, always in report-only.
    Supports -WhatIf.
.EXAMPLE
    PS> .\scripts\03-Intune\22-Import-ZTLabConfig.ps1 -Path .\exports\tenant -WhatIf
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'SkipAssignments', Justification = 'Used by the nested Invoke-Assign function')]
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$Path = (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'exports\tenant'),
    [switch]$SkipAssignments
)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..\..\src\ZTLab\ZTLab.psd1') -Force
Assert-ZTGraphConnection
if (-not (Test-Path $Path)) { throw "Export folder not found: $Path" }

$filtersByName = @{}
Invoke-ZTGraph -Uri 'beta/deviceManagement/assignmentFilters' -All | ForEach-Object { $filtersByName[$_.displayName] = $_.id }

function Read-Export([string]$SubFolder) {
    $folder = Join-Path $Path $SubFolder
    if (-not (Test-Path $folder)) { return }
    Get-ChildItem -Path $folder -Filter *.json -Recurse | ForEach-Object { Get-Content -Path $_.FullName -Raw -Encoding UTF8 | ConvertFrom-Json }
}

function ConvertTo-TargetAssignment($Exported) {
    foreach ($a in @($Exported)) {
        if ($null -eq $a) { continue }
        $t = $a.target
        if ($t.PSObject.Properties.Name -contains 'groupId' -and $t.groupId) {
            $g = Get-ZTGroupByName -Name $a._groupDisplayName
            if (-not $g) { Write-ZTLog "  group '$($a._groupDisplayName)' not found - assignment skipped" -Level Warn; continue }
            $t.groupId = $g.id
        }
        if ($t.PSObject.Properties.Name -contains 'deviceAndAppManagementAssignmentFilterId' -and $t.deviceAndAppManagementAssignmentFilterId) {
            if ($a._filterDisplayName -and $filtersByName.ContainsKey($a._filterDisplayName)) {
                $t.deviceAndAppManagementAssignmentFilterId = $filtersByName[$a._filterDisplayName]
            }
            else {
                $t.deviceAndAppManagementAssignmentFilterId = $null
                $t.deviceAndAppManagementAssignmentFilterType = 'none'
            }
        }
        @{ target = $t }
    }
}

function Invoke-Assign([string]$Uri, $Exported) {
    if ($SkipAssignments) { return }
    $targets = @(ConvertTo-TargetAssignment $Exported)
    if ($targets.Count -eq 0) { return }
    Invoke-ZTGraph -Method POST -Uri $Uri -Body @{ assignments = $targets } | Out-Null
}

function Remove-Prop($Object, [string[]]$Name) {
    foreach ($n in $Name) { if ($Object.PSObject.Properties.Name -contains $n) { $Object.PSObject.Properties.Remove($n) } }
}

# ------------------------------------------------------------------ Filters
Write-ZTLog 'Assignment filters' -Level Step
foreach ($f in Read-Export 'assignment-filters') {
    if ($filtersByName.ContainsKey($f.displayName)) { Write-ZTLog "skip (exists): $($f.displayName)"; continue }
    Remove-Prop $f @('payloads', 'roleScopeTags')
    if ($PSCmdlet.ShouldProcess($f.displayName, 'Create filter')) {
        $new = Invoke-ZTGraph -Method POST -Uri 'beta/deviceManagement/assignmentFilters' -Body $f
        $filtersByName[$new.displayName] = $new.id
        Write-ZTLog "created: $($f.displayName)" -Level Ok
    }
}

# ------------------------------------------------------------------ Compliance
Write-ZTLog 'Compliance policies' -Level Step
$existing = @(Invoke-ZTGraph -Uri 'beta/deviceManagement/deviceCompliancePolicies' -All | ForEach-Object { $_.displayName })
foreach ($c in Read-Export 'compliance') {
    if ($existing -contains $c.displayName) { Write-ZTLog "skip (exists): $($c.displayName)"; continue }
    $assign = $c.assignments; Remove-Prop $c @('assignments')
    if ($PSCmdlet.ShouldProcess($c.displayName, 'Create compliance policy')) {
        $new = Invoke-ZTGraph -Method POST -Uri 'beta/deviceManagement/deviceCompliancePolicies' -Body $c
        Invoke-Assign "beta/deviceManagement/deviceCompliancePolicies/$($new.id)/assign" $assign
        Write-ZTLog "created: $($c.displayName)" -Level Ok
    }
}

# ------------------------------------------------------------------ Device configurations
Write-ZTLog 'Device configurations' -Level Step
$existing = @(Invoke-ZTGraph -Uri 'beta/deviceManagement/deviceConfigurations' -All | ForEach-Object { $_.displayName })
foreach ($d in Read-Export 'device-configurations') {
    if ($existing -contains $d.displayName) { Write-ZTLog "skip (exists): $($d.displayName)"; continue }
    $assign = $d.assignments; Remove-Prop $d @('assignments')
    if ($PSCmdlet.ShouldProcess($d.displayName, 'Create device configuration')) {
        $new = Invoke-ZTGraph -Method POST -Uri 'beta/deviceManagement/deviceConfigurations' -Body $d
        Invoke-Assign "beta/deviceManagement/deviceConfigurations/$($new.id)/assign" $assign
        Write-ZTLog "created: $($d.displayName)" -Level Ok
    }
}

# ------------------------------------------------------------------ Settings catalog / endpoint security
Write-ZTLog 'Settings catalog & endpoint security policies' -Level Step
$existing = @(Invoke-ZTGraph -Uri 'beta/deviceManagement/configurationPolicies' -All | ForEach-Object { $_.name })
foreach ($p in Read-Export 'configuration-policies') {
    if ($existing -contains $p.name) { Write-ZTLog "skip (exists): $($p.name)"; continue }
    if ($p.technologies -match 'enrollment') { Write-ZTLog "skip (device preparation policy - recreate in the portal): $($p.name)" -Level Warn; continue }
    $body = [ordered]@{
        name            = $p.name
        description     = $p.description
        platforms       = $p.platforms
        technologies    = $p.technologies
        roleScopeTagIds = @($p.roleScopeTagIds)
        settings        = @($p.settings)
    }
    if ($p.templateReference -and $p.templateReference.templateId) {
        $body.templateReference = @{ templateId = $p.templateReference.templateId }
    }
    if ($PSCmdlet.ShouldProcess($p.name, 'Create configuration policy')) {
        $new = Invoke-ZTGraph -Method POST -Uri 'beta/deviceManagement/configurationPolicies' -Body $body
        Invoke-Assign "beta/deviceManagement/configurationPolicies/$($new.id)/assign" $p.assignments
        Write-ZTLog "created: $($p.name)" -Level Ok
    }
}

Write-ZTLog 'Import finished.' -Level Ok
