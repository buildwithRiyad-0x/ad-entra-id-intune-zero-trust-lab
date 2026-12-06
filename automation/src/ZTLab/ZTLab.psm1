# =============================================================================
#  ZTLab - shared helpers for the Hybrid Zero Trust Lab
#  Compatible with Windows PowerShell 5.1 (domain controller) and PowerShell 7 (admin host).
#  Graph calls use Invoke-MgGraphRequest only -> only Microsoft.Graph.Authentication is needed.
# =============================================================================

$script:RoleCache = $null
$script:SkuCache  = $null

# ----------------------------------------------------------------------------- Config & logging
function Get-ZTLabRoot {
    <# .SYNOPSIS Returns the repository root folder (two levels above this module). #>
    [CmdletBinding()]
    param()
    Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
}

function Get-ZTLabConfig {
    <# .SYNOPSIS Loads config\lab.config.psd1 and warns if placeholders are still present. #>
    [CmdletBinding()]
    param([string]$Path = (Join-Path (Get-ZTLabRoot) 'config\lab.config.psd1'))

    if (-not (Test-Path -Path $Path)) { throw "Configuration file not found: $Path" }
    $cfg = Import-PowerShellDataFile -Path $Path
    if ($cfg.Cloud.TenantDomain -match 'CHANGEME') {
        Write-Warning "config\lab.config.psd1: Cloud.TenantDomain / Cloud.UpnSuffix still contain CHANGEME."
    }
    return $cfg
}

function Write-ZTLog {
    <# .SYNOPSIS Console + file logging (logs\lab-yyyyMMdd.log). #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)][string]$Message,
        [ValidateSet('Info', 'Ok', 'Warn', 'Error', 'Step')][string]$Level = 'Info'
    )
    $map = @{
        Info  = @('[i]', 'Gray')
        Ok    = @('[+]', 'Green')
        Warn  = @('[!]', 'Yellow')
        Error = @('[x]', 'Red')
        Step  = @('==>', 'Cyan')
    }
    $ts = Get-Date -Format 'HH:mm:ss'
    Write-Host ("{0} {1} {2}" -f $ts, $map[$Level][0], $Message) -ForegroundColor $map[$Level][1]

    try {
        $logDir = Join-Path (Get-ZTLabRoot) 'logs'
        if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
        $file = Join-Path $logDir ('lab-{0:yyyyMMdd}.log' -f (Get-Date))
        Add-Content -Path $file -Value ("{0} [{1}] {2}" -f (Get-Date -Format 's'), $Level, $Message) -Encoding UTF8
    }
    catch { Write-Verbose "Log file not writable: $($_.Exception.Message)" }
}

# ----------------------------------------------------------------------------- String / secret helpers
function Remove-ZTDiacritic {
    <# .SYNOPSIS 'Émilie Côté' -> 'Emilie Cote' #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory, ValueFromPipeline)][AllowEmptyString()][string]$Text)
    process {
        $normalized = $Text.Normalize([Text.NormalizationForm]::FormD)
        $sb = New-Object System.Text.StringBuilder
        foreach ($c in $normalized.ToCharArray()) {
            if ([Globalization.CharUnicodeInfo]::GetUnicodeCategory($c) -ne [Globalization.UnicodeCategory]::NonSpacingMark) {
                [void]$sb.Append($c)
            }
        }
        $sb.ToString().Normalize([Text.NormalizationForm]::FormC)
    }
}

function Get-ZTSamAccountName {
    <# .SYNOPSIS prenom.nom, ASCII, lowercase, max 20 chars (sAMAccountName limit). #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$GivenName,
        [Parameter(Mandatory)][string]$Surname,
        [string]$Prefix = ''
    )
    $raw = ('{0}{1}.{2}' -f $Prefix, (Remove-ZTDiacritic $GivenName), (Remove-ZTDiacritic $Surname)).ToLowerInvariant()
    $sam = $raw -replace '[^a-z0-9.\-]', ''
    if ($sam.Length -gt 20) { $sam = $sam.Substring(0, 20) }
    return $sam.TrimEnd('.', '-')
}

function New-ZTRandomPassword {
    <# .SYNOPSIS Cryptographically random password containing upper, lower, digit and symbol. #>
    [CmdletBinding()]
    [OutputType([string])]
    param([ValidateRange(16, 128)][int]$Length = 32)

    $chars = 'abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789!@#%^*-_=+?'.ToCharArray()
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        do {
            $bytes = New-Object byte[] $Length
            $rng.GetBytes($bytes)
            $candidate = -join ($bytes | ForEach-Object { $chars[$_ % $chars.Length] })
        } until ($candidate -cmatch '[a-z]' -and $candidate -cmatch '[A-Z]' -and $candidate -match '\d' -and $candidate -match '[^a-zA-Z0-9]')
    }
    finally { $rng.Dispose() }
    return $candidate
}

