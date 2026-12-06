<#
.SYNOPSIS
    Zero Trust posture assessment of the tenant (Entra ID + Intune) -> HTML dashboard + JSON.
.DESCRIPTION
    ~30 read-only checks across 3 pillars (Identity, Devices, Operations), each with status
    (Pass / Warn / Fail / Info), evidence, remediation and MITRE ATT&CK reference.
    Score = (Pass + 0.5 x Warn) / scored checks. Run it with -Label before and -Label after to show the progress.
    Read-only: the script never changes the tenant.
.EXAMPLE
    PS> .\scripts\05-Validation\40-Invoke-ZeroTrustAssessment.ps1 -Label before
    PS> .\scripts\05-Validation\40-Invoke-ZeroTrustAssessment.ps1 -Label after
#>
[CmdletBinding()]
param(
    [string]$OutputPath = (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'reports'),
    [string]$Label = 'assessment',
    [switch]$NoBrowser
)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..\..\src\ZTLab\ZTLab.psd1') -Force
$cfg = Get-ZTLabConfig
Assert-ZTGraphConnection
$repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)

$checks = New-Object System.Collections.Generic.List[object]
function Add-Check {
    param(
        [string]$Id, [string]$Pillar, [string]$Title,
        [ValidateSet('Pass', 'Warn', 'Fail', 'Info')][string]$Status,
        [string]$Detail, [string]$Remediation = '', [string]$Mitre = ''
    )
    $checks.Add([pscustomobject]@{ Id = $Id; Pillar = $Pillar; Title = $Title; Status = $Status; Detail = $Detail; Remediation = $Remediation; Mitre = $Mitre })
}
function Invoke-Safe([scriptblock]$Script) {
    try { & $Script } catch { Write-ZTLog "  collection skipped: $($_.Exception.Message)" -Level Warn }
}
function Get-PolicyStatus($Candidates) {
    $active = @($Candidates | Where-Object { $_.state -ne 'disabled' })
    if (@($active | Where-Object { $_.state -eq 'enabled' }).Count -gt 0) { return 'Pass' }
    if ($active.Count -gt 0) { return 'Warn' }
    return 'Fail'
}
function Format-PolicyList($Candidates) {
    $list = @($Candidates | Where-Object { $_.state -ne 'disabled' } | ForEach-Object { "$($_.displayName) [$($_.state)]" })
    if ($list.Count) { $list -join '; ' } else { 'no matching policy' }
}
function Get-Pct([double]$Part, [double]$Total) { if ($Total -le 0) { return 0 } [math]::Round(100 * $Part / $Total) }

$gaId = '62e90394-69f5-4237-9190-012177145e10'
$phishingResistantId = '00000000-0000-0000-0000-000000000004'

