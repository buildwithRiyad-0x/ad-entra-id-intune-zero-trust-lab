# =============================================================================
#  Hybrid Zero Trust Lab - central configuration (single source of truth)
#  Every script reads this file. Edit the values marked  <-- CHANGE  first.
# =============================================================================
@{
    Lab = @{
        Name     = 'Hybrid Zero Trust Lab'
        Prefix   = 'ZT'
        TimeZone = 'Eastern Standard Time'
    }

    # ---------------------------------------------------------------- On-prem
    OnPrem = @{
        DomainFqdn    = 'corp.zerotrust.internal'   # .internal = ICANN-reserved private TLD (2024)
        DomainNetBios = 'CORP'
        DcName        = 'DC01'
        DcIPAddress   = '192.168.214.10'            # VMware VMnet8 (NAT), outside DHCP range .128-.254
        PrefixLength  = 24
        Gateway       = '192.168.214.2'             # VMware NAT gateway + DNS proxy
        DnsForwarders = @('192.168.214.2', '1.1.1.1')
        RootOU        = 'CORP'
        ClientName    = 'CL01'                      # hybrid-joined Windows 11 client
    }

    # ------------------------------------------------------------------ Cloud
    Cloud = @{
        TenantDomain          = 'CHANGEME.onmicrosoft.com'   # <-- CHANGE (initial tenant domain)
        UpnSuffix             = 'CHANGEME.onmicrosoft.com'   # <-- CHANGE (same, or a verified custom domain)
        UsageLocation         = 'CA'
        AllowedCountries      = @('CA')
        EmergencyAccessPrefix = 'ea-breakglass'
        EmergencyAccessCount  = 2

        # Every SKU of this list found in the tenant is assigned to the AllStaff group (group-based licensing)
        LicenseSkus = @('SPE_E5', 'Microsoft_365_E5_(no_Teams)', 'SPB', 'EMSPREMIUM', 'AAD_PREMIUM_P2', 'INTUNE_A')

        # Privileged roles targeted by CA003/CA004 and audited by the assessment (resolved by name at runtime)
        AdminRoles = @(
            'Global Administrator'
            'Privileged Role Administrator'
            'Privileged Authentication Administrator'
            'Security Administrator'
            'Conditional Access Administrator'
            'Intune Administrator'
            'Exchange Administrator'
            'SharePoint Administrator'
            'User Administrator'
            'Helpdesk Administrator'
            'Authentication Administrator'
            'Application Administrator'
            'Cloud Application Administrator'
            'Hybrid Identity Administrator'
            'Billing Administrator'
        )

        # Entra Connect sync identity - excluded from user-based CA policies
        SyncRoles = @('Directory Synchronization Accounts', 'On Premises Directory Sync Account')

        # Cloud-only admin with zero standing access (PIM eligible only)
        CloudAdmin = @{
            UserName      = 'adm.cloudops'
            DisplayName   = 'ADM - Cloud Operations'
            EligibleRoles = @('Global Administrator', 'Intune Administrator', 'Security Administrator', 'Conditional Access Administrator')
        }
    }

    # ----------------------------------------------------------------- Groups
    Groups = @{
        AllStaff           = 'GG-ZT-AllStaff'                 # AD group, synced - licensing + compliance
        Pilot              = 'GG-ZT-Intune-Pilot'             # AD group, synced - pilot ring
        EmergencyExclusion = 'SG-CA-Exclusion-EmergencyAccess'  # cloud, role-assignable (protected membership)
        AutopilotDevices   = 'SG-Intune-AutopilotDP-Devices'  # cloud, owner = Intune Provisioning Client
    }

    # ----------------------------------------------------------------- Intune
    Intune = @{
        MinimumOsVersion = '10.0.26100.0'             # Windows 11 24H2 (23H2 is out of support)
        FilterName       = 'FLT-Windows11-Corporate'
        CompliancePolicy = 'CP-Win11-Baseline'
    }

    # ------------------------------------------------------------------ Azure
    Azure = @{
        Location         = 'canadacentral'
        ResourceGroup    = 'rg-zt-lab-monitoring'
        WorkspaceName    = 'law-zt-lab'
        AllowedLocations = @('canadacentral', 'canadaeast')
        BudgetAmount     = 10
    }
}
