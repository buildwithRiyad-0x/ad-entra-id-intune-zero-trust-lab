<#
.SYNOPSIS
    Intune custom compliance - discovery script (runs as SYSTEM, 64-bit).
.DESCRIPTION
    Checks controls that built-in Windows compliance settings cannot evaluate.
    Must return ONE line of compressed JSON. Rules are in ZT-SecurityPosture.rules.json.
    Upload: Intune > Devices > Compliance > Scripts > Add > Windows 10 and later
      - Run this script using the logged on credentials: No
      - Enforce script signature check: No
      - Run script in 64 bit PowerShell Host: Yes
    Then reference it in a compliance policy (Custom Compliance = Require) with the JSON rules file.
#>

$dnsClient = Get-ItemProperty -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient' -Name EnableMulticast -ErrorAction SilentlyContinue
$sbl       = Get-ItemProperty -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\PowerShell\ScriptBlockLogging' -Name EnableScriptBlockLogging -ErrorAction SilentlyContinue
$laps      = Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Policies\LAPS' -Name BackupDirectory -ErrorAction SilentlyContinue
$bitlocker = Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction SilentlyContinue
$smb1      = Get-SmbServerConfiguration -ErrorAction SilentlyContinue

$result = @{
    LLMNRDisabled        = ($null -ne $dnsClient -and $dnsClient.EnableMulticast -eq 0)
    ScriptBlockLogging   = ($null -ne $sbl -and $sbl.EnableScriptBlockLogging -eq 1)
    LapsBackupToEntra    = ($null -ne $laps -and $laps.BackupDirectory -eq 1)
    BitLockerXtsAes256   = ($null -ne $bitlocker -and "$($bitlocker.EncryptionMethod)" -eq 'XtsAes256')
    Smb1ServerDisabled   = ($null -ne $smb1 -and -not $smb1.EnableSMB1Protocol)
}

return $result | ConvertTo-Json -Compress