# =========================================================================== Collection
Write-ZTLog 'Collecting tenant data (read-only)' -Level Step
$org       = Invoke-Safe { @((Invoke-ZTGraph -Uri 'v1.0/organization').value)[0] }
$policies  = @(Invoke-Safe { Invoke-ZTGraph -Uri 'v1.0/identity/conditionalAccess/policies' -All })
$secDef    = Invoke-Safe { Invoke-ZTGraph -Uri 'v1.0/policies/identitySecurityDefaultsEnforcementPolicy' }
$authPol   = Invoke-Safe { Invoke-ZTGraph -Uri 'v1.0/policies/authenticationMethodsPolicy' }
$exclGroup = Invoke-Safe { Get-ZTGroupByName -Name $cfg.Groups.EmergencyExclusion }
$hasP2     = [bool](Invoke-Safe { Test-ZTServicePlan -ServicePlanName 'AAD_PREMIUM_P2' })
$adminRoleIds = @(Invoke-Safe { Resolve-ZTDirectoryRole -DisplayName $cfg.Cloud.AdminRoles -SkipMissing } | ForEach-Object { $_.TemplateId })
$eaUsers   = @(Invoke-Safe { Invoke-ZTGraph -Uri ("v1.0/users?`$filter=startswith(userPrincipalName,'{0}')&`$select=id,userPrincipalName,onPremisesSyncEnabled,accountEnabled" -f $cfg.Cloud.EmergencyAccessPrefix) -All })
$eaIds     = @($eaUsers | ForEach-Object { $_.id })
$assignments = @(Invoke-Safe { Invoke-ZTGraph -Uri 'v1.0/roleManagement/directory/roleAssignments' -All })
$eligible  = @(); if ($hasP2) { $eligible = @(Invoke-Safe { Invoke-ZTGraph -Uri 'v1.0/roleManagement/directory/roleEligibilitySchedules' -All }) }
$mfaReg    = @(Invoke-Safe { Invoke-ZTGraph -Uri 'v1.0/reports/authenticationMethods/userRegistrationDetails' -All })
$managed   = @(Invoke-Safe { Invoke-ZTGraph -Uri 'beta/deviceManagement/managedDevices' -All } | Where-Object { $_.operatingSystem -eq 'Windows' })
$entraDev  = @(Invoke-Safe { Invoke-ZTGraph -Uri 'v1.0/devices?$select=id,displayName,operatingSystem,trustType,approximateLastSignInDateTime,accountEnabled' -All })
$compPol   = @(Invoke-Safe { Invoke-ZTGraph -Uri 'beta/deviceManagement/deviceCompliancePolicies?$expand=assignments' -All })
$cfgPol    = @(Invoke-Safe { Invoke-ZTGraph -Uri 'beta/deviceManagement/configurationPolicies' -All })
$devCfg    = @(Invoke-Safe { Invoke-ZTGraph -Uri 'beta/deviceManagement/deviceConfigurations' -All })
$devReg    = Invoke-Safe { Invoke-ZTGraph -Uri 'beta/policies/deviceRegistrationPolicy' }
$dmSet     = Invoke-Safe { (Invoke-ZTGraph -Uri 'beta/deviceManagement?$select=settings').settings }
$score     = Invoke-Safe { @((Invoke-ZTGraph -Uri 'v1.0/security/secureScores?$top=1').value)[0] }

# =========================================================================== Identity
Write-ZTLog 'Evaluating identity pillar' -Level Step

# ID-01 hybrid sync
if ($org -and $org.onPremisesSyncEnabled) {
    $last = ConvertTo-ZTUtc $org.onPremisesLastSyncDateTime
    $age = if ($last) { [math]::Round(([datetime]::UtcNow - $last).TotalMinutes) } else { -1 }
    $st = if ($age -ge 0 -and $age -le 180) { 'Pass' } else { 'Warn' }
    Add-Check 'ID-01' 'Identity' 'Hybrid identity - directory synchronization healthy' $st "Last sync $age min ago" 'Check Entra Connect Sync (Start-ADSyncSyncCycle -PolicyType Delta, Synchronization Service Manager).'
}
else { Add-Check 'ID-01' 'Identity' 'Hybrid identity - directory synchronization healthy' 'Fail' 'Directory synchronization is not enabled' 'Install Microsoft Entra Connect Sync (password hash sync).' }

# ID-02 security defaults vs CA
$activeCa = @($policies | Where-Object { $_.state -ne 'disabled' })
if ($secDef -and $secDef.isEnabled) { Add-Check 'ID-02' 'Identity' 'Conditional Access replaces Security defaults' 'Info' 'Security defaults are ON (baseline MFA, no granular policy)' 'Disable security defaults once CA policies are deployed (14-New-ConditionalAccess.ps1 -DisableSecurityDefaults).' }
elseif ($activeCa.Count -gt 0) { Add-Check 'ID-02' 'Identity' 'Conditional Access replaces Security defaults' 'Pass' "$($activeCa.Count) active CA policies ($(@($activeCa | Where-Object state -eq 'enabled').Count) enforced)" }
else { Add-Check 'ID-02' 'Identity' 'Conditional Access replaces Security defaults' 'Fail' 'Neither security defaults nor Conditional Access - no MFA enforcement' 'Deploy CA policies.' 'T1078' }

