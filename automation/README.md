# Automation: scripted version (bonus)

[← Back to README](../README.md)

[![CI](https://github.com/buildwithRiyad-0x/ad-entra-id-intune-zero-trust-lab/actions/workflows/ci.yml/badge.svg)](https://github.com/buildwithRiyad-0x/ad-entra-id-intune-zero-trust-lab/actions/workflows/ci.yml)

I built the lab on the main page **by hand** in the portals and consoles, so that I understood every step.
This folder also holds an **automated** version of the same environment, written in PowerShell and Microsoft Graph.

> **Status:** the scripts pass offline checks in GitHub Actions: PSScriptAnalyzer linting, Pester tests and ARM template validation.
> They have **not been run end to end** on a tenant. Read them before you run them against a real tenant.
> The evidence in [`docs/screenshots`](../docs/screenshots) comes from the hand-built lab, not from these scripts.

## What the scripts cover

| Pillar | What it does | Code |
|---|---|---|
| **On-premises identity** | AD DS forest (`.internal`), tiered administration model (Tier 0/1/2 OUs, separate admin accounts that are never synchronized, `Protected Users`, FGPP), AGDLP groups, help desk delegation, AD Recycle Bin, KDS root key | [`scripts/01-OnPrem`](scripts/01-OnPrem) |
| **Hybrid identity** | Entra Connect prerequisites, UPN remediation, hybrid join prerequisites (the SCP itself is set in the Entra Connect wizard, see [GUIDE-AUTOMATISE.md, step 3.2](GUIDE-AUTOMATISE.md#32-microsoft-entra-connect-sync)), group-based licensing on a synced AD group | [`04-Set-HybridIdentityPrereqs.ps1`](scripts/01-OnPrem/04-Set-HybridIdentityPrereqs.ps1), [`12-New-EntraGroups.ps1`](scripts/02-Entra/12-New-EntraGroups.ps1) |
| **Access (Zero Trust)** | 9 Conditional Access policies as **parameterized JSON**, always deployed in Report-only; 2 break-glass accounts in a *role-assignable* exclusion group; passkeys / FIDO2 / TAP; PIM with no standing admin access (break-glass accounts excepted, by design) | [`config/conditional-access`](config/conditional-access), [`scripts/02-Entra`](scripts/02-Entra) |
| **Devices** | Assignment filter, compliance policy, update rings, custom compliance in PowerShell, GPO export for Group Policy analytics; export and re-import of Intune policies, endpoint security included (the profiles themselves are created in the portal, see [GUIDE-AUTOMATISE.md](GUIDE-AUTOMATISE.md), step 5.3) | [`scripts/03-Intune`](scripts/03-Intune) |
| **Monitoring and governance** | **ARM** template: Log Analytics workspace (Canada, 1 GB/day cap), delete lock, Azure Policy *Allowed locations*, action group, alerts (break-glass sign-in, Conditional Access changes), budget, least-privilege RBAC; 9 **KQL** queries | [`infra`](infra), [`infra/kql`](infra/kql), [`30-Deploy-Monitoring.ps1`](scripts/04-Azure/30-Deploy-Monitoring.ps1) |
| **Assurance** | Zero Trust assessment (about 30 read-only checks, MITRE ATT&CK mapping, before/after HTML report); configuration exported to Git (drift detection and restore); Pester tests | [`40-Invoke-ZeroTrustAssessment.ps1`](scripts/05-Validation/40-Invoke-ZeroTrustAssessment.ps1), [`tests`](tests) |

### Where the scripted version differs from the hand-built lab

| Topic | Scripted version | Hand-built lab |
|---|---|---|
| Hybrid join SCP | Configured in the Entra Connect wizard (*Configure device options*), as described in the guide | The wizard could not sign in, so the SCP was created manually with PowerShell, following Microsoft's documented procedure |
| Licensing | Group-based licensing on the synced `GG-ZT-AllStaff` group | Business Premium assigned directly to the pilot user to unblock Intune enrollment |
| Conditional Access | Always created in Report-only; the code never enforces a policy | Report-only; enforcement is planned for phase 8 |

## Engineering choices

- **Microsoft Graph only.** Every call goes through `Invoke-MgGraphRequest`, so only `Microsoft.Graph.Authentication` is needed. The MSOnline and AzureAD modules were retired in 2025.
- **No tenant identifiers in Git.** The CA templates use tokens (`{{EXCLUDE_GROUP}}`, `{{ADMIN_ROLES}}`...) that are resolved at run time. Roles are resolved by display name.
- **Safe by default.** The code never turns on a CA policy. The exclusion group is *role-assignable*, so only privileged admins can change its membership.
- **An AD compromise must not become a tenant compromise.** Privileged Entra roles go only to cloud-only accounts, and the assessment fails if a synced account holds one.
- **VM-friendly compliance.** *Device Health Attestation* settings are opt-in (`-IncludeHealthAttestation`) because they are not reliable on a virtual machine.

## Layout

```
GUIDE-AUTOMATISE.md            full walkthrough of the scripted build (French)
PSScriptAnalyzerSettings.psd1  lint rules used by CI
config/          lab.config.psd1 (single source of configuration), users.csv, conditional-access/*.json
src/ZTLab/       shared module: configuration, logging, Graph calls, roles and licenses
scripts/         00-Host, 01-OnPrem, 02-Entra, 03-Intune, 04-Azure, 05-Validation
infra/           azuredeploy.json (ARM), parameters, kql/*.kql
tests/           Pester: Repository (offline, CI) + Tenant (live tenant)
evidence/        reports generated on the client machines
reports/         Zero Trust assessment reports (not committed)
```

## Quick start

Run every command from this folder (`automation/`). The full walkthrough, with the portal settings and troubleshooting, is **[GUIDE-AUTOMATISE.md](GUIDE-AUTOMATISE.md)** (written in French).

```powershell
# Admin workstation (PowerShell 7)
.\scripts\00-Host\Install-LabPrerequisites.ps1
# edit config\lab.config.psd1 (TenantDomain / UpnSuffix)

# DC01 (Windows PowerShell 5.1, as Administrator)
.\scripts\01-OnPrem\01-Initialize-DC.ps1           # run twice (rename, then forest)
.\scripts\01-OnPrem\02-New-ADTieredStructure.ps1
.\scripts\01-OnPrem\03-Set-ADSecurityBaseline.ps1
.\scripts\01-OnPrem\04-Set-HybridIdentityPrereqs.ps1   # then install Entra Connect Sync (see the guide)

# Cloud (PowerShell 7)
Import-Module .\src\ZTLab\ZTLab.psd1; Connect-ZTLab
.\scripts\04-Azure\30-Deploy-Monitoring.ps1 -AlertEmail <email>
.\scripts\05-Validation\40-Invoke-ZeroTrustAssessment.ps1 -Label before
.\scripts\02-Entra\11-New-EmergencyAccess.ps1
.\scripts\02-Entra\12-New-EntraGroups.ps1
.\scripts\02-Entra\13-Set-AuthenticationMethods.ps1
.\scripts\02-Entra\14-New-ConditionalAccess.ps1 -DisableSecurityDefaults
.\scripts\02-Entra\15-New-PimAssignments.ps1
.\scripts\03-Intune\20-New-IntuneFoundation.ps1
.\scripts\05-Validation\40-Invoke-ZeroTrustAssessment.ps1 -Label after
.\scripts\03-Intune\21-Export-ZTLabConfig.ps1
```

## Continuous integration

The workflow [`.github/workflows/ci.yml`](../.github/workflows/ci.yml) runs on every push to `main` and on every pull request:

| Step | What it checks |
|---|---|
| PSScriptAnalyzer | Lints all of `automation/` with [`PSScriptAnalyzerSettings.psd1`](PSScriptAnalyzerSettings.psd1); the build fails on any error-severity finding |
| Pester (offline) | Runs [`tests/Repository.Tests.ps1`](tests/Repository.Tests.ps1) and publishes the results as a build artifact |
| ARM template | Checks the syntax of [`infra/azuredeploy.json`](infra/azuredeploy.json) (Bicep decompile) |

[`tests/Tenant.Tests.ps1`](tests/Tenant.Tests.ps1) needs a live tenant connection, so CI does not run it.

---

[← Back to README](../README.md)
