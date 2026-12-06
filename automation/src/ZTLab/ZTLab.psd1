@{
    RootModule        = 'ZTLab.psm1'
    ModuleVersion     = '1.0.0'
    GUID              = '6f1c2b8e-4d3a-4f7b-9c2e-8a1d5e7f3b90'
    Author            = 'Riyad Trii'
    Description       = 'Helpers for the Hybrid Zero Trust Lab: configuration, logging and Microsoft Graph wrappers (Windows PowerShell 5.1 and PowerShell 7).'
    PowerShellVersion = '5.1'
    FunctionsToExport = @(
        'Get-ZTLabRoot'
        'Get-ZTLabConfig'
        'Write-ZTLog'
        'Remove-ZTDiacritic'
        'Get-ZTSamAccountName'
        'New-ZTRandomPassword'
        'ConvertTo-ZTSecureString'
        'ConvertTo-ZTUtc'
        'Connect-ZTLab'
        'Assert-ZTGraphConnection'
        'Invoke-ZTGraph'
        'Find-ZTGraphObject'
        'Get-ZTGroupByName'
        'Add-ZTGroupMember'
        'Resolve-ZTDirectoryRole'
        'Get-ZTSubscribedSku'
        'Test-ZTServicePlan'
    )
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()
    PrivateData       = @{
        PSData = @{
            Tags       = @('EntraID', 'Intune', 'ZeroTrust', 'MicrosoftGraph', 'ActiveDirectory', 'Lab')
            ProjectUri = 'https://github.com/buildwithRiyad-0x/ad-entra-id-intune-zero-trust-lab'
        }
    }
}