# ID-03 emergency access
$gaPrincipals = @($assignments | Where-Object { $_.roleDefinitionId -eq $gaId } | ForEach-Object { $_.principalId })
$eaSynced = @($eaUsers | Where-Object { $_.onPremisesSyncEnabled })
$eaNoGa = @($eaUsers | Where-Object { $gaPrincipals -notcontains $_.id })
$notExcluded = @($activeCa | Where-Object {
        $exG = @($_.conditions.users.excludeGroups); $exU = @($_.conditions.users.excludeUsers)
        $byGroup = $exclGroup -and ($exG -contains $exclGroup.id)
        $byUser = ($eaIds.Count -gt 0) -and (@($eaIds | Where-Object { $exU -notcontains $_ }).Count -eq 0)
        -not ($byGroup -or $byUser)
    })
$st = if ($eaUsers.Count -lt 2 -or $eaSynced.Count -or $eaNoGa.Count) { 'Fail' } elseif ($notExcluded.Count) { 'Warn' } else { 'Pass' }
Add-Check 'ID-03' 'Identity' 'Emergency access (break-glass) accounts' $st `
    ("{0} account(s), cloud-only: {1}, Global Admin: {2}, policies NOT excluding them: {3}" -f $eaUsers.Count, ($eaSynced.Count -eq 0), ($eaNoGa.Count -eq 0), $(if ($notExcluded.Count) { ($notExcluded | ForEach-Object displayName) -join ', ' } else { 'none' })) `
    '2 cloud-only accounts, permanent Global Admin, passkey/FIDO2, excluded from every CA policy, sign-in alert.'

# ID-04 Global Admin count
$gaOthers = @($gaPrincipals | Where-Object { $eaIds -notcontains $_ } | Sort-Object -Unique)
$st = if ($gaOthers.Count -ge 1 -and $gaOthers.Count -le 4) { 'Pass' } else { 'Warn' }
Add-Check 'ID-04' 'Identity' 'Global Administrator count (excl. break-glass) between 1 and 4' $st "$($gaOthers.Count) permanent Global Administrator(s) besides break-glass" 'Use PIM eligibility instead of permanent Global Admin.' 'T1098.003'

# ID-05 synced accounts with privileged roles
$privPrincipals = @(@($assignments) + @($eligible) | Where-Object { $adminRoleIds -contains $_.roleDefinitionId } | ForEach-Object { $_.principalId } | Sort-Object -Unique)
$syncedAdmins = @(foreach ($principalId in $privPrincipals) {
        try {
            $u = Invoke-ZTGraph -Uri "v1.0/users/$($principalId)?`$select=userPrincipalName,onPremisesSyncEnabled"
            if ($u.onPremisesSyncEnabled) { $u.userPrincipalName }
        }
        catch { Write-Verbose "principal $principalId is not a user" }
    })
$st = if ($syncedAdmins.Count) { 'Fail' } else { 'Pass' }
Add-Check 'ID-05' 'Identity' 'No on-premises synced account holds a privileged Entra role' $st `
    $(if ($syncedAdmins.Count) { "Synced privileged: $($syncedAdmins -join ', ')" } else { "$($privPrincipals.Count) privileged principal(s), none synced from AD" }) `
    'Privileged Entra roles only on cloud-only admin accounts (AD compromise must not become tenant compromise).' 'T1078.002'

# ID-06..09 CA coverage
$legacy = @($policies | Where-Object { @($_.conditions.clientAppTypes) -contains 'exchangeActiveSync' -and @($_.conditions.clientAppTypes) -contains 'other' -and @($_.grantControls.builtInControls) -contains 'block' })
Add-Check 'ID-06' 'Identity' 'Legacy authentication blocked' (Get-PolicyStatus $legacy) (Format-PolicyList $legacy) 'Enforce CA001 (report-only -> On).' 'T1110.003'

$mfaAll = @($policies | Where-Object { @($_.conditions.users.includeUsers) -contains 'All' -and @($_.conditions.applications.includeApplications) -contains 'All' -and (@($_.grantControls.builtInControls) -contains 'mfa' -or $_.grantControls.authenticationStrength) })
Add-Check 'ID-07' 'Identity' 'MFA required for all users on all resources' (Get-PolicyStatus $mfaAll) (Format-PolicyList $mfaAll) 'Enforce CA002.' 'T1078'

