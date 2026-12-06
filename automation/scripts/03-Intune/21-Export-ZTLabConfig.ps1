<#
.SYNOPSIS
    Configuration-as-code: exports Conditional Access + Intune configuration of the tenant to JSON.
.DESCRIPTION
    Output: exports\tenant\<type>\<display name>.json (stable paths).
    Commit the folder to Git: the next export + "git diff exports/tenant" = configuration drift report.
    Exported: CA policies, named locations, compliance policies, device configurations (update rings...),
    settings catalog / endpoint security / device preparation policies (with settings + assignments),
    assignment filters, group inventory.
    Assignments keep the group / filter display names so 22-Import-ZTLabConfig.ps1 can re-map them.
.EXAMPLE
    PS> .\scripts\03-Intune\21-Export-ZTLabConfig.ps1
    PS> git diff --stat exports/tenant
#>
[CmdletBinding()]
param([string]$OutputPath = (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'exports\tenant'))

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..\..\src\ZTLab\ZTLab.psd1') -Force
Assert-ZTGraphConnection

$volatile = @('id', 'createdDateTime', 'lastModifiedDateTime', 'modifiedDateTime', 'version', '@odata.context',
    'settingCount', 'creationSource', 'isAssigned', 'priorityMetaData', 'supportsScopeTags',
    'deviceManagementApplicabilityRuleOsEdition', 'deviceManagementApplicabilityRuleOsVersion',
    'deviceManagementApplicabilityRuleDeviceMode', 'assignments@odata.context', 'settings@odata.context')

$script:GroupNames  = @{}
$script:FilterNames = @{}
$counts = [ordered]@{}

function Get-GroupName([string]$Id) {
    if ([string]::IsNullOrEmpty($Id)) { return $null }
    if (-not $script:GroupNames.ContainsKey($Id)) {
        try { $script:GroupNames[$Id] = (Invoke-ZTGraph -Uri "v1.0/groups/$($Id)?`$select=displayName").displayName }
        catch { $script:GroupNames[$Id] = '<not found>' }
    }
    return $script:GroupNames[$Id]
}

function ConvertTo-ExportAssignment($Assignments) {
    foreach ($a in @($Assignments)) {
        if ($null -eq $a) { continue }
        $t = $a.target
        $filterId = $t.deviceAndAppManagementAssignmentFilterId
        [ordered]@{
            target             = $t
            _groupDisplayName  = Get-GroupName $t.groupId
            _filterDisplayName = if ($filterId -and $script:FilterNames.ContainsKey($filterId)) { $script:FilterNames[$filterId] } else { $null }
        }
    }
}

function Save-Export($Object, [string]$Type, [string]$Name) {
    $folder = Join-Path $OutputPath $Type
    if (-not (Test-Path $folder)) { New-Item -ItemType Directory -Path $folder -Force | Out-Null }
    $safe = ($Name -replace '[\\/:*?"<>|]', '_').Trim()
    $Object | ConvertTo-Json -Depth 50 | Set-Content -Path (Join-Path $folder "$safe.json") -Encoding UTF8
    if (-not $counts.Contains($Type)) { $counts[$Type] = 0 }
    $counts[$Type]++
}

function Select-Clean($Object) { $Object | Select-Object -Property * -ExcludeProperty $volatile }

if (Test-Path $OutputPath) { Remove-Item -Path $OutputPath -Recurse -Force }   # stable snapshot (deleted objects disappear)
New-Item -ItemType Directory -Path $OutputPath -Force | Out-Null

# ------------------------------------------------------------------ Assignment filters (first: name map)
Write-ZTLog 'Assignment filters' -Level Step
foreach ($f in Invoke-ZTGraph -Uri 'beta/deviceManagement/assignmentFilters' -All) {
    $script:FilterNames[$f.id] = $f.displayName
    Save-Export (Select-Clean $f) 'assignment-filters' $f.displayName
}

# ------------------------------------------------------------------ Conditional Access
Write-ZTLog 'Conditional Access policies + named locations' -Level Step
foreach ($p in Invoke-ZTGraph -Uri 'v1.0/identity/conditionalAccess/policies' -All) {
    Save-Export (Select-Clean $p) 'conditional-access' $p.displayName
}
foreach ($l in Invoke-ZTGraph -Uri 'v1.0/identity/conditionalAccess/namedLocations' -All) {
    Save-Export (Select-Clean $l) 'named-locations' $l.displayName
}

