# Skills mapping — MD-102 and AZ-104

[← Back to home](../README.md) · [Skills matrix](skills-matrix.md)

> **Real status (December 2026).** Built by hand: Active Directory, Azure monitoring, hybrid identity and Zero Trust access are done, with the Conditional Access policies in **Report-only** (evaluated and logged, not enforced). Intune is configured, with some items descoped. The Windows 11 client CL01 is hybrid joined and enrolled in Intune; its BitLocker re-encryption is in progress. The cloud-only client CL02 is descoped. Enforcement and the final demo are planned.
> The phase-by-phase [status table](../README.md#status) is on the home page. For a recruiter view of the same skills with evidence links, see the [skills matrix](skills-matrix.md).
> Scripted items live in [`automation/`](../automation/README.md). That folder is a bonus scripted version: it passes offline CI (PSScriptAnalyzer, Pester, ARM validation) but has **not** been run end to end on a tenant.

Mapped against the official skill outlines, read in November 2026:
the **MD-102 Endpoint Administrator** and **AZ-104** study guides, plus the
**AZ-104 prerequisites** learning path (Azure Cloud Shell, JSON ARM templates).

✅ Done (built by hand in the portals and consoles) · 🔄 In progress · ⏳ Planned · ✂️ Descoped (deliberately cut to keep the lab focused) · **Scripted only** = code in `automation/`, not run on a tenant · **Not covered** = outside the scope of this lab

## MD-102 — Microsoft 365 Certified: Endpoint Administrator Associate

### Prepare infrastructure for devices (20–25 %)
| Skill | Lab artifact | Status |
|---|---|---|
| Choose a device join type (registration, Entra join, hybrid) | CL01 hybrid joined ([screenshot 16](screenshots/16-cl01-entra-hybrid-joined.png)); CL02 Entra joined was descoped — [design decisions](design-decisions.md) | ✅ CL01 · ✂️ CL02 |
| Plan and implement groups for devices, including dynamic membership rules | `DYN-Devices-Windows-HybridJoined` / `-EntraJoined` — [`12-New-EntraGroups.ps1`](../automation/scripts/02-Entra/12-New-EntraGroups.ps1) | Scripted only |
| Configure automatic enrollment for Windows | GPO `GPO-Workstations-MDM-AutoEnrollment` ([screenshot 02](screenshots/02-gpo-linked-to-workstations.png)) + MDM user scope; CL01 enrolled | ✅ |
| Configure enrollment settings in Intune | Device settings, compliance settings, MDM scope — [build guide, Intune](guide/05-intune.md) | ✅ |
| Implement compliance policies | `CP-Win11-Baseline` ([screenshot 14](screenshots/14-intune-compliance-policy.png)), also scripted in `20-New-IntuneFoundation.ps1`; CL01 meets 8 of 9 settings, encryption in progress | ✅ policy · 🔄 CL01 compliant |
| Implement Conditional Access policies that require a compliance status | `CA007-…-RequireCompliantOrHybridJoined` (Report-only; enforcement in phase 8) | ✅ Report-only · ⏳ enforcement |
| Implement and manage Windows LAPS by using Intune and Entra ID | `ES-LAPS-Win11` + Entra LAPS setting; proof of the escrowed password in progress. AD LAPS GPO for servers: scripted only (`03-Set-ADSecurityBaseline.ps1`) | ✅ · 🔄 proof |
| Configure Windows Hello for Business by using Intune | No Windows Hello for Business profile built. CA003 (Report-only) requires phishing-resistant MFA, which Windows Hello for Business would satisfy | Not covered |
| Manage local group membership on Windows by using Intune | Account protection → Local user group membership (not built) | Not covered |
| Manage built-in and custom roles, scope tags, multi-admin approval | — | Not covered |

### Manage and maintain devices (25–30 %)
| Skill | Lab artifact | Status |
|---|---|---|
| Choose between Autopilot deployment profiles and device preparation policies | Device preparation (no hardware hash), planned for CL02 (phase 7) | ✂️ |
| Implement Windows client deployment by using Autopilot | `SG-Intune-AutopilotDP-Devices` (owner: Intune Provisioning Client), in `12-New-EntraGroups.ps1` | ✂️ |
| Create device configuration profiles, incl. **Group Policy analytics** | `CFG-Win11-Hardening` + `06-Export-GpoForAnalytics.ps1` (export script exists, scripted only) | ✂️ |
| Target a profile by using **assignment filters** and enrollment-time grouping | `FLT-Windows11-Corporate` (used on every endpoint security profile); device preparation group descoped with CL02 | ✅ filter · ✂️ enrollment-time grouping |
| Perform remote actions: sync, rotate BitLocker keys, rotate local admin passwords | [Build guide, CL01](guide/06-cl01-hybrid-join-and-intune.md) (security evidence on CL01) | ⏳ |
| Plan and implement device upgrades for Windows 11 | Update rings with feature update deferrals and deadlines; `allowWindows11Upgrade` is set in the scripted version | ✅ |

### Protect devices (15–20 %)
| Skill | Lab artifact | Status |
|---|---|---|
| Antivirus policies | `ES-Defender-AV` descoped; antivirus, real-time protection and up-to-date security intelligence are still required by `CP-Win11-Baseline` | ✂️ |
| Disk encryption policies, BitLocker recovery keys | `ES-BitLocker-Win11` (XTS-AES 256, silent), keys escrowed to Entra ID; CL01 re-encryption and key escrow proof in progress | ✅ policy · 🔄 CL01 |
| Firewall policies | `ES-Firewall-Win11` descoped; the firewall is still required by `CP-Win11-Baseline` | ✂️ |
| Attack surface reduction (Zero Trust principles) | `ES-ASR-Win11` — [design decisions](design-decisions.md) | ✅ |
| Security baselines | — | Not covered |
| Update rings, feature and quality updates | `WUfB-Ring0-Pilot`, `WUfB-Ring1-Broad` | ✅ |
| Integrate Intune with Defender for Endpoint (EDR) | — | Not covered |

### Manage and secure applications (15–20 %)
| Skill | Lab artifact | Status |
|---|---|---|
| Deploy apps (Win32, Microsoft Store) | Company Portal (Store), 7-Zip (Win32 bonus) | ✂️ |
| Deploy Microsoft 365 Apps | Microsoft 365 Apps → pilot group | ✂️ |
| Monitor app deployment status | Intune app install status | ✂️ |

### Optimize endpoint operations: automation, monitoring, reporting (10–15 %)
| Skill | Lab artifact | Status |
|---|---|---|
| **Automate Intune management tasks by using PowerShell and Microsoft Graph** | Entire `automation/scripts/` folder, `automation/src/ZTLab` module, export / import | Scripted only |
| **Extend device compliance by using PowerShell** | `custom-compliance/Detect-ZTSecurityPosture.ps1` + rules JSON | Scripted only |
| Reporting, workbooks, exporting reporting data | Intune diagnostic setting `ds-intune-to-law` → Log Analytics (done); `09-intune-compliance.kql` (scripted only) | ✅ |
| Alerts for policy and compliance changes | `alert-conditional-access-change`, Git drift detection | Scripted only |
| Remediations (Endpoint analytics) | Remediations require Windows Enterprise E3/E5, which Business Premium does not include. Endpoint analytics itself was not configured in this lab | Not covered (license) |

## AZ-104 — Microsoft Azure Administrator

| Area / skill | Lab artifact | Status |
|---|---|---|
| **Prerequisites path**: Azure Cloud Shell | Cloud Shell deployment alternative, documented in the [scripted guide](../automation/GUIDE-AUTOMATISE.md) *(French)* | Scripted only |
| **Prerequisites path**: deploy infrastructure with JSON ARM templates | `automation/infra/azuredeploy.json` + parameters file (syntax validated in CI; the lab resources were created in the portal) | Scripted only |
| Create users and groups, manage properties | Break-glass accounts, cloud admin `adm.cloudops`, role-assignable exclusion group (by hand); dynamic groups (Graph, scripted only) | ✅ |
| Manage licenses in Entra ID | Business Premium assigned directly to the pilot user. Group-based licensing on a synced AD group was planned but not applied | ✅ direct assignment |
| Configure self-service password reset | Password writeback enabled in Entra Connect; SSPR itself is an open Secure Score quick win | ✅ writeback · ⏳ SSPR |
| Assign built-in roles at different scopes | Log Analytics Reader for SOC group at RG scope (ARM) | Scripted only |
| Implement and manage Azure Policy | Built-in "Allowed locations" (Canada) | ✅ |
| Configure resource locks | Delete lock (`CanNotDelete`) on the workspace | ✅ |
| Apply and manage tags; manage resource groups | `rg-zt-lab-monitoring`, tag `project = hybrid-zero-trust-lab` | ✅ |
| Manage costs with alerts and budgets | Budget with alerts, 1 GB/day ingestion cap | ✅ |
| Configure log settings in Azure Monitor | Entra diagnostic settings, Intune diagnostic settings (portal; REST in the scripted version) | ✅ |
| Query and analyze logs | Break-glass sign-in query ([screenshot 11](screenshots/11-kql-break-glass-signins.png)); 9 KQL queries in [`automation/infra/kql`](../automation/infra/kql) (scripted only) | ✅ |
| Alert rules and action groups | `alert-breakglass-signin` (Severity 0) + action group `ag-zt-breakglass`, fired and closed ([screenshot 12](screenshots/12-break-glass-alert-fired.png)); CA change alert scripted only | ✅ |

---

[← Skills matrix](skills-matrix.md) · [Back to home](../README.md)