$prAdmins = @($policies | Where-Object { @($_.conditions.users.includeRoles) -contains $gaId -and $_.grantControls.authenticationStrength -and $_.grantControls.authenticationStrength.id -eq $phishingResistantId })
Add-Check 'ID-08' 'Identity' 'Phishing-resistant MFA for administrators' (Get-PolicyStatus $prAdmins) (Format-PolicyList $prAdmins) 'Register passkeys for admins, then enforce CA003.' 'T1566 / T1557'

$deviceCa = @($policies | Where-Object { @($_.grantControls.builtInControls) -contains 'compliantDevice' })
Add-Check 'ID-09' 'Identity' 'Access requires a compliant / hybrid joined device' (Get-PolicyStatus $deviceCa) (Format-PolicyList $deviceCa) 'Enforce CA007 once devices are compliant.' 'T1078'

# ID-10 risk-based
if (-not $hasP2) { Add-Check 'ID-10' 'Identity' 'Risk-based Conditional Access (Identity Protection)' 'Info' 'No Entra ID P2 license - not evaluated' 'Activate an Entra ID P2 / Microsoft 365 E5 trial.' }
else {
    $risk = @($policies | Where-Object { @($_.conditions.userRiskLevels).Count -gt 0 -or @($_.conditions.signInRiskLevels).Count -gt 0 })
    Add-Check 'ID-10' 'Identity' 'Risk-based Conditional Access (Identity Protection)' (Get-PolicyStatus $risk) (Format-PolicyList $risk) 'Enforce CA008 / CA009.' 'T1078 / T1110'
}

# ID-11 PIM
if (-not $hasP2) { Add-Check 'ID-11' 'Identity' 'Just-in-time privileged access (PIM)' 'Info' 'No Entra ID P2 license - not evaluated' }
else {
    $elig = @($eligible | Where-Object { $adminRoleIds -contains $_.roleDefinitionId })
    $st = if ($elig.Count) { 'Pass' } else { 'Warn' }
    Add-Check 'ID-11' 'Identity' 'Just-in-time privileged access (PIM)' $st "$($elig.Count) eligible privileged assignment(s)" 'Convert permanent admin assignments to PIM eligible (15-New-PimAssignments.ps1).' 'T1098.003'
}

# ID-12 MFA registration
$members = @($mfaReg | Where-Object { $_.userType -eq 'member' -and $eaIds -notcontains $_.id })
if ($members.Count -eq 0) { Add-Check 'ID-12' 'Identity' 'MFA registration coverage' 'Info' 'No registration data (needs Entra ID P1 + AuditLog.Read.All)' }
else {
    $reg = @($members | Where-Object { $_.isMfaRegistered }).Count
    $pct = Get-Pct $reg $members.Count
    $st = if ($pct -ge 90) { 'Pass' } elseif ($pct -ge 50) { 'Warn' } else { 'Fail' }
    Add-Check 'ID-12' 'Identity' 'MFA registration coverage' $st "$reg / $($members.Count) members registered ($pct %)" 'Registration campaign + Temporary Access Pass onboarding.' 'T1078'
}

# ID-13 phishable methods
if ($authPol) {
    $cfgs = @($authPol.authenticationMethodConfigurations)
    $phishable = @($cfgs | Where-Object { $_.id -in @('Sms', 'Voice') -and $_.state -eq 'enabled' } | ForEach-Object { $_.id })
    $strong = @($cfgs | Where-Object { $_.id -in @('Fido2', 'MicrosoftAuthenticator', 'TemporaryAccessPass') -and $_.state -eq 'enabled' } | ForEach-Object { $_.id })
    $st = if ($phishable.Count) { 'Warn' } elseif ($strong -contains 'Fido2') { 'Pass' } else { 'Warn' }
    Add-Check 'ID-13' 'Identity' 'Authentication methods - phishing-resistant enabled, phishable disabled' $st "Enabled strong: $($strong -join ', ') | phishable enabled: $(if ($phishable.Count) { $phishable -join ', ' } else { 'none' })" 'Disable SMS/Voice once users moved to Authenticator / passkeys.' 'T1111'
}

