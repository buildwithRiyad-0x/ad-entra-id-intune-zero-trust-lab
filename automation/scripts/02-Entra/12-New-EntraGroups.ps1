<#
.SYNOPSIS
    Cloud groups (dynamic + Autopilot device preparation) and group-based licensing on the synced AD group.
.DESCRIPTION
    - DYN-Users-Synced-Employees      : (user.dirSyncEnabled -eq true) -and (user.accountEnabled -eq true)
    - DYN-Devices-Windows-HybridJoined: (device.deviceOSType -eq "Windows") -and (device.deviceTrustType -eq "ServerAD")
    - DYN-Devices-Windows-EntraJoined : (device.deviceOSType -eq "Windows") -and (device.deviceTrustType -eq "AzureAD")
    - SG-Intune-AutopilotDP-Devices   : ASSIGNED security group, owner = "Intune Provisioning Client"
                                        (AppId f1346770-5b25-470b-88bd-d5744ab7952c) - Autopilot device preparation
    - Group-based licensing: every SKU of Cloud.LicenseSkus present in the tenant is assigned to the synced
      AD group GG-ZT-AllStaff (hybrid: membership is managed in AD, licensing follows automatically).
.EXAMPLE
    PS> .\scripts\02-Entra\12-New-EntraGroups.ps1
#>
[CmdletBinding(SupportsShouldProcess)]
param()

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..\..\src\ZTLab\ZTLab.psd1') -Force
$cfg = Get-ZTLabConfig
Assert-ZTGraphConnection

$intuneProvisioningClientAppId = 'f1346770-5b25-470b-88bd-d5744ab7952c'

function New-ZTCloudGroup {
    [CmdletBinding(SupportsShouldProcess)]
    param([string]$Name, [string]$Description, [string]$MembershipRule)
    $g = Get-ZTGroupByName -Name $Name
    if ($g) { return $g }
    if (-not $PSCmdlet.ShouldProcess($Name, 'Create group')) { return $null }
    $body = [ordered]@{
        displayName     = $Name
        description     = $Description
        mailEnabled     = $false
        mailNickname    = ($Name.ToLowerInvariant() -replace '[^a-z0-9\-]', '')
        securityEnabled = $true
    }
    if ($MembershipRule) {
        $body.groupTypes                    = @('DynamicMembership')
        $body.membershipRule                = $MembershipRule
        $body.membershipRuleProcessingState = 'On'
    }
    $g = Invoke-ZTGraph -Method POST -Uri 'v1.0/groups' -Body $body
    Write-ZTLog "Group created: $Name" -Level Ok
    return $g
}

# ------------------------------------------------------------------ Dynamic groups
Write-ZTLog 'Dynamic groups (Entra ID P1)' -Level Step
New-ZTCloudGroup -Name 'DYN-Users-Synced-Employees' -Description 'All enabled users synchronized from AD DS' `
    -MembershipRule '(user.dirSyncEnabled -eq true) -and (user.accountEnabled -eq true)' | Out-Null
New-ZTCloudGroup -Name 'DYN-Devices-Windows-HybridJoined' -Description 'Windows devices - Microsoft Entra hybrid joined' `
    -MembershipRule '(device.deviceOSType -eq "Windows") -and (device.deviceTrustType -eq "ServerAD")' | Out-Null
New-ZTCloudGroup -Name 'DYN-Devices-Windows-EntraJoined' -Description 'Windows devices - Microsoft Entra joined (cloud-native)' `
    -MembershipRule '(device.deviceOSType -eq "Windows") -and (device.deviceTrustType -eq "AzureAD")' | Out-Null

# ------------------------------------------------------------------ Autopilot device preparation group
Write-ZTLog "Autopilot device preparation group $($cfg.Groups.AutopilotDevices)" -Level Step
$apGroup = New-ZTCloudGroup -Name $cfg.Groups.AutopilotDevices -Description 'Autopilot device preparation - devices are added during OOBE (owner: Intune Provisioning Client)'

$sp = Invoke-ZTGraph -Uri "v1.0/servicePrincipals?`$filter=appId eq '$intuneProvisioningClientAppId'&`$select=id,displayName,appId" -All | Select-Object -First 1
if (-not $sp -and $PSCmdlet.ShouldProcess('Intune Provisioning Client', 'Create service principal')) {
    $sp = Invoke-ZTGraph -Method POST -Uri 'v1.0/servicePrincipals' -Body @{ appId = $intuneProvisioningClientAppId }
    Write-ZTLog 'Service principal Intune Provisioning Client created' -Level Ok
}
if ($apGroup -and $sp) {
    $owners = @(Invoke-ZTGraph -Uri "v1.0/groups/$($apGroup.id)/owners?`$select=id" -All | ForEach-Object { $_.id })
    if ($owners -notcontains $sp.id -and $PSCmdlet.ShouldProcess($apGroup.displayName, "Add owner $($sp.displayName)")) {
        Invoke-ZTGraph -Method POST -Uri "v1.0/groups/$($apGroup.id)/owners/`$ref" `
            -Body @{ '@odata.id' = "https://graph.microsoft.com/v1.0/directoryObjects/$($sp.id)" } | Out-Null
        Write-ZTLog "Owner added: $($sp.displayName)" -Level Ok
    }
}

# ------------------------------------------------------------------ Group-based licensing
Write-ZTLog "Group-based licensing on $($cfg.Groups.AllStaff)" -Level Step
$allStaff = Get-ZTGroupByName -Name $cfg.Groups.AllStaff
if (-not $allStaff) {
    Write-ZTLog "$($cfg.Groups.AllStaff) not found - run Entra Connect sync first, then re-run this script." -Level Warn
}
else {
    $skus = Get-ZTSubscribedSku -Refresh | Where-Object { $cfg.Cloud.LicenseSkus -contains $_.skuPartNumber -and $_.capabilityStatus -eq 'Enabled' }
    $already = @($allStaff.assignedLicenses | ForEach-Object { $_.skuId })
    $toAdd = @($skus | Where-Object { $already -notcontains $_.skuId })
    if ($toAdd.Count -eq 0) {
        Write-ZTLog "Nothing to add (assigned: $(@($skus | ForEach-Object skuPartNumber) -join ', '))" -Level Ok
    }
    elseif ($PSCmdlet.ShouldProcess($allStaff.displayName, "Assign $(@($toAdd | ForEach-Object skuPartNumber) -join ', ')")) {
        $body = @{
            addLicenses    = @($toAdd | ForEach-Object { @{ skuId = $_.skuId; disabledPlans = @() } })
            removeLicenses = @()
        }
        Invoke-ZTGraph -Method POST -Uri "v1.0/groups/$($allStaff.id)/assignLicense" -Body $body | Out-Null
        foreach ($s in $toAdd) {
            Write-ZTLog ("Assigned {0} ({1} available)" -f $s.skuPartNumber, ($s.prepaidUnits.enabled - $s.consumedUnits)) -Level Ok
        }
        Write-ZTLog 'Check: Entra admin center > Groups > GG-ZT-AllStaff > Licenses (processing state)' -Level Info
    }
}
Write-ZTLog 'Next: 13-Set-AuthenticationMethods.ps1' -Level Info
