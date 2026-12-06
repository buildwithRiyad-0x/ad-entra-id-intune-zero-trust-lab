<#
.SYNOPSIS
    Authentication methods policy: passwordless / phishing-resistant ready.
.DESCRIPTION
    - Microsoft Authenticator : enabled for all users (push + passwordless, number matching is built in)
    - FIDO2 / passkeys        : enabled, self-service registration (needed for CA003 phishing-resistant admins
                                and for the break-glass accounts)
    - Temporary Access Pass   : enabled, 60 min, multi-use (onboarding, passkey bootstrap, lost device)
    - Registration campaign   : nudges users to register Microsoft Authenticator at sign-in
    SMS / voice are left unchanged but reported as a finding by the assessment (phishable).
.EXAMPLE
    PS> .\scripts\02-Entra\13-Set-AuthenticationMethods.ps1
#>
[CmdletBinding(SupportsShouldProcess)]
param()

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..\..\src\ZTLab\ZTLab.psd1') -Force
Assert-ZTGraphConnection

$base = 'v1.0/policies/authenticationMethodsPolicy/authenticationMethodConfigurations'
$allUsers = @{ targetType = 'group'; id = 'all_users'; isRegistrationRequired = $false }

$methods = [ordered]@{
    MicrosoftAuthenticator = @{
        '@odata.type'  = '#microsoft.graph.microsoftAuthenticatorAuthenticationMethodConfiguration'
        state          = 'enabled'
        includeTargets = @(@{ targetType = 'group'; id = 'all_users'; isRegistrationRequired = $false; authenticationMode = 'any' })
    }
    Fido2 = @{
        '@odata.type'                    = '#microsoft.graph.fido2AuthenticationMethodConfiguration'
        state                            = 'enabled'
        isSelfServiceRegistrationAllowed = $true
        isAttestationEnforced            = $false
        includeTargets                   = @($allUsers)
    }
    TemporaryAccessPass = @{
        '@odata.type'            = '#microsoft.graph.temporaryAccessPassAuthenticationMethodConfiguration'
        state                    = 'enabled'
        defaultLifetimeInMinutes = 60
        defaultLength            = 12
        isUsableOnce             = $false
        includeTargets           = @($allUsers)
    }
}

foreach ($id in $methods.Keys) {
    if ($PSCmdlet.ShouldProcess($id, 'Enable authentication method')) {
        try {
            Invoke-ZTGraph -Method PATCH -Uri "$base/$id" -Body $methods[$id] | Out-Null
            Write-ZTLog "$id enabled for all users" -Level Ok
        }
        catch { Write-ZTLog "$id : $($_.Exception.Message)" -Level Warn }
    }
}

Write-ZTLog 'Registration campaign (Microsoft Authenticator nudge)' -Level Step
if ($PSCmdlet.ShouldProcess('authenticationMethodsPolicy', 'Enable registration campaign')) {
    try {
        Invoke-ZTGraph -Method PATCH -Uri 'v1.0/policies/authenticationMethodsPolicy' -Body @{
            registrationEnforcement = @{
                authenticationMethodsRegistrationCampaign = @{
                    state                = 'enabled'
                    snoozeDurationInDays = 1
                    includeTargets       = @(@{ id = 'all_users'; targetType = 'group'; targetedAuthenticationMethod = 'microsoftAuthenticator' })
                }
            }
        } | Out-Null
        Write-ZTLog 'Registration campaign enabled' -Level Ok
    }
    catch { Write-ZTLog "Registration campaign: $($_.Exception.Message)" -Level Warn }
}

$policy = Invoke-ZTGraph -Uri 'v1.0/policies/authenticationMethodsPolicy'
$policy.authenticationMethodConfigurations | ForEach-Object { Write-ZTLog ("{0,-25} {1}" -f $_.id, $_.state) }
Write-ZTLog 'Next: 14-New-ConditionalAccess.ps1' -Level Info