# =========================================================================== Devices
Write-ZTLog 'Evaluating devices pillar' -Level Step

if ($managed.Count -eq 0) {
    Add-Check 'DV-01' 'Devices' 'Managed Windows devices compliant' 'Warn' 'No Windows device enrolled in Intune yet' 'Enroll CL01 (GPO auto-enrollment) / CL02 (Autopilot device preparation).'
}
else {
    $ok = @($managed | Where-Object { $_.complianceState -eq 'compliant' })
    $pct = Get-Pct $ok.Count $managed.Count
    $st = if ($pct -eq 100) { 'Pass' } elseif ($pct -ge 80) { 'Warn' } else { 'Fail' }
    $detail = ($managed | ForEach-Object { "$($_.deviceName)=$($_.complianceState)/$($_.joinType)" }) -join ', '
    Add-Check 'DV-01' 'Devices' 'Managed Windows devices compliant' $st "$($ok.Count)/$($managed.Count) compliant ($pct %) - $detail" 'Intune > Devices > Monitor > Noncompliant devices.'

    $unenc = @($managed | Where-Object { -not $_.isEncrypted } | ForEach-Object { $_.deviceName })
    Add-Check 'DV-02' 'Devices' 'Disk encryption (BitLocker) on all managed devices' $(if ($unenc.Count) { 'Fail' } else { 'Pass' }) $(if ($unenc.Count) { "Not encrypted: $($unenc -join ', ')" } else { 'All managed Windows devices encrypted' }) 'Endpoint security > Disk encryption (silent BitLocker, key escrow to Entra ID).' 'T1005 / T1025'

    $old = @($managed | Where-Object { try { [version]$_.osVersion -lt [version]$cfg.Intune.MinimumOsVersion } catch { $false } } | ForEach-Object { "$($_.deviceName) $($_.osVersion)" })
    Add-Check 'DV-03' 'Devices' "OS version >= $($cfg.Intune.MinimumOsVersion)" $(if ($old.Count) { 'Warn' } else { 'Pass' }) $(if ($old.Count) { $old -join ', ' } else { 'All devices on a supported build' }) 'Update rings / feature update policy.' 'T1203'
}

$win = @($entraDev | Where-Object { $_.operatingSystem -like 'Windows*' })
$byTrust = ($win | Group-Object trustType | ForEach-Object { "$($_.Name)=$($_.Count)" }) -join ', '
$hybrid = @($win | Where-Object { $_.trustType -eq 'ServerAd' })
Add-Check 'DV-04' 'Devices' 'Microsoft Entra hybrid join operational' $(if ($hybrid.Count) { 'Pass' } else { 'Warn' }) "Windows devices by trust type: $(if ($byTrust) { $byTrust } else { 'none' })" 'Entra Connect > Configure device options > Hybrid join (SCP) + synced Workstations OU.'

$cutoff = [datetime]::UtcNow.AddDays(-90)
$stale = @($entraDev | Where-Object { $d = ConvertTo-ZTUtc $_.approximateLastSignInDateTime; $d -and $d -lt $cutoff } | ForEach-Object { $_.displayName })
Add-Check 'DV-05' 'Devices' 'No stale device objects (> 90 days)' $(if ($stale.Count) { 'Warn' } else { 'Pass' }) $(if ($stale.Count) { $stale -join ', ' } else { "$($entraDev.Count) device objects, none stale" }) 'Disable then delete stale devices (lifecycle).'

$winComp = @($compPol | Where-Object { $_.'@odata.type' -eq '#microsoft.graph.windows10CompliancePolicy' })
$assigned = @($winComp | Where-Object { @($_.assignments).Count -gt 0 })
Add-Check 'DV-06' 'Devices' 'Windows compliance policy assigned' $(if ($assigned.Count) { 'Pass' } else { 'Fail' }) "$($winComp.Count) Windows compliance policies, $($assigned.Count) assigned" '20-New-IntuneFoundation.ps1'

