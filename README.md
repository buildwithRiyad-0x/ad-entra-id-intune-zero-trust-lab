# Hybrid Zero Trust Lab: Active Directory · Microsoft Entra ID · Intune · Azure Monitor

**A hybrid Microsoft identity and endpoint environment, built by hand and documented end to end: on-premises Active Directory synced to Microsoft Entra ID, Zero Trust access controls, an Intune-managed Windows 11 workstation, and Azure Monitor detection.**

**Riyad Trii** · Microsoft identity and endpoint administrator (Entra ID, Intune, Active Directory, Azure, PowerShell) · bilingual French / English · open to Identity, Endpoint (Intune), Microsoft 365 and Azure administrator roles. <!-- LinkedIn: add profile link -->

[![CI](https://github.com/buildwithRiyad-0x/ad-entra-id-intune-zero-trust-lab/actions/workflows/ci.yml/badge.svg)](https://github.com/buildwithRiyad-0x/ad-entra-id-intune-zero-trust-lab/actions/workflows/ci.yml)
[![Status](https://img.shields.io/badge/status-phases%200--5%20done%20%C2%B7%20phase%206%20in%20progress-blue)](#status)
[![License: MIT](https://img.shields.io/badge/license-MIT-green)](LICENSE)

🇫🇷 [Version française](README.fr.md)

**Status:** Active Directory, hybrid identity, Zero Trust policies, Intune and monitoring are built (phases 0-5 ✅). The Windows 11 PC is hybrid joined and managed by Intune; its last compliance fix is in progress (phase 6 🔄). Enforcement and the live demo are planned (phase 8 ⏳). Conditional Access runs in **Report-only** until then.

[In 30 seconds](#in-30-seconds) · [What this lab proves](#what-this-lab-proves) · [Evidence](#featured-evidence) · [Status](#status) · [Troubleshooting](#real-troubleshooting) · [Decisions](#key-design-decisions) · [Skills](#skills-demonstrated) · [Docs](#documentation-map)

---

![Architecture diagram: DC01 (Active Directory, Entra Connect Sync) and CL01 (Windows 11) on premises, Microsoft Entra ID, Microsoft Intune and Azure Monitor in the cloud](docs/architecture/architecture-diagram.png)

*Target architecture: the end state after phase 8 (CL01 compliant, Conditional Access enforced). What is done today is in the [status table](#status).*

---

## In 30 seconds

I built a small company's IT environment from scratch, **by hand** in the Microsoft admin portals and Windows consoles (ADUC, GPMC, Entra Connect, Entra admin center, Intune admin center, Azure portal):

- an on-premises **Active Directory** domain with a tiered administration model, synchronized to **Microsoft Entra ID**;
- a **Windows 11** workstation taken from domain join to **Microsoft Entra hybrid join** to **Intune** management;
- **Zero Trust** access controls: every sign-in is checked for *who*, *from which device*, *from where* and *at what risk*;
- **Azure Monitor** collecting the sign-in and audit logs, with a KQL alert that fired for real.

**Why it matters to an employer:** many organizations run this hybrid setup (on-premises AD synced to Entra ID, devices moving to Intune). This lab shows I can build it, secure it, troubleshoot it from error codes, and document it so someone else can review it.

| Business risk | Control in this lab | Evidence |
|---|---|---|
| One stolen password is enough to get in | MFA for all users (CA002), legacy authentication blocked (CA001) | [CA policies](docs/screenshots/06-conditional-access-policies.png) |
| Administrators get phished | Phishing-resistant MFA for admins (CA003), passkeys (FIDO2); SMS and voice call off | [Auth methods](docs/screenshots/05-authentication-methods.png) |
| Admin accounts with standing privileges | PIM: eligible roles, Global Admin activation limited to 2 h with MFA, justification and approval | [PIM settings](docs/screenshots/08-pim-global-admin-settings.png) |
| An AD breach spreads to the cloud | Tiered AD administration; admin accounts never synced; Entra roles only on cloud-only accounts | [OU tree](docs/screenshots/01-ad-tiered-ou-structure.png) · [Users](docs/screenshots/04-synced-users.png) |
| Unmanaged devices reach company data | Intune compliance policy + CA007: compliant **or** hybrid-joined Windows device (Report-only; *compliant only* is the stricter option) | [Compliance policy](docs/screenshots/14-intune-compliance-policy.png) |
| Lost laptop, lateral movement, ransomware techniques | BitLocker XTS-AES 256 (CL01 re-encryption 🔄), Windows LAPS (unique local admin password per PC), 8 ASR rules | [Intune guide](docs/guide/05-intune.md) |
| An attack goes unnoticed | Entra logs in Log Analytics; Sev 0 alert on any break-glass sign-in, fired and triaged | [Alert fired](docs/screenshots/12-break-glass-alert-fired.png) |
| A bad policy locks everyone out | Report-only first, What If, two break-glass accounts excluded from every policy | [What If](docs/screenshots/07-what-if-break-glass-excluded.png) |

> All 9 Conditional Access policies are in **Report-only**: evaluated and logged, not enforced yet. Enforcement is [phase 8](docs/guide/08-validation-and-demo.md) (planned).

---

## What this lab proves

What the risk table does not show:

- **Active Directory with a tiered admin model:** Tier 0/1/2 OUs and admin accounts, AGDLP, a Tier 0 fine-grained password policy (20 characters minimum), and GPOs for Intune auto-enrollment and hardening (LLMNR off, Script Block Logging). → [OU tree](docs/screenshots/01-ad-tiered-ou-structure.png) · [GPOs](docs/screenshots/02-gpo-linked-to-workstations.png)
- **A real device journey:** CL01 went from domain join to Microsoft Entra hybrid join (device key in the TPM, Primary Refresh Token issued) to Intune enrollment through Group Policy. → [dsregcmd](docs/screenshots/15-cl01-hybrid-join-dsregcmd.png) · [Entra device](docs/screenshots/16-cl01-entra-hybrid-joined.png)
- **Self-review before enforcement:** reviewing my own evidence caught and fixed 6 real misconfigurations before any policy was enforced. → [Troubleshooting](docs/troubleshooting.md)
- **Measured posture:** Identity Secure Score baseline of **57.20 %** recorded before enforcement, with the open quick wins listed. → [Secure Score](docs/screenshots/13-identity-secure-score-baseline.png)

---

## Featured evidence

<table>
  <tr>
    <td width="50%" valign="top">
      <a href="docs/screenshots/07-what-if-break-glass-excluded.png"><img src="docs/screenshots/07-what-if-break-glass-excluded.png" alt="What If tool: the 9 Conditional Access policies do not apply to a break-glass account"></a>
      <br><sub><b>What If:</b> none of the 9 policies applies to a break-glass account (8 excluded by group; CA006 targets a user action).</sub>
    </td>
    <td width="50%" valign="top">
      <a href="docs/screenshots/08-pim-global-admin-settings.png"><img src="docs/screenshots/08-pim-global-admin-settings.png" alt="PIM role settings for Global Administrator: 2 hours, MFA, justification, approval"></a>
      <br><sub><b>PIM:</b> Global Administrator activation = 2 h max, MFA, justification and approval.</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <a href="docs/screenshots/11-kql-break-glass-signins.png"><img src="docs/screenshots/11-kql-break-glass-signins.png" alt="Log Analytics KQL query: break-glass sign-in attempts with result codes 50126 and 50055, Conditional Access notApplied"></a>
      <br><sub><b>KQL:</b> break-glass sign-in attempts (50126, 50055), Conditional Access <code>notApplied</code>.</sub>
    </td>
    <td width="50%" valign="top">
      <a href="docs/screenshots/15-cl01-hybrid-join-dsregcmd.png"><img src="docs/screenshots/15-cl01-hybrid-join-dsregcmd.png" alt="dsregcmd /status on CL01: AzureAdJoined YES, DomainJoined YES, TpmProtected YES, DeviceAuthStatus SUCCESS, AzureAdPrt YES"></a>
      <br><sub><b>Hybrid join:</b> <code>dsregcmd /status</code> on CL01, device key in the TPM, PRT issued.</sub>
    </td>
  </tr>
</table>

All 16 redacted screenshots, with context for each: **[evidence gallery](docs/screenshots/README.md)**.

---

## Status

| Phase | Scope | Status |
|---|---|---|
| 0 | [Preparation](docs/guide/README.md#phase-0-preparation): ISOs, tenant, trial licenses (Microsoft 365 Business Premium + Entra ID P2), VMs, snapshots | ✅ Done |
| 1 | [On-premises Active Directory](docs/guide/01-active-directory.md): tiered OUs and admin accounts, AGDLP, FGPP, Protected Users, delegation, GPOs | ✅ Done |
| 2 | [Azure monitoring and governance](docs/guide/02-azure-monitoring.md): Log Analytics, Entra diagnostic settings, Azure Policy, lock, budget, Sev 0 alert | ✅ Done |
| 3 | [Hybrid identity](docs/guide/03-hybrid-identity.md): routable UPN suffix, Entra Connect Sync (PHS, writeback, OU filtering), hybrid join SCP | ✅ Done |
| 4 | [Zero Trust identity](docs/guide/04-zero-trust-access.md): break-glass, authentication methods, 9 CA policies (Report-only), PIM, risk policies, Secure Score baseline | ✅ Done |
| 5 | [Intune](docs/guide/05-intune.md): enrollment settings, assignment filter, compliance policy, update rings, BitLocker, Windows LAPS, ASR | ✅ Done (some items descoped) |
| 6 | [CL01: domain join → hybrid join → Intune](docs/guide/06-cl01-hybrid-join-and-intune.md): joined, hybrid joined, enrolled; 8 of 9 compliance settings green. **Remaining:** BitLocker re-encryption with XTS-AES 256 → *Compliant*, proof of LAPS password and BitLocker key escrowed in Entra ID | 🔄 In progress |
| 7 | Cloud-only Windows 11 device (CL02, Entra joined) | ✂️ Descoped |
| 8 | [Enforcement and demo](docs/guide/08-validation-and-demo.md): CA from Report-only to On, unmanaged host blocked vs CL01 allowed, sign-in log proof, Secure Score "after" | ⏳ Planned |

**Descoped on purpose** (✂️, not done): the cloud-only CL02 device (phase 7), separate antivirus and firewall endpoint security profiles, the settings-catalog hardening profile (`CFG-Win11-Hardening`), Group Policy analytics, and app deployment (Microsoft 365 Apps, Company Portal). They were cut to keep the lab focused on one complete path: hybrid identity → device trust → Conditional Access.

---

## Real troubleshooting

Real incidents from this build, diagnosed from logs and error codes. Full write-ups with commands and lessons: **[docs/troubleshooting.md](docs/troubleshooting.md)**.

| Symptom | Root cause | Fix |
|---|---|---|
| Hybrid join fails at *discover*: `0x801c001d`, AD Configuration Test FAIL | The client could not read the SCP; the Entra Connect device wizard could not sign in | SCP created manually with PowerShell in the AD configuration partition → all DRS tests PASS |
| Join phase error `0x801c03f3`, `error_missing_device` | Managed (PHS) domain: the computer object and its `userCertificate` were not synced yet | Checked the certificate, delta sync, re-ran `Automatic-Device-Join` → registered |
| Intune auto-enrollment fails silently (no event 75/76) | Task result `0x80180018` = `MENROLL_E_USERLICENSE`: the user had no Intune license | License assigned, task re-run → enrolled (`gpresult` → `schtasks` → event log → task result) |
| Compliance *Error* on encryption | Automatic device encryption used XTS-AES 128 during setup, before Intune policy; the cipher cannot change in place | `manage-bde -off C:`, then silent re-encryption with XTS-AES 256 by Intune (🔄 in progress) |
| Evidence review before publishing | 6 misconfigurations, e.g. CA009 had no target resources, PIM approval had no approver | All 6 fixed before any policy was enforced |

---

## Key design decisions

Each decision is written as context → decision → reason → rejected alternative in **[docs/design-decisions.md](docs/design-decisions.md)**.

- **Report-only before enforcement.** Policies are evaluated and logged first, checked with What If and sign-in logs, then switched on in order (phase 8).
- **Break-glass excluded, then watched.** Two cloud-only accounts in a role-assignable exclusion group; any sign-in raises a Sev 0 alert. What you remove in protection, you add back in detection.
- **An AD compromise must not become a tenant compromise.** Admin tier OUs are not synced; privileged Entra roles go only to cloud-only accounts.
- **Password Hash Sync, no PTA or AD FS.** No on-premises dependency for sign-in, leaked-credential detection, and SSO through the PRT on hybrid-joined devices (Seamless SSO disabled).
- **Non-routable `.internal` forest, routable UPN suffix.** Reproduces the common `.local` migration case; without a routable UPN, Intune enrollment fails.
- **Assignment filters and VM-aware compliance.** Endpoint security profiles target *All devices* + `FLT-Windows11-Corporate`; Device Health Attestation is off on VMs, but encryption is still required.

---

## Skills demonstrated

Aligned with **SC-300** (identity), **MD-102** (endpoint) and **AZ-104** (Azure). Full mapping: **[docs/skills-matrix.md](docs/skills-matrix.md)** · [MD-102 / AZ-104 detail](docs/certifications-md102-az104.md).

| Area | Skills and keywords | Evidence |
|---|---|---|
| Active Directory | AD DS, DNS, OU design, tiered administration, AGDLP, FGPP, Protected Users, delegation, Group Policy | [01](docs/screenshots/01-ad-tiered-ou-structure.png) · [02](docs/screenshots/02-gpo-linked-to-workstations.png) |
| Hybrid identity | Entra Connect Sync, PHS, password writeback, OU filtering, UPN suffix, SCP, hybrid join, PRT | [03](docs/screenshots/03-entra-connect-sync-health.png) · [04](docs/screenshots/04-synced-users.png) · [15](docs/screenshots/15-cl01-hybrid-join-dsregcmd.png) · [16](docs/screenshots/16-cl01-entra-hybrid-joined.png) |
| Identity and access (SC-300) | Conditional Access, MFA, passkeys (FIDO2), TAP, named locations, What If, Identity Protection, break-glass | [05](docs/screenshots/05-authentication-methods.png) · [06](docs/screenshots/06-conditional-access-policies.png) · [07](docs/screenshots/07-what-if-break-glass-excluded.png) |
| Privileged access (SC-300) | PIM eligible assignments, activation settings, approval workflow, least privilege | [08](docs/screenshots/08-pim-global-admin-settings.png) · [09](docs/screenshots/09-pim-eligible-admin-roles.png) · [10](docs/screenshots/10-pim-break-glass-permanent.png) |
| Endpoint management (MD-102) | GPO auto-enrollment, compliance policies, assignment filters, update rings, BitLocker, Windows LAPS, ASR | [14](docs/screenshots/14-intune-compliance-policy.png) · [Intune guide](docs/guide/05-intune.md) |
| Azure administration (AZ-104) | Resource groups, tags, Azure Policy, resource locks, budgets, diagnostic settings, action groups | [Monitoring guide](docs/guide/02-azure-monitoring.md) |
| Monitoring and detection | Log Analytics, KQL, scheduled log alerts, alert triage | [11](docs/screenshots/11-kql-break-glass-signins.png) · [12](docs/screenshots/12-break-glass-alert-fired.png) · [13](docs/screenshots/13-identity-secure-score-baseline.png) |
| Troubleshooting | `dsregcmd`, Event Viewer, `schtasks`, `gpresult`, `manage-bde`, Entra and MDM error codes | [Troubleshooting](docs/troubleshooting.md) |
| Automation (bonus) | PowerShell, Microsoft Graph, ARM templates, Pester, PSScriptAnalyzer, GitHub Actions | [automation/](automation/README.md) |

---

## Documentation map

| Document | For whom | What you get |
|---|---|---|
| [Build guide](docs/guide/README.md) | Technical interviewers, engineers | Phase by phase: where to click, what to set, why, how to verify |
| [Design decisions](docs/design-decisions.md) | Architects, interviewers | Each choice with its reason, trade-off and rejected alternative |
| [Troubleshooting](docs/troubleshooting.md) | Support and operations leads | Real incidents: symptom, diagnosis, root cause, fix, lesson |
| [Skills matrix](docs/skills-matrix.md) | Recruiters, hiring managers | Skills → evidence → certification objectives |
| [Evidence gallery](docs/screenshots/README.md) | Everyone | 16 redacted screenshots, each with context |
| [MD-102 / AZ-104 mapping](docs/certifications-md102-az104.md) | Technical recruiters | Lab artifacts mapped to the official skill outlines |
| [Scripted version](automation/README.md) | Engineers | Bonus: PowerShell, Microsoft Graph and ARM version of the lab. Passes offline CI; **not run end to end on a tenant** |
| [docs/fr/](docs/fr/guide-etape-par-etape.md) | French readers | The original French step-by-step guide and [design decisions](docs/fr/choix-techniques.md) |

---

## Tech stack

Windows Server 2022 · AD DS · DNS · Group Policy · Microsoft Entra Connect Sync · Microsoft Entra ID P2 (Conditional Access, PIM, Identity Protection) · Microsoft Intune · Windows 11 Pro 26H2 (vTPM) · Azure Monitor · Log Analytics · KQL · Azure Policy · PowerShell · VMware Workstation Pro 17 · GitHub Actions

---

## About

**Riyad Trii**, Microsoft identity and endpoint administrator: Entra ID, Intune, Active Directory, Azure, PowerShell. Hands-on experience in a hybrid environment in the public sector. Bilingual French and English.

> **Disclaimer:** lab environment built in November-December 2026 with fictitious users. No employer or customer data. Tenant identifiers are redacted. Not affiliated with or endorsed by Microsoft.
