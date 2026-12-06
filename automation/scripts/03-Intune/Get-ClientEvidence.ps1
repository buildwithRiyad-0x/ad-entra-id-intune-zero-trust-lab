#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Run ON a lab client (CL01 / CL02): collects join, enrollment and security posture evidence.
.DESCRIPTION
    Parses dsregcmd /status (hybrid / Entra join, PRT), MDM enrollment, BitLocker, TPM, Secure Boot,
    Defender + ASR rules, firewall, Windows LAPS, Intune Management Extension.
    Writes a Markdown + JSON report (automation\evidence when the repository is present, otherwise the Desktop).
.EXAMPLE
    PS C:\Lab> .\scripts\03-Intune\Get-ClientEvidence.ps1
#>
[CmdletBinding()]
param([string]$OutputPath)

$ErrorActionPreference = 'Continue'
if (-not $OutputPath) {
    $repoEvidence = Join-Path $PSScriptRoot '..\..\evidence'
    $OutputPath = if (Test-Path (Split-Path $repoEvidence -Parent)) { $repoEvidence } else { [Environment]::GetFolderPath('Desktop') }
}
if (-not (Test-Path $OutputPath)) { New-Item -ItemType Directory -Path $OutputPath -Force | Out-Null }

function Get-SafeValue([scriptblock]$Script, $Default = 'n/a') { try { $v = & $Script; if ($null -eq $v -or "$v" -eq '') { $Default } else { $v } } catch { $Default } }

# ------------------------------------------------------------------ Identity / join state
$ds = @{}
foreach ($line in (dsregcmd /status)) {
    if ($line -match '^\s*([A-Za-z]+)\s*:\s*(.+?)\s*$') { $ds[$Matches[1]] = $Matches[2] }
}
$joinType = if ($ds['AzureAdJoined'] -eq 'YES' -and $ds['DomainJoined'] -eq 'YES') { 'Microsoft Entra hybrid joined' }
            elseif ($ds['AzureAdJoined'] -eq 'YES') { 'Microsoft Entra joined' }
            elseif ($ds['DomainJoined'] -eq 'YES') { 'AD domain joined only (hybrid join pending)' }
            else { 'Workgroup' }

# ------------------------------------------------------------------ MDM enrollment
$enrollment = Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Enrollments' -ErrorAction SilentlyContinue |
    ForEach-Object { Get-ItemProperty -Path $_.PSPath -ErrorAction SilentlyContinue } |
    Where-Object { $_.ProviderID -eq 'MS DM Server' } | Select-Object -First 1