if ($null -ne $dmSet -and $null -ne $dmSet.secureByDefault) {
    Add-Check 'DV-07' 'Devices' 'Devices without compliance policy are marked Not compliant' $(if ($dmSet.secureByDefault) { 'Pass' } else { 'Warn' }) "secureByDefault = $($dmSet.secureByDefault)" 'Intune > Devices > Compliance > Compliance settings > Mark devices with no compliance policy assigned as: Not compliant.'
}
else { Add-Check 'DV-07' 'Devices' 'Devices without compliance policy are marked Not compliant' 'Info' 'Setting not readable with current permissions' }

if ($devReg -and $devReg.localAdminPassword) {
    Add-Check 'DV-08' 'Devices' 'Windows LAPS enabled in Microsoft Entra ID' $(if ($devReg.localAdminPassword.isEnabled) { 'Pass' } else { 'Fail' }) "localAdminPassword.isEnabled = $($devReg.localAdminPassword.isEnabled)" 'Entra > Devices > Device settings > Enable Local Administrator Password Solution (LAPS) = Yes.' 'T1550.002'
}
else { Add-Check 'DV-08' 'Devices' 'Windows LAPS enabled in Microsoft Entra ID' 'Info' 'Device registration policy not readable with current permissions' }

$families = [ordered]@{
    'endpointSecurityDiskEncryption'         = @('DV-09', 'Endpoint security - BitLocker disk encryption', 'T1005')
    'endpointSecurityAccountProtection'      = @('DV-10', 'Endpoint security - Account protection / Windows LAPS', 'T1550.002')
    'endpointSecurityAntivirus'              = @('DV-11', 'Endpoint security - Microsoft Defender Antivirus', 'T1204')
    'endpointSecurityAttackSurfaceReduction' = @('DV-12', 'Endpoint security - Attack surface reduction rules', 'T1003.001 / T1059 / T1486')
    'endpointSecurityFirewall'               = @('DV-13', 'Endpoint security - Windows Firewall', 'T1021')
}
foreach ($f in $families.Keys) {
    $p = @($cfgPol | Where-Object { $_.templateReference -and $_.templateReference.templateFamily -eq $f })
    $a = @($p | Where-Object { $_.isAssigned })
    $st = if ($a.Count) { 'Pass' } elseif ($p.Count) { 'Warn' } else { 'Fail' }
    $v = $families[$f]
    Add-Check $v[0] 'Devices' $v[1] $st $(if ($p.Count) { ($p | ForEach-Object { "$($_.name) [assigned=$($_.isAssigned)]" }) -join '; ' } else { 'no policy' }) 'Intune > Endpoint security (assign to All devices + filter FLT-Windows11-Corporate).' $v[2]
}

$rings = @($devCfg | Where-Object { $_.'@odata.type' -eq '#microsoft.graph.windowsUpdateForBusinessConfiguration' })
Add-Check 'DV-14' 'Devices' 'Windows Update rings (pilot / broad)' $(if ($rings.Count -ge 2) { 'Pass' } elseif ($rings.Count) { 'Warn' } else { 'Fail' }) "$($rings.Count) ring(s): $(($rings | ForEach-Object displayName) -join ', ')" '20-New-IntuneFoundation.ps1' 'T1203'

# =========================================================================== Operations
Write-ZTLog 'Evaluating operations pillar' -Level Step
if ($score) {
    $pct = Get-Pct $score.currentScore $score.maxScore
    Add-Check 'OP-01' 'Operations' 'Microsoft Secure Score' 'Info' ("{0:N0} / {1:N0} ({2} %) - {3:yyyy-MM-dd}" -f $score.currentScore, $score.maxScore, $pct, (ConvertTo-ZTUtc $score.createdDateTime)) 'Microsoft Defender portal > Exposure management > Secure Score.'
}
else { Add-Check 'OP-01' 'Operations' 'Microsoft Secure Score' 'Info' 'Not available yet (computed every 24 h)' }

