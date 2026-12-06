# Skills mapping — MD-102 and AZ-104

[← Back to home](../README.md)

> **Planned coverage of the full lab.** This table maps every lab artifact to a certification skill.
> The real progress (what is already built and what is still to come, such as Intune and the Windows 11 clients) is in the
> **Progress** table of the [home page](../README.md). Scripted items live in [`automation/`](../automation).

Mapped against the official outlines read on 2026-11-22:
**MD-102 Endpoint Administrator** (*skills measured as of October 27, 2026*) and the **AZ-104** study guide (*skills measured as of October 26, 2023*), plus the
**AZ-104 prerequisites** learning path (Azure Cloud Shell, JSON ARM templates).

✅ implemented and scripted · 🖱️ implemented through the portal (documented in the lab guide) · ➕ bonus step · 🔜 roadmap

## MD-102 — Microsoft 365 Certified: Endpoint Administrator Associate

### Prepare infrastructure for devices (20–25 %)
| Skill | Lab artifact | |
|---|---|---|
| Choose a device join type (registration, Entra join, hybrid) | CL01 hybrid joined, CL02 Entra joined — [DD-05](02-choix-techniques.md) | ✅ |
| Plan and implement groups for devices, including dynamic membership rules | `DYN-Devices-Windows-HybridJoined` / `-EntraJoined` — `12-New-EntraGroups.ps1` | ✅ |
| Configure automatic enrollment for Windows | GPO `GPO-Workstations-MDM-AutoEnrollment` + MDM user scope | ✅ 🖱️ |
| Configure enrollment settings in Intune | Device settings, compliance settings, MDM scope | 🖱️ |
| Implement compliance policies | `CP-Win11-Baseline` — `20-New-IntuneFoundation.ps1` | ✅ |
| Implement Conditional Access policies that require a compliance status | `CA007-…-RequireCompliantOrHybridJoined` | ✅ |
| Implement and manage Windows LAPS by using Intune and Entra ID | `ES-LAPS-Win11` + Entra LAPS setting + AD LAPS GPO for servers | 🖱️ ✅ |
| Configure Windows Hello for Business by using Intune | Phishing-resistant strength CA003 (WHfB / passkey) | 🖱️ |
| Manage local group membership on Windows by using Intune | Account protection → Local user group membership | ➕ |
| Manage built-in and custom roles, scope tags, multi-admin approval | — | 🔜 |

### Manage and maintain devices (25–30 %)
| Skill | Lab artifact | |
|---|---|---|
| Choose between Autopilot deployment profiles and device preparation policies | Device preparation (no hardware hash) — lab guide phase 6 | ➕ |
| Implement Windows client deployment by using Autopilot | `SG-Intune-AutopilotDP-Devices` (owner: Intune Provisioning Client) | ✅ ➕ |
| Create device configuration profiles, incl. **Group Policy analytics** | `CFG-Win11-Hardening` + `06-Export-GpoForAnalytics.ps1` | ✅ 🖱️ |
| Target a profile by using **assignment filters** and enrollment-time grouping | `FLT-Windows11-Corporate` + device preparation group | ✅ |
| Perform remote actions: sync, rotate BitLocker keys, rotate local admin passwords | Lab guide 5.8 | 🖱️ |
| Plan and implement device upgrades for Windows 11 | Update rings with `allowWindows11Upgrade` | ✅ |

### Protect devices (15–20 %)
| Skill | Lab artifact | |
|---|---|---|
| Antivirus policies | `ES-Defender-AV` | 🖱️ |
| Disk encryption policies, BitLocker recovery keys | `ES-BitLocker-Win11`, keys escrowed to Entra ID | 🖱️ |
| Firewall policies | `ES-Firewall-Win11` | 🖱️ |
| Attack surface reduction (Zero Trust principles) | `ES-ASR-Win11` — [DD-11](02-choix-techniques.md) | 🖱️ |
| Security baselines | Lab guide (conflict management) | ➕ |
| Update rings, feature and quality updates | `WUfB-Ring0-Pilot`, `WUfB-Ring1-Broad` | ✅ |
| Integrate Intune with Defender for Endpoint (EDR) | Next lab #2 | 🔜 |

### Manage and secure applications (15–20 %)
| Skill | Lab artifact | |
|---|---|---|
| Deploy apps (Win32, Microsoft Store) | Company Portal (Store), 7-Zip (Win32 bonus) | 🖱️ ➕ |
| Deploy Microsoft 365 Apps | Microsoft 365 Apps → pilot group | 🖱️ |
| Monitor app deployment status | Intune app install status | 🖱️ |

### Optimize endpoint operations: automation, monitoring, reporting (10–15 %)
| Skill | Lab artifact | |
|---|---|---|
| **Automate Intune management tasks by using PowerShell and Microsoft Graph** | Entire `automation/scripts/` folder, `automation/src/ZTLab` module, export / import | ✅ |
| **Extend device compliance by using PowerShell** | `custom-compliance/Detect-ZTSecurityPosture.ps1` + rules JSON | ✅ ➕ |
| Reporting, workbooks, exporting reporting data | Intune diagnostic settings → Log Analytics, `09-intune-compliance.kql` | ✅ |
| Alerts for policy and compliance changes | `alert-conditional-access-change`, Git drift detection | ✅ |
| Endpoint analytics / Remediations | Requires Windows Enterprise E3/E5 (not in Business Premium) | 🔜 |

## AZ-104 — Microsoft Azure Administrator

| Area / skill | Lab artifact | |
|---|---|---|
| **Prerequisites path**: Azure Cloud Shell | Cloud Shell deployment alternative (lab guide phase 2) | ✅ |
| **Prerequisites path**: deploy infrastructure with JSON ARM templates | `automation/infra/azuredeploy.json` + parameters file | ✅ |
| Create users and groups, manage properties | Break-glass, cloud admin, dynamic groups (Graph) | ✅ |
| Manage licenses in Entra ID | Group-based licensing on a synced AD group | ✅ |
| Configure self-service password reset | SSPR + on-premises writeback | 🖱️ |
| Assign built-in roles at different scopes | Log Analytics Reader for SOC group at RG scope (ARM) | ✅ |
| Implement and manage Azure Policy | Built-in "Allowed locations" (Canada) | ✅ |
| Configure resource locks | `CanNotDelete` on the workspace | ✅ |
| Apply and manage tags; manage resource groups | Tags in template, `rg-zt-lab-monitoring` | ✅ |
| Manage costs with alerts and budgets | Monthly budget, 80 % / 100 % notifications, ingestion cap | ✅ |
| Configure log settings in Azure Monitor | Entra diagnostic settings (REST), Intune diagnostic settings | ✅ 🖱️ |
| Query and analyze logs | 9 KQL queries in `automation/infra/kql` | ✅ |
| Alert rules and action groups | 2 log search alerts + action group | ✅ |
