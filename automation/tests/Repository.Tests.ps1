# Offline tests (no tenant needed) - run locally and in GitHub Actions.
#   Invoke-Pester -Path .\tests\Repository.Tests.ps1 -Output Detailed

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester: variables set in BeforeAll are used in It blocks')]
param()

BeforeDiscovery {
    $script:root = Split-Path -Parent $PSScriptRoot
    $script:scriptFiles = @(Get-ChildItem -Path $root -Recurse -File -Include *.ps1, *.psm1, *.psd1 |
            Where-Object { $_.FullName -notmatch '[\\/](\.git|exports|reports|logs)[\\/]' } |
            ForEach-Object { @{ Name = $_.Name; FullName = $_.FullName } })
    $script:caTemplates = @(Get-ChildItem -Path (Join-Path $root 'config/conditional-access') -Filter *.json |
            ForEach-Object { @{ Name = $_.BaseName; FullName = $_.FullName } })
}

BeforeAll {
    $root = Split-Path -Parent $PSScriptRoot
}

Describe 'PowerShell sources' {
    It '<Name> parses without syntax errors' -ForEach $scriptFiles {
        $tokens = $null; $errors = $null
        [System.Management.Automation.Language.Parser]::ParseFile($FullName, [ref]$tokens, [ref]$errors) | Out-Null
        $errors | Should -BeNullOrEmpty
    }

    It '<Name> is UTF-8 with BOM when it contains non-ASCII characters (Windows PowerShell 5.1)' -ForEach $scriptFiles {
        $bytes = [System.IO.File]::ReadAllBytes($FullName)
        $hasBom = $bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF
        $nonAscii = @($bytes | Where-Object { $_ -gt 127 }).Count -gt 0
        ($hasBom -or -not $nonAscii) | Should -BeTrue
    }
}

Describe 'Lab configuration' {
    BeforeAll { $cfg = Import-PowerShellDataFile -Path (Join-Path $root 'config/lab.config.psd1') }

    It 'has every section' {
        foreach ($k in 'Lab', 'OnPrem', 'Cloud', 'Groups', 'Intune', 'Azure') { $cfg.Keys | Should -Contain $k }
    }
    It 'uses valid IPv4 addresses in the same /24' {
        $ip = [ipaddress]$cfg.OnPrem.DcIPAddress
        $gw = [ipaddress]$cfg.OnPrem.Gateway
        ($ip.GetAddressBytes()[0..2] -join '.') | Should -Be ($gw.GetAddressBytes()[0..2] -join '.')
    }
    It 'keeps 2 emergency access accounts' { $cfg.Cloud.EmergencyAccessCount | Should -BeGreaterOrEqual 2 }
    It 'only allows Canadian Azure regions' { $cfg.Azure.AllowedLocations | ForEach-Object { $_ | Should -Match '^canada' } }
}

Describe 'Users CSV' {
    BeforeAll { $users = @(Import-Csv -Path (Join-Path $root 'config/users.csv') -Encoding UTF8) }

    It 'has the expected columns' {
        foreach ($c in 'GivenName', 'Surname', 'Department', 'Title', 'Office', 'Pilot', 'AdminTier') {
            $users[0].PSObject.Properties.Name | Should -Contain $c
        }
    }
    It 'has unique names' { ($users | ForEach-Object { "$($_.GivenName) $($_.Surname)" } | Sort-Object -Unique).Count | Should -Be $users.Count }
    It 'has at least one Tier 0 admin and one pilot user' {
        @($users | Where-Object AdminTier -eq '0').Count | Should -BeGreaterThan 0
        @($users | Where-Object Pilot -eq 'Y').Count | Should -BeGreaterThan 0
    }
    It 'produces sAMAccountNames of 20 characters max' {
        Import-Module (Join-Path $root 'src/ZTLab/ZTLab.psd1') -Force
        foreach ($u in $users) { (Get-ZTSamAccountName -GivenName $u.GivenName -Surname $u.Surname).Length | Should -BeLessOrEqual 20 }
    }
}

Describe 'Conditional Access template <Name>' -ForEach $caTemplates {
    BeforeAll { $policy = Get-Content -Path $FullName -Raw -Encoding UTF8 | ConvertFrom-Json }

    It 'follows the naming convention CA###-Scope-Apps-Platform-Control' { $policy.displayName | Should -Match '^CA\d{3}-[A-Za-z]+-[A-Za-z]+-' }
    It 'file name matches displayName' { $policy.displayName | Should -Be $Name }
    It 'is report-only (code never enforces)' { $policy.state | Should -Be 'enabledForReportingButNotEnforced' }
    It 'excludes the emergency access group' { $policy.conditions.users.excludeGroups | Should -Contain '{{EXCLUDE_GROUP}}' }
    It 'has a grant or session control' { ($null -ne $policy.grantControls -or $null -ne $policy.sessionControls) | Should -BeTrue }
    It 'documents pillar, license and MITRE mapping' {
        $policy._meta.pillar  | Should -Not -BeNullOrEmpty
        $policy._meta.license | Should -Match '^AAD_PREMIUM(_P2)?$'
        $policy._meta.mitre   | Should -Match 'T\d{4}'
    }
}

Describe 'ARM template' {
    BeforeAll { $arm = Get-Content -Path (Join-Path $root 'infra/azuredeploy.json') -Raw | ConvertFrom-Json }

    It 'is valid JSON with resources' { @($arm.resources).Count | Should -BeGreaterThan 5 }
    It 'enforces the Allowed locations built-in policy' {
        $arm.variables.allowedLocationsPolicyId | Should -Match 'e56962a6-4747-49cd-b67b-bf8b01975c4c'
    }
    It 'protects the workspace with a CanNotDelete lock' {
        @($arm.resources | Where-Object { $_.type -eq 'Microsoft.Authorization/locks' -and $_.properties.level -eq 'CanNotDelete' }).Count | Should -Be 1
    }
    It 'alerts on break-glass sign-ins' {
        @($arm.resources | Where-Object { $_.name -eq 'alert-breakglass-signin' }).Count | Should -Be 1
    }
}