$manifest = Join-Path $repoRoot 'exports\tenant\manifest.json'
if (Test-Path $manifest) {
    $m = Get-Content $manifest -Raw | ConvertFrom-Json
    $age = [math]::Round(([datetime]::UtcNow - (ConvertTo-ZTUtc $m.exportedAtUtc)).TotalHours, 1)
    Add-Check 'OP-02' 'Operations' 'Configuration exported as code (drift detection in Git)' $(if ($age -le 24) { 'Pass' } else { 'Warn' }) "Last export $age h ago" 'Run 21-Export-ZTLabConfig.ps1 and commit exports/tenant.'
}
else { Add-Check 'OP-02' 'Operations' 'Configuration exported as code (drift detection in Git)' 'Warn' 'No export found' 'Run 21-Export-ZTLabConfig.ps1 and commit exports/tenant.' }

$enforced = @($policies | Where-Object state -eq 'enabled').Count
$reportOnly = @($policies | Where-Object state -eq 'enabledForReportingButNotEnforced').Count
Add-Check 'OP-03' 'Operations' 'Conditional Access rollout (report-only -> enforced)' $(if ($enforced -gt 0) { 'Pass' } else { 'Warn' }) "$enforced enforced, $reportOnly report-only" 'Validate report-only impact (infra\kql\01-ca-report-only-impact.kql) then enforce.'

# =========================================================================== Score & report
$scored = @($checks | Where-Object { $_.Status -ne 'Info' })
$pass = @($scored | Where-Object Status -eq 'Pass').Count
$warn = @($scored | Where-Object Status -eq 'Warn').Count
$fail = @($scored | Where-Object Status -eq 'Fail').Count
$total = [math]::Max(1, $scored.Count)
$ztScore = [math]::Round(100 * ($pass + 0.5 * $warn) / $total)
$compliancePct = if ($managed.Count) { Get-Pct (@($managed | Where-Object complianceState -eq 'compliant').Count) $managed.Count } else { 0 }
$mfaPct = if ($members.Count) { Get-Pct (@($members | Where-Object { $_.isMfaRegistered }).Count) $members.Count } else { 0 }
$tenantName = if ($org) { $org.displayName } else { (Get-MgContext).TenantId }
$now = Get-Date

if (-not (Test-Path $OutputPath)) { New-Item -ItemType Directory -Path $OutputPath -Force | Out-Null }
$base = Join-Path $OutputPath ('{0:yyyyMMdd-HHmm}-{1}' -f $now, ($Label -replace '[^a-zA-Z0-9\-]', ''))

[ordered]@{
    tenant = $tenantName; label = $Label; generatedAt = $now.ToString('s'); score = $ztScore
    pass = $pass; warn = $warn; fail = $fail; info = $checks.Count - $scored.Count
    deviceCompliancePct = $compliancePct; mfaRegistrationPct = $mfaPct; checks = $checks
} | ConvertTo-Json -Depth 5 | Set-Content -Path "$base.json" -Encoding UTF8