function ConvertTo-ZTSecureString {
    <# .SYNOPSIS Builds a SecureString without ConvertTo-SecureString -AsPlainText. #>
    [CmdletBinding()]
    [OutputType([securestring])]
    param([Parameter(Mandatory)][string]$PlainText)
    $ss = New-Object System.Security.SecureString
    foreach ($ch in $PlainText.ToCharArray()) { $ss.AppendChar($ch) }
    $ss.MakeReadOnly()
    return $ss
}

function ConvertTo-ZTUtc {
    <# .SYNOPSIS Normalizes Graph date values (string or DateTime) to UTC DateTime. #>
    [CmdletBinding()]
    param($Value)
    if ($null -eq $Value -or "$Value" -eq '') { return $null }
    if ($Value -is [datetime]) {
        if ($Value.Kind -eq [DateTimeKind]::Local) { return $Value.ToUniversalTime() }
        return [datetime]::SpecifyKind($Value, [DateTimeKind]::Utc)
    }
    $styles = [Globalization.DateTimeStyles]::AssumeUniversal -bor [Globalization.DateTimeStyles]::AdjustToUniversal
    return [datetime]::Parse("$Value", [Globalization.CultureInfo]::InvariantCulture, $styles)
}

# ----------------------------------------------------------------------------- Microsoft Graph
$script:GraphScopes = @(
    'User.ReadWrite.All'
    'Group.ReadWrite.All'
    'Directory.Read.All'
    'Device.Read.All'
    'Organization.Read.All'
    'RoleManagement.ReadWrite.Directory'
    'Policy.Read.All'
    'Policy.ReadWrite.ConditionalAccess'
    'Policy.ReadWrite.AuthenticationMethod'
    'Policy.ReadWrite.SecurityDefaults'
    'Application.ReadWrite.All'
    'LicenseAssignment.ReadWrite.All'
    'AuditLog.Read.All'
    'UserAuthenticationMethod.Read.All'
    'SecurityEvents.Read.All'
    'DeviceManagementConfiguration.ReadWrite.All'
    'DeviceManagementManagedDevices.Read.All'
    'DeviceManagementServiceConfig.ReadWrite.All'
)

function Connect-ZTLab {
    <#
    .SYNOPSIS Interactive delegated sign-in to Microsoft Graph with every scope the lab needs.
    .NOTES   First run shows an admin consent prompt ("Consent on behalf of your organization").
    #>
    [CmdletBinding()]
    param(
        [string[]]$AdditionalScopes,
        [hashtable]$Config
    )
    if (-not $Config) { $Config = Get-ZTLabConfig }
    if (-not (Get-Module -ListAvailable -Name Microsoft.Graph.Authentication)) {
        throw 'Module Microsoft.Graph.Authentication missing. Run scripts\00-Host\Install-LabPrerequisites.ps1 first.'
    }
    Import-Module Microsoft.Graph.Authentication -ErrorAction Stop

    $scopes = @($script:GraphScopes + $AdditionalScopes | Where-Object { $_ } | Select-Object -Unique)
    $ctx = Get-MgContext
    $missing = @()
    if ($ctx) { $missing = @($scopes | Where-Object { $ctx.Scopes -notcontains $_ }) }

    if (-not $ctx -or $missing.Count -gt 0) {
        Connect-MgGraph -TenantId $Config.Cloud.TenantDomain -Scopes $scopes -NoWelcome -ErrorAction Stop
        $ctx = Get-MgContext
    }
    Write-ZTLog "Microsoft Graph: $($ctx.Account) | tenant $($ctx.TenantId)" -Level Ok
}

function Assert-ZTGraphConnection {
    [CmdletBinding()]
    param()
    if (-not (Get-Command Get-MgContext -ErrorAction SilentlyContinue) -or -not (Get-MgContext)) {
        throw 'Not connected to Microsoft Graph. Run: Import-Module .\src\ZTLab\ZTLab.psd1; Connect-ZTLab'
    }
}

