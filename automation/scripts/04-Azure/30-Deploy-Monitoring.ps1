#Requires -Modules Az.Accounts, Az.Resources
<#
.SYNOPSIS
    Deploys the monitoring & governance stack (infra\azuredeploy.json) and streams Entra ID logs to it.
.DESCRIPTION
    1. Azure context + resource providers
    2. (optional, needs a Graph session) cloud group SG-Azure-SOC-LogReaders + SOC analyst -> Log Analytics Reader
    3. Resource group + ARM deployment: Log Analytics (1 GB/day cap), CanNotDelete lock, Azure Policy "Allowed
       locations" (Canada), action group, 2 log search alerts, monthly budget, RBAC
    4. Entra ID diagnostic settings (tenant scope, REST) -> workspace
    Run it EARLY in the lab: Entra logs can take a while (up to several hours, documented up to 3 days)
    to reach the workspace the first time.
.EXAMPLE
    PS> .\scripts\04-Azure\30-Deploy-Monitoring.ps1 -AlertEmail secops@contoso.com
.EXAMPLE
    Cloud Shell alternative (AZ-104 prerequisite path):
    az group create -n rg-zt-lab-monitoring -l canadacentral
    az deployment group create -g rg-zt-lab-monitoring -f azuredeploy.json -p alertEmail=secops@contoso.com
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)][string]$AlertEmail,
    [string]$SubscriptionId,
    [switch]$SkipBudget,
    [switch]$IncludeRiskLogs,
    [string]$LogReaderGroupName = 'SG-Azure-SOC-LogReaders'
)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..\..\src\ZTLab\ZTLab.psd1') -Force
$cfg = Get-ZTLabConfig
$az  = $cfg.Azure
$template = Join-Path $PSScriptRoot '..\..\infra\azuredeploy.json'

# ------------------------------------------------------------------ 1. Azure context
Write-ZTLog 'Azure context' -Level Step
$ctx = Get-AzContext
if (-not $ctx) { Connect-AzAccount -Tenant $cfg.Cloud.TenantDomain | Out-Null }
if ($SubscriptionId) { Set-AzContext -Subscription $SubscriptionId | Out-Null }
$ctx = Get-AzContext
if (-not $ctx.Subscription) {
    throw 'No Azure subscription in this tenant. Activate one with the tenant admin (Azure free account or pay-as-you-go) - see automation\GUIDE-AUTOMATISE.md phase 0.'
}
Write-ZTLog "Subscription: $($ctx.Subscription.Name) ($($ctx.Subscription.Id))" -Level Ok

foreach ($rp in 'Microsoft.OperationalInsights', 'Microsoft.Insights', 'Microsoft.AlertsManagement', 'Microsoft.Consumption', 'Microsoft.PolicyInsights') {
    $state = @(Get-AzResourceProvider -ProviderNamespace $rp)[0].RegistrationState
    if ($state -ne 'Registered') {
        Register-AzResourceProvider -ProviderNamespace $rp | Out-Null
        Write-ZTLog "Resource provider $rp registering" -Level Info
    }
}

# ------------------------------------------------------------------ 2. SOC log reader group (Graph, optional)
$readerId = ''
if ((Get-Command Get-MgContext -ErrorAction SilentlyContinue) -and (Get-MgContext)) {
    Write-ZTLog "RBAC group $LogReaderGroupName (Log Analytics Reader)" -Level Step
    $g = Get-ZTGroupByName -Name $LogReaderGroupName
    if (-not $g -and $PSCmdlet.ShouldProcess($LogReaderGroupName, 'Create cloud group')) {
        $g = Invoke-ZTGraph -Method POST -Uri 'v1.0/groups' -Body @{
            displayName = $LogReaderGroupName; description = 'SOC analysts - Log Analytics Reader on rg-zt-lab-monitoring'
            mailEnabled = $false; mailNickname = 'sg-azure-soc-logreaders'; securityEnabled = $true
        }
        Start-Sleep -Seconds 10
    }
    $analystUpn = "philippe.pelletier@$($cfg.Cloud.UpnSuffix)"
    try {
        $analyst = Invoke-ZTGraph -Uri "v1.0/users/$($analystUpn)?`$select=id"
        if (Add-ZTGroupMember -GroupId $g.id -MemberId $analyst.id) { Write-ZTLog "$analystUpn added (SOC analyst)" -Level Ok }
    }
    catch { Write-ZTLog "$analystUpn not found yet (sync) - add a member later" -Level Warn }
    $readerId = $g.id
}
else { Write-ZTLog 'No Graph session - RBAC group skipped (run Connect-ZTLab first to include it)' -Level Warn }

