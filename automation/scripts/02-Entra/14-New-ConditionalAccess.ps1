<#
.SYNOPSIS
    Conditional Access as code: deploys the tokenized JSON templates of config\conditional-access.
.DESCRIPTION
    - Checks Security defaults (CA cannot coexist with them) - use -DisableSecurityDefaults
    - Creates the country named location NL-Allowed-Countries (Cloud.AllowedCountries)
    - Resolves tokens at runtime (no hard-coded tenant IDs in Git):
        {{EXCLUDE_GROUP}}    -> SG-CA-Exclusion-EmergencyAccess (break-glass)
        {{ADMIN_ROLES}}      -> role template IDs of Cloud.AdminRoles
        {{SYNC_ROLES}}       -> Directory Synchronization Accounts role(s)
        {{ALLOWED_LOCATION}} -> named location ID
    - Policies that need Entra ID P2 (_meta.license = AAD_PREMIUM_P2) are skipped without P2
    - ALWAYS created in report-only (enabledForReportingButNotEnforced): enforce from the portal after
      reviewing the report-only impact (Sign-in logs / CA Insights workbook / What If).
.EXAMPLE
    PS> .\scripts\02-Entra\14-New-ConditionalAccess.ps1 -DisableSecurityDefaults
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$TemplatePath = (Join-Path $PSScriptRoot '..\..\config\conditional-access'),
    [switch]$DisableSecurityDefaults,
    [switch]$UpdateExisting
)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..\..\src\ZTLab\ZTLab.psd1') -Force
$cfg = Get-ZTLabConfig
Assert-ZTGraphConnection

# ------------------------------------------------------------------ Security defaults
$sd = Invoke-ZTGraph -Uri 'v1.0/policies/identitySecurityDefaultsEnforcementPolicy'
if ($sd.isEnabled) {
    if (-not $DisableSecurityDefaults) {
        throw 'Security defaults are ON. Conditional Access replaces them: re-run with -DisableSecurityDefaults.'
    }
    if ($PSCmdlet.ShouldProcess('Security defaults', 'Disable')) {
        Invoke-ZTGraph -Method PATCH -Uri 'v1.0/policies/identitySecurityDefaultsEnforcementPolicy' -Body @{ isEnabled = $false } | Out-Null
        Write-ZTLog 'Security defaults disabled (replaced by Conditional Access)' -Level Warn
    }
}

# ------------------------------------------------------------------ Named location
$nlName = 'NL-Allowed-Countries'
$nl = Find-ZTGraphObject -Uri 'v1.0/identity/conditionalAccess/namedLocations' -Name $nlName
if (-not $nl -and $PSCmdlet.ShouldProcess($nlName, 'Create country named location')) {
    $nl = Invoke-ZTGraph -Method POST -Uri 'v1.0/identity/conditionalAccess/namedLocations' -Body @{
        '@odata.type'                     = '#microsoft.graph.countryNamedLocation'
        displayName                       = $nlName
        countriesAndRegions               = @($cfg.Cloud.AllowedCountries)
        includeUnknownCountriesAndRegions = $false
    }
    Write-ZTLog "Named location created: $nlName ($($cfg.Cloud.AllowedCountries -join ', '))" -Level Ok
}

# ------------------------------------------------------------------ Tokens
$exclusion = Get-ZTGroupByName -Name $cfg.Groups.EmergencyExclusion
if (-not $exclusion) { throw "Group $($cfg.Groups.EmergencyExclusion) not found - run 11-New-EmergencyAccess.ps1 first." }
$adminRoleIds = @(Resolve-ZTDirectoryRole -DisplayName $cfg.Cloud.AdminRoles -SkipMissing | ForEach-Object { $_.TemplateId })
$syncRoleIds  = @(Resolve-ZTDirectoryRole -DisplayName $cfg.Cloud.SyncRoles -SkipMissing | ForEach-Object { $_.TemplateId })
$hasP2 = Test-ZTServicePlan -ServicePlanName 'AAD_PREMIUM_P2'

function ConvertTo-JsonList([string[]]$Ids) {
    (@($Ids | Where-Object { $_ }) | ForEach-Object { '"' + $_ + '"' }) -join ', '
}

$existing = @(Invoke-ZTGraph -Uri 'v1.0/identity/conditionalAccess/policies' -All)
$summary = New-Object System.Collections.Generic.List[object]

foreach ($file in Get-ChildItem -Path $TemplatePath -Filter 'CA*.json' | Sort-Object Name) {
    $raw = Get-Content -Path $file.FullName -Raw -Encoding UTF8
    $raw = $raw.Replace('"{{EXCLUDE_GROUP}}"', '"' + $exclusion.id + '"')
    $raw = $raw.Replace('"{{ALLOWED_LOCATION}}"', '"' + $nl.id + '"')
    $raw = $raw.Replace('"{{ADMIN_ROLES}}"', (ConvertTo-JsonList $adminRoleIds))
    $raw = $raw.Replace('"{{SYNC_ROLES}}"', (ConvertTo-JsonList $syncRoleIds))
    if ($raw -match '\{\{[A-Z_]+\}\}') { throw "Unresolved token in $($file.Name)" }

    $policy = $raw | ConvertFrom-Json
    $meta = $policy._meta
    $policy.PSObject.Properties.Remove('_meta')
    $name = $policy.displayName

    if ($meta.license -eq 'AAD_PREMIUM_P2' -and -not $hasP2) {
        Write-ZTLog "$name skipped (requires Entra ID P2)" -Level Warn
        $summary.Add([pscustomobject]@{ Policy = $name; Result = 'skipped (no P2)' })
        continue
    }
    $policy.state = 'enabledForReportingButNotEnforced'   # safety net: code never enforces

    $current = $existing | Where-Object { $_.displayName -eq $name } | Select-Object -First 1
    if ($current) {
        if ($UpdateExisting -and $PSCmdlet.ShouldProcess($name, 'Update policy (state preserved)')) {
            $policy.state = $current.state
            Invoke-ZTGraph -Method PATCH -Uri "v1.0/identity/conditionalAccess/policies/$($current.id)" -Body $policy | Out-Null
            $summary.Add([pscustomobject]@{ Policy = $name; Result = "updated ($($current.state))" })
        }
        else { $summary.Add([pscustomobject]@{ Policy = $name; Result = "exists ($($current.state))" }) }
        continue
    }
    if ($PSCmdlet.ShouldProcess($name, 'Create policy (report-only)')) {
        Invoke-ZTGraph -Method POST -Uri 'v1.0/identity/conditionalAccess/policies' -Body $policy | Out-Null
        Write-ZTLog "$name created (report-only) - $($meta.intent)" -Level Ok
        $summary.Add([pscustomobject]@{ Policy = $name; Result = 'created (report-only)' })
    }
}

$summary | Format-Table -AutoSize | Out-String | Write-Host
Write-Host 'Review impact: Entra admin center > Conditional Access > Insights and reporting (needs Log Analytics), or What If.' -ForegroundColor Cyan
Write-Host 'Enforce progressively (portal > policy > Enable policy: On): CA001 -> CA002 -> CA006 -> CA007 (after devices are compliant) -> CA003/CA004 (after admins registered a passkey).' -ForegroundColor Cyan