function Invoke-ZTGraph {
    <#
    .SYNOPSIS Thin wrapper around Invoke-MgGraphRequest: JSON body, PSObject output, optional paging.
    .PARAMETER Uri  Relative ('v1.0/groups', 'beta/deviceManagement/...') or absolute URI.
    .PARAMETER All  Follows @odata.nextLink and streams every item of 'value'.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)][string]$Uri,
        [ValidateSet('GET', 'POST', 'PATCH', 'PUT', 'DELETE')][string]$Method = 'GET',
        $Body,
        [switch]$All
    )
    $request = @{ Method = $Method; Uri = $Uri; OutputType = 'PSObject'; ErrorAction = 'Stop' }
    if ($PSBoundParameters.ContainsKey('Body') -and $null -ne $Body) {
        if ($Body -is [string]) { $request.Body = $Body }
        else { $request.Body = ConvertTo-Json -InputObject $Body -Depth 30 -Compress }
        $request.ContentType = 'application/json'
    }

    $response = Invoke-MgGraphRequest @request
    if (-not $All) { return $response }

    while ($null -ne $response) {
        if ($response.PSObject.Properties.Name -contains 'value') {
            foreach ($item in $response.value) { $item }
        }
        $next = $response.'@odata.nextLink'
        if ([string]::IsNullOrEmpty($next)) { break }
        $response = Invoke-MgGraphRequest -Method GET -Uri $next -OutputType PSObject -ErrorAction Stop
    }
}

function Find-ZTGraphObject {
    <# .SYNOPSIS Lists a collection and returns the first object whose $Property equals $Name (client-side). #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Uri,
        [Parameter(Mandatory)][string]$Name,
        [string]$Property = 'displayName'
    )
    Invoke-ZTGraph -Uri $Uri -All | Where-Object { $_.$Property -eq $Name } | Select-Object -First 1
}

function Get-ZTGroupByName {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)
    $safe = $Name.Replace("'", "''")
    $uri = "v1.0/groups?`$filter=displayName eq '$safe'&`$select=id,displayName,groupTypes,membershipRule,onPremisesSyncEnabled,isAssignableToRole,assignedLicenses,securityEnabled"
    Invoke-ZTGraph -Uri $uri -All | Select-Object -First 1
}

function Add-ZTGroupMember {
    <# .SYNOPSIS Idempotent group membership (returns $true when a member was added). #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$GroupId,
        [Parameter(Mandatory)][string]$MemberId
    )
    $current = @(Invoke-ZTGraph -Uri "v1.0/groups/$GroupId/members?`$select=id" -All | ForEach-Object { $_.id })
    if ($current -contains $MemberId) { return $false }
    $body = @{ '@odata.id' = "https://graph.microsoft.com/v1.0/directoryObjects/$MemberId" }
    Invoke-ZTGraph -Method POST -Uri "v1.0/groups/$GroupId/members/`$ref" -Body $body | Out-Null
    return $true
}

function Resolve-ZTDirectoryRole {
    <# .SYNOPSIS Role display name -> role template ID (robust vs hard-coded GUIDs). #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string[]]$DisplayName,
        [switch]$SkipMissing
    )
    if (-not $script:RoleCache) {
        $script:RoleCache = @{}
        Invoke-ZTGraph -Uri 'v1.0/roleManagement/directory/roleDefinitions?$select=id,displayName,templateId' -All |
            ForEach-Object { $script:RoleCache[$_.displayName] = $_.templateId }
    }
    foreach ($name in $DisplayName) {
        if ($script:RoleCache.ContainsKey($name)) {
            [pscustomobject]@{ DisplayName = $name; TemplateId = $script:RoleCache[$name] }
        }
        elseif ($SkipMissing) { Write-ZTLog "Directory role '$name' not found in this tenant - skipped" -Level Warn }
        else { throw "Directory role '$name' not found." }
    }
}

function Get-ZTSubscribedSku {
    [CmdletBinding()]
    param([switch]$Refresh)
    if ($Refresh -or -not $script:SkuCache) {
        $script:SkuCache = @(Invoke-ZTGraph -Uri 'v1.0/subscribedSkus' -All)
    }
    return $script:SkuCache
}

function Test-ZTServicePlan {
    <# .SYNOPSIS True if an active SKU of the tenant contains the service plan (ex: AAD_PREMIUM_P2). #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$ServicePlanName)
    foreach ($sku in Get-ZTSubscribedSku) {
        if ($sku.capabilityStatus -notin @('Enabled', 'Warning')) { continue }
        if (@($sku.servicePlans | Where-Object { $_.servicePlanName -eq $ServicePlanName }).Count -gt 0) { return $true }
    }
    return $false
}

Export-ModuleMember -Function *-ZT*