# ------------------------------------------------------------------ 3. ARM deployment
Write-ZTLog "Resource group $($az.ResourceGroup) + ARM deployment" -Level Step
if ($PSCmdlet.ShouldProcess($az.ResourceGroup, 'Deploy monitoring stack')) {
    New-AzResourceGroup -Name $az.ResourceGroup -Location $az.Location -Tag @{ project = 'hybrid-zero-trust-lab'; environment = 'lab' } -Force | Out-Null
    $params = @{
        workspaceName          = $az.WorkspaceName
        allowedLocations       = @($az.AllowedLocations)
        alertEmail             = $AlertEmail
        emergencyAccessPrefix  = $cfg.Cloud.EmergencyAccessPrefix
        deployBudget           = (-not $SkipBudget)
        budgetAmount           = [int]$az.BudgetAmount
        logReaderGroupObjectId = $readerId
    }
    $dep = New-AzResourceGroupDeployment -Name ('zt-monitoring-{0:yyyyMMdd-HHmm}' -f (Get-Date)) `
        -ResourceGroupName $az.ResourceGroup -TemplateFile $template -TemplateParameterObject $params
    if ($dep.ProvisioningState -ne 'Succeeded') { throw "Deployment state: $($dep.ProvisioningState)" }
    $workspaceId = $dep.Outputs['workspaceResourceId'].Value
    Write-ZTLog "Workspace: $workspaceId" -Level Ok
}
else { return }

# ------------------------------------------------------------------ 4. Entra ID diagnostic settings (tenant scope)
Write-ZTLog 'Microsoft Entra ID diagnostic settings -> Log Analytics' -Level Step
$core = @('AuditLogs', 'SignInLogs', 'NonInteractiveUserSignInLogs', 'ServicePrincipalSignInLogs', 'ManagedIdentitySignInLogs')
$full = $core + @('ProvisioningLogs', 'MicrosoftGraphActivityLogs')
if ($IncludeRiskLogs) { $full += @('RiskyUsers', 'UserRiskEvents', 'RiskyServicePrincipals', 'ServicePrincipalRiskEvents') }

$path = '/providers/microsoft.aadiam/diagnosticSettings/zt-lab-entra-to-law?api-version=2017-04-01'
foreach ($set in @(, $full) + @(, $core)) {
    $payload = @{ properties = @{ workspaceId = $workspaceId; logs = @($set | ForEach-Object { @{ category = $_; enabled = $true } }) } } |
        ConvertTo-Json -Depth 6
    $r = Invoke-AzRestMethod -Method PUT -Path $path -Payload $payload
    if ($r.StatusCode -in 200, 201) { Write-ZTLog "Entra logs streamed: $($set -join ', ')" -Level Ok; break }
    Write-ZTLog "Diagnostic settings rejected ($($r.StatusCode)) - retrying with core categories. $($r.Content)" -Level Warn
}

Write-Host ''
Write-Host 'Portal (3 min): Intune admin center > Tenant administration > Diagnostic settings > Add:' -ForegroundColor Cyan
Write-Host "  AuditLogs, OperationalLogs, DeviceComplianceOrg, Devices -> workspace $($az.WorkspaceName)" -ForegroundColor Cyan
Write-Host 'Then: Entra admin center > Monitoring & health > Workbooks > "Conditional Access Insights and Reporting".' -ForegroundColor Cyan
Write-Host 'KQL hunting queries: infra\kql\*.kql' -ForegroundColor Cyan