function ConvertTo-HtmlText([string]$Text) { [System.Net.WebUtility]::HtmlEncode($Text) }
$rows = foreach ($pillar in 'Identity', 'Devices', 'Operations') {
    "<tr class='pillar'><td colspan='5'>$pillar</td></tr>"
    foreach ($c in ($checks | Where-Object Pillar -eq $pillar)) {
        "<tr><td class='id'>$($c.Id)</td><td><strong>$(ConvertTo-HtmlText $c.Title)</strong><div class='detail'>$(ConvertTo-HtmlText $c.Detail)</div></td>" +
        "<td><span class='badge $($c.Status.ToLower())'>$($c.Status)</span></td><td class='rem'>$(ConvertTo-HtmlText $c.Remediation)</td><td class='mitre'>$(ConvertTo-HtmlText $c.Mitre)</td></tr>"
    }
}
$scoreClass = if ($ztScore -ge 80) { 'pass' } elseif ($ztScore -ge 50) { 'warn' } else { 'fail' }
$html = @"
<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Zero Trust Assessment - $(ConvertTo-HtmlText $tenantName)</title>
<style>
:root{--bg:#f6f8fa;--card:#fff;--text:#1f2328;--muted:#59636e;--border:#d1d9e0;--pass:#1a7f37;--warn:#9a6700;--fail:#cf222e;--info:#59636e;--accent:#0969da}
@media (prefers-color-scheme:dark){:root{--bg:#0d1117;--card:#161b22;--text:#e6edf3;--muted:#9198a1;--border:#30363d;--pass:#3fb950;--warn:#d29922;--fail:#f85149;--info:#9198a1;--accent:#4493f8}}
*{box-sizing:border-box}body{margin:0;font:14px/1.5 -apple-system,"Segoe UI",Roboto,sans-serif;background:var(--bg);color:var(--text)}
header{padding:28px 32px;border-bottom:1px solid var(--border);background:var(--card)}h1{margin:0;font-size:22px}
.sub{color:var(--muted);margin-top:4px}main{padding:24px 32px;max-width:1400px;margin:auto}
.cards{display:grid;grid-template-columns:repeat(auto-fit,minmax(160px,1fr));gap:12px;margin-bottom:24px}
.card{background:var(--card);border:1px solid var(--border);border-radius:10px;padding:16px}
.card .v{font-size:30px;font-weight:700}.card .k{color:var(--muted);font-size:12px;text-transform:uppercase;letter-spacing:.04em}
.v.pass{color:var(--pass)}.v.warn{color:var(--warn)}.v.fail{color:var(--fail)}
table{width:100%;border-collapse:collapse;background:var(--card);border:1px solid var(--border);border-radius:10px;overflow:hidden}
th,td{padding:10px 12px;border-bottom:1px solid var(--border);vertical-align:top;text-align:left}
th{font-size:12px;text-transform:uppercase;color:var(--muted);letter-spacing:.04em}
tr.pillar td{background:var(--bg);font-weight:700;color:var(--accent)}
.id{font-family:Consolas,monospace;color:var(--muted);white-space:nowrap}.detail{color:var(--muted);font-size:13px;margin-top:2px;word-break:break-word}
.rem{font-size:13px}.mitre{font-family:Consolas,monospace;font-size:12px;color:var(--muted);white-space:nowrap}
.badge{display:inline-block;padding:2px 10px;border-radius:999px;font-size:12px;font-weight:700;color:#fff}
.badge.pass{background:var(--pass)}.badge.warn{background:var(--warn)}.badge.fail{background:var(--fail)}.badge.info{background:var(--info)}
footer{color:var(--muted);font-size:12px;padding:16px 32px 32px;text-align:center}
@media (max-width:760px){header,main{padding:16px}.rem,.mitre,th:nth-child(4),th:nth-child(5){display:none}}
</style></head><body>
<header><h1>Zero Trust Posture Assessment</h1>
<div class="sub">Tenant: <strong>$(ConvertTo-HtmlText $tenantName)</strong> &middot; Run: <strong>$(ConvertTo-HtmlText $Label)</strong> &middot; $($now.ToString('yyyy-MM-dd HH:mm')) &middot; read-only, Microsoft Graph</div></header>
<main>
<div class="cards">
<div class="card"><div class="k">Zero Trust score</div><div class="v $scoreClass">$ztScore %</div></div>
<div class="card"><div class="k">Pass</div><div class="v pass">$pass</div></div>
<div class="card"><div class="k">Warn</div><div class="v warn">$warn</div></div>
<div class="card"><div class="k">Fail</div><div class="v fail">$fail</div></div>
<div class="card"><div class="k">Device compliance</div><div class="v">$compliancePct %</div></div>
<div class="card"><div class="k">MFA registration</div><div class="v">$mfaPct %</div></div>
</div>
<table><thead><tr><th>ID</th><th>Control / evidence</th><th>Status</th><th>Remediation</th><th>MITRE ATT&amp;CK</th></tr></thead>
<tbody>
$($rows -join "`n")
</tbody></table>
</main>
<footer>Generated by Hybrid Zero Trust Lab &middot; 40-Invoke-ZeroTrustAssessment.ps1 &middot; Score = (Pass + 0.5 &times; Warn) / scored controls</footer>
</body></html>
"@
Set-Content -Path "$base.html" -Value $html -Encoding UTF8

$checks | Format-Table Id, Status, Title -AutoSize | Out-String | Write-Host
Write-ZTLog "Zero Trust score: $ztScore % (Pass $pass / Warn $warn / Fail $fail) -> $base.html" -Level Ok
if (-not $NoBrowser) { Start-Process "$base.html" }