# ------------------------------------------------------------------ Compliance policies
Write-ZTLog 'Compliance policies' -Level Step
$uri = 'beta/deviceManagement/deviceCompliancePolicies?$expand=scheduledActionsForRule($expand=scheduledActionConfigurations)'
foreach ($c in Invoke-ZTGraph -Uri $uri -All) {
    $clean = Select-Clean $c
    $clean.scheduledActionsForRule = @($c.scheduledActionsForRule | ForEach-Object {
            [ordered]@{
                ruleName                      = $_.ruleName
                scheduledActionConfigurations = @($_.scheduledActionConfigurations | Select-Object -Property * -ExcludeProperty id)
            }
        })
    $assign = Invoke-ZTGraph -Uri "beta/deviceManagement/deviceCompliancePolicies/$($c.id)/assignments" -All
    $clean | Add-Member -NotePropertyName assignments -NotePropertyValue @(ConvertTo-ExportAssignment $assign) -Force
    Save-Export $clean 'compliance' $c.displayName
}

# ------------------------------------------------------------------ Device configurations (update rings, templates)
Write-ZTLog 'Device configurations' -Level Step
foreach ($d in Invoke-ZTGraph -Uri 'beta/deviceManagement/deviceConfigurations' -All) {
    $clean = Select-Clean $d
    $assign = Invoke-ZTGraph -Uri "beta/deviceManagement/deviceConfigurations/$($d.id)/assignments" -All
    $clean | Add-Member -NotePropertyName assignments -NotePropertyValue @(ConvertTo-ExportAssignment $assign) -Force
    Save-Export $clean 'device-configurations' $d.displayName
}

# ------------------------------------------------------------------ Settings catalog / Endpoint security / Device preparation
Write-ZTLog 'Settings catalog & endpoint security policies' -Level Step
foreach ($p in Invoke-ZTGraph -Uri 'beta/deviceManagement/configurationPolicies' -All) {
    $settings = @(Invoke-ZTGraph -Uri "beta/deviceManagement/configurationPolicies/$($p.id)/settings" -All | ForEach-Object {
            [ordered]@{ '@odata.type' = '#microsoft.graph.deviceManagementConfigurationSetting'; settingInstance = $_.settingInstance }
        })
    $assign = Invoke-ZTGraph -Uri "beta/deviceManagement/configurationPolicies/$($p.id)/assignments" -All
    $export = [ordered]@{
        name              = $p.name
        description       = $p.description
        platforms         = $p.platforms
        technologies      = $p.technologies
        roleScopeTagIds   = $p.roleScopeTagIds
        templateReference = $p.templateReference
        settings          = $settings
        assignments       = @(ConvertTo-ExportAssignment $assign)
    }
    $family = if ($p.templateReference -and $p.templateReference.templateFamily -and $p.templateReference.templateFamily -ne 'none') { $p.templateReference.templateFamily } else { 'settingsCatalog' }
    Save-Export $export "configuration-policies\$family" $p.name
}

# ------------------------------------------------------------------ Groups inventory
Write-ZTLog 'Groups inventory' -Level Step
$groups = @(Invoke-ZTGraph -Uri 'v1.0/groups?$select=displayName,description,groupTypes,membershipRule,securityEnabled,onPremisesSyncEnabled,isAssignableToRole' -All |
        Sort-Object displayName | Select-Object displayName, description, groupTypes, membershipRule, securityEnabled, onPremisesSyncEnabled, isAssignableToRole)
Save-Export $groups 'inventory' 'groups'

# ------------------------------------------------------------------ Manifest
$ctx = Get-MgContext
$manifest = [ordered]@{
    exportedAtUtc = (Get-Date).ToUniversalTime().ToString('o')
    tenantId      = $ctx.TenantId
    exportedBy    = $ctx.Account
    counts        = $counts
}
$manifest | ConvertTo-Json -Depth 5 | Set-Content -Path (Join-Path $OutputPath 'manifest.json') -Encoding UTF8

$counts.GetEnumerator() | ForEach-Object { Write-ZTLog ("{0,-45} {1}" -f $_.Key, $_.Value) -Level Ok }
Write-ZTLog "Export done -> $OutputPath  (drift: git diff --stat exports/tenant)" -Level Ok