# ------------------------------------------------------------------ Security posture
$os  = Get-CimInstance Win32_OperatingSystem
$bl  = Get-SafeValue { Get-BitLockerVolume -MountPoint $env:SystemDrive } $null
$tpm = Get-SafeValue { Get-Tpm } $null
$mp  = Get-SafeValue { Get-MpComputerStatus } $null
$mpp = Get-SafeValue { Get-MpPreference } $null
$fw  = Get-SafeValue { Get-NetFirewallProfile | ForEach-Object { '{0}={1}/{2}' -f $_.Name, $_.Enabled, $_.DefaultInboundAction } } @()
$secureBoot = Get-SafeValue { Confirm-SecureBootUEFI }
$lapsPolicy = Get-SafeValue { Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Policies\LAPS' -ErrorAction Stop } $null
$lapsEvents = Get-SafeValue { Get-WinEvent -LogName 'Microsoft-Windows-LAPS/Operational' -MaxEvents 3 -ErrorAction Stop | ForEach-Object { '{0:u} [{1}] {2}' -f $_.TimeCreated, $_.Id, ($_.Message -split "`n")[0] } } @()
$ime = Get-SafeValue { (Get-Service -Name IntuneManagementExtension -ErrorAction Stop).Status }

$asrActions = @{ 0 = 'Off'; 1 = 'Block'; 2 = 'Audit'; 6 = 'Warn' }
$asr = @()
if ($mpp -and $mpp.AttackSurfaceReductionRules_Ids) {
    for ($i = 0; $i -lt @($mpp.AttackSurfaceReductionRules_Ids).Count; $i++) {
        $asr += '{0} = {1}' -f @($mpp.AttackSurfaceReductionRules_Ids)[$i], $asrActions[[int]@($mpp.AttackSurfaceReductionRules_Actions)[$i]]
    }
}

$report = [ordered]@{
    Computer         = $env:COMPUTERNAME
    CollectedAt      = (Get-Date).ToString('yyyy-MM-dd HH:mm')
    OS               = "$($os.Caption) $($os.Version)"
    JoinType         = $joinType
    AzureAdJoined    = $ds['AzureAdJoined']
    DomainJoined     = $ds['DomainJoined']
    DeviceId         = $ds['DeviceId']
    TenantName       = $ds['TenantName']
    DeviceAuthStatus = $ds['DeviceAuthStatus']
    AzureAdPrt       = $ds['AzureAdPrt']
    WHfB_NgcSet      = $ds['NgcSet']
    MdmEnrolledUpn   = if ($enrollment) { $enrollment.UPN } else { 'not enrolled' }
    MdmUrl           = $ds['MdmUrl']
    IntuneMgmtExt    = $ime
    BitLocker        = if ($bl) { "$($bl.VolumeStatus) / $($bl.ProtectionStatus) / $($bl.EncryptionMethod) / protectors: $((@($bl.KeyProtector) | ForEach-Object { $_.KeyProtectorType }) -join ',')" } else { 'n/a' }
    TPM              = if ($tpm) { "Present=$($tpm.TpmPresent) Ready=$($tpm.TpmReady)" } else { 'n/a' }
    SecureBoot       = $secureBoot
    Defender         = if ($mp) { "Mode=$($mp.AMRunningMode) RTP=$($mp.RealTimeProtectionEnabled) Tamper=$($mp.IsTamperProtected) Signatures=$($mp.AntivirusSignatureLastUpdated)" } else { 'n/a' }
    Firewall         = ($fw -join ' | ')
    LapsBackupDir    = if ($lapsPolicy) { @{ 0 = 'Disabled'; 1 = 'Microsoft Entra ID'; 2 = 'Active Directory' }[[int]$lapsPolicy.BackupDirectory] } else { 'no CSP policy' }
    LapsLastEvents   = $lapsEvents
    AsrRules         = $asr
}

# ------------------------------------------------------------------ Output
$stamp = Get-Date -Format 'yyyyMMdd-HHmm'
$base  = Join-Path $OutputPath "$($env:COMPUTERNAME)-$stamp"
$report | ConvertTo-Json -Depth 5 | Set-Content -Path "$base.json" -Encoding UTF8

$md = New-Object System.Collections.Generic.List[string]
$md.Add("# Client evidence - $($env:COMPUTERNAME)")
$md.Add('')
$md.Add("Collected $($report.CollectedAt) - $($report.OS)")
$md.Add('')
$md.Add('| Check | Value |')
$md.Add('|---|---|')
foreach ($k in $report.Keys) {
    if ($k -in @('LapsLastEvents', 'AsrRules', 'Computer', 'CollectedAt', 'OS')) { continue }
    $md.Add("| $k | $($report[$k]) |")
}
$md.Add('')
$md.Add('## ASR rules (Intune Endpoint security)')
if ($asr.Count) { $asr | ForEach-Object { $md.Add("- ``$_``") } } else { $md.Add('- none applied yet') }
$md.Add('')
$md.Add('## Windows LAPS - last events')
if (@($lapsEvents).Count) { $lapsEvents | ForEach-Object { $md.Add("- $_") } } else { $md.Add('- none') }
$md | Set-Content -Path "$base.md" -Encoding UTF8

$report.GetEnumerator() | Where-Object { $_.Key -notin @('LapsLastEvents', 'AsrRules') } | Format-Table -AutoSize -Wrap | Out-String | Write-Host
Write-Host "[+] Evidence written: $base.md / .json" -ForegroundColor Green
