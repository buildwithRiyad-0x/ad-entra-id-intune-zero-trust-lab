# Online tests: validate the deployed tenant state (needs Connect-ZTLab first).
#   Import-Module .\src\ZTLab\ZTLab.psd1; Connect-ZTLab
#   Invoke-Pester -Path .\tests\Tenant.Tests.ps1 -Output Detailed

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester: variables set in BeforeAll are used in It blocks')]
param()

BeforeAll {
    $root = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $root 'src/ZTLab/ZTLab.psd1') -Force
    Assert-ZTGraphConnection
    $cfg = Get-ZTLabConfig
    $policies = @(Invoke-ZTGraph -Uri 'v1.0/identity/conditionalAccess/policies' -All)
    $exclusion = Get-ZTGroupByName -Name $cfg.Groups.EmergencyExclusion
}

Describe 'Identity' {
    It 'directory synchronization is enabled' {
        $org = @((Invoke-ZTGraph -Uri 'v1.0/organization').value)[0]
        $org.onPremisesSyncEnabled | Should -BeTrue
    }
    It 'synced AllStaff group exists and carries licenses' {
        $g = Get-ZTGroupByName -Name $cfg.Groups.AllStaff
        $g.onPremisesSyncEnabled | Should -BeTrue
        @($g.assignedLicenses).Count | Should -BeGreaterThan 0
    }
    It 'emergency access exclusion group is role-assignable' {
        $exclusion.isAssignableToRole | Should -BeTrue
    }
    It 'at least 7 lab CA policies are deployed' {
        @($policies | Where-Object displayName -match '^CA\d{3}-').Count | Should -BeGreaterOrEqual 7
    }
    It 'every active CA policy excludes the emergency access group' {
        foreach ($p in ($policies | Where-Object state -ne 'disabled')) {
            $p.conditions.users.excludeGroups | Should -Contain $exclusion.id -Because $p.displayName
        }
    }
    It 'legacy authentication block policy exists' {
        @($policies | Where-Object { @($_.conditions.clientAppTypes) -contains 'other' -and @($_.grantControls.builtInControls) -contains 'block' }).Count | Should -BeGreaterThan 0
    }
}

Describe 'Devices' {
    It 'filter, compliance policy and 2 update rings exist' {
        Find-ZTGraphObject -Uri 'beta/deviceManagement/assignmentFilters' -Name $cfg.Intune.FilterName | Should -Not -BeNullOrEmpty
        Find-ZTGraphObject -Uri 'beta/deviceManagement/deviceCompliancePolicies' -Name $cfg.Intune.CompliancePolicy | Should -Not -BeNullOrEmpty
        @(Invoke-ZTGraph -Uri 'beta/deviceManagement/deviceConfigurations' -All |
                Where-Object { $_.'@odata.type' -eq '#microsoft.graph.windowsUpdateForBusinessConfiguration' }).Count | Should -BeGreaterOrEqual 2
    }
    It 'at least one Windows device is Microsoft Entra hybrid joined' {
        @(Invoke-ZTGraph -Uri 'v1.0/devices?$select=trustType,operatingSystem' -All |
                Where-Object { $_.trustType -eq 'ServerAd' -and $_.operatingSystem -like 'Windows*' }).Count | Should -BeGreaterThan 0
    }
    It 'at least one managed Windows device is compliant' {
        @(Invoke-ZTGraph -Uri 'beta/deviceManagement/managedDevices' -All |
                Where-Object { $_.operatingSystem -eq 'Windows' -and $_.complianceState -eq 'compliant' }).Count | Should -BeGreaterThan 0
    }
}
