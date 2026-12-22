# Build guide: Hybrid Zero Trust lab (AD · Entra ID · Intune)

[Home](../../README.md) › Build guide

A phase-by-phase record of how the lab was built **by hand** in the Windows consoles and Microsoft portals (ADUC, GPMC, Entra admin center, Intune admin center, Azure portal, Entra Connect). Each step says where to click, what to enter, why, and how to check it.

French original: [docs/fr/guide-etape-par-etape.md](../fr/guide-etape-par-etape.md). Where the original plan and the real build differ, these English pages describe **what was actually done**.

## Who this guide is for

| Reader | Start here |
|---|---|
| Recruiter or hiring manager | The [phase table](#phases) and the **Evidence** section of each page, or the [screenshot gallery](../screenshots/README.md) |
| Technical interviewer | The **Why** and **Key concepts** blocks, [design decisions](../design-decisions.md) and [real troubleshooting incidents](../troubleshooting.md) |
| Admin rebuilding the lab | [Phase 0](#phase-0-preparation) below, then the pages in order |

## How each page is organized

| Block | Content |
|---|---|
| **Goal** | The outcome of the phase in one or two sentences |
| **What you build** | Table of the objects created, with their real names and values |
| **Steps** | Where to click, which values to enter |
| **Why** | Short security or design reasoning behind each choice |
| **Verify** | PowerShell commands or console checks that prove the step worked |
| **Evidence** | Redacted screenshots with captions |
| **Key concepts** | Short definitions of the concepts used on the page |

Each page starts with a breadcrumb and ends with links to the previous and next phase.

**Status legend:** ✅ Done · 🔄 In progress · ⏳ Planned · ✂️ Descoped (deliberately cut to keep the lab focused)

## Phases

```mermaid
flowchart LR
  P0["0 Preparation ✅"] --> P1["1 Active Directory ✅"] --> P2["2 Azure monitoring ✅"] --> P3["3 Hybrid identity ✅"]
  P3 --> P4["4 Zero Trust access ✅"] --> P5["5 Intune ✅"] --> P6["6 CL01 hybrid join 🔄"] --> P8["8 Enforcement and demo ⏳"]
  P6 -. descoped .-> P7["7 Cloud-only CL02 ✂️"]
  classDef cut stroke-dasharray: 5 5
  class P7 cut
```

| Phase | Page | Status | What it covers |
|---|---|---|---|
| 0 | [Preparation](#phase-0-preparation) | ✅ Done | ISOs, tenant, trial licenses, VMs |
| 1 | [01 Active Directory](01-active-directory.md) | ✅ Done | AD DS + DNS, tiered OUs and admin accounts, AGDLP, FGPP, Protected Users, 2 GPOs |
| 2 | [02 Azure monitoring](02-azure-monitoring.md) | ✅ Done | Log Analytics, Azure Policy, lock, budget, Entra logs, Sev 0 break-glass alert |
| 3 | [03 Hybrid identity](03-hybrid-identity.md) | ✅ Done | UPN suffix, Entra Connect Sync (password hash sync, writeback, OU filtering), hybrid join SCP |
| 4 | [04 Zero Trust access](04-zero-trust-access.md) | ✅ Done (policies in Report-only) | Break-glass accounts, authentication methods, 9 Conditional Access policies, What If, PIM, Secure Score baseline |
| 5 | [05 Intune](05-intune.md) | ✅ Done (some items ✂️) | Tenant settings, assignment filter, compliance policy, update rings, BitLocker, LAPS, ASR |
| 6 | [06 CL01 hybrid join and Intune](06-cl01-hybrid-join-and-intune.md) | 🔄 In progress | Domain join, hybrid join, Intune enrollment, compliance (8 of 9 settings compliant) |
| 7 | No page | ✂️ Descoped | Cloud-only Windows 11 device (CL02, Entra joined) |
| 8 | [08 Validation and demo](08-validation-and-demo.md) | ⏳ Planned | Conditional Access from Report-only to On, blocked vs allowed demo, final evidence |

The original plan estimated 5 h to 5 h 30 of hands-on work; the real build, troubleshooting included, ran from November to December 2026.

### Phase 7 (cloud-only CL02) ✂️ descoped

The plan was a second Windows 11 VM, Microsoft Entra joined only (no Active Directory), provisioned with Windows Autopilot device preparation. It was cut on purpose to keep the lab focused on the hybrid path: CL01 already covers device identity, Intune enrollment and the device-based Conditional Access policy (CA007 accepts a compliant **or** hybrid-joined device). The planned steps remain in the [French original](../fr/guide-etape-par-etape.md) for reference. Nothing in this repository claims phase 7 as done.

## Phase 0: Preparation

**Status:** ✅ Done

### Lab hardware

| Item | Value |
|---|---|
| Host | Windows 11, Intel i9, 32 GB RAM |
| Hypervisor | VMware Workstation Pro 17 |
| Network | VMware NAT (VMnet8), `192.168.214.0/24`, gateway `192.168.214.2` |

### ISOs (en-US)

- **Windows Server 2022** (evaluation, from the Microsoft Evaluation Center) for DC01.
- **Windows 11** for CL01. The client runs **Windows 11 Pro 26H2 (build 26300)**.

Why en-US: menus match this guide and Microsoft documentation word for word.

### Tenant and trial licenses

| Item | Value |
|---|---|
| Tenant | `<tenant>.onmicrosoft.com`, display name "Zero Trust Lab" |
| Licenses | Microsoft 365 Business Premium trial (25 seats) + Microsoft Entra ID P2 trial; trials extended for the build |
| Azure | Subscription used for Log Analytics and Azure Monitor ([phase 2](02-azure-monitoring.md)) |

Steps:
- Start the Microsoft 365 Business Premium trial in a private browser window and note the tenant name.
- Turn off recurring billing: Microsoft 365 admin center → **Billing → Your products** → Business Premium → **Recurring billing: Off**.
- Register Microsoft Authenticator on the admin account (admin portals require MFA).
- Add the Entra ID P2 trial: it unlocks **PIM** (just-in-time admin) and **Identity Protection** risk-based policies (CA008, CA009).

### Virtual machines

| VM | OS | vCPU | RAM | Disk | Firmware / security | Role |
|---|---|---|---|---|---|---|
| DC01 | Windows Server 2022 (Desktop Experience) | 2 | 4 GB | 60 GB | UEFI | AD DS, DNS, Microsoft Entra Connect Sync, static IP `192.168.214.10` |
| CL01 | Windows 11 Pro 26H2 (build 26300) | 4 | 4 GB | 65 GB | UEFI + Secure Boot + vTPM | Domain joined → hybrid joined → Intune managed; DNS points to DC01 |

DC01 sizing follows the original guide; CL01 values are as built.

VMware notes:
- **File → New Virtual Machine → Custom → "I will install the operating system later"**.
- CL01: encryption **"Only the files needed to support a TPM"** adds the vTPM that Windows 11 requires.
- Do not tick *Virtualize Intel VT-x/EPT* when virtualization-based security is active on the host: the VM will not start.
- If Windows setup hangs on a black screen, disable *Accelerate 3D graphics* (a real incident, see [troubleshooting](../troubleshooting.md#1-cl01-setup-stuck-on-a-black-screen)).
- Install VMware Tools, then take a snapshot of each VM. Snapshots were taken at every milestone.

## Naming conventions

| Prefix | Object | Examples from the lab |
|---|---|---|
| `GG-` | Global security group in AD (synced ones target cloud policies) | `GG-ZT-AllStaff`, `GG-ZT-Intune-Pilot`, `GG-T0-Admins`, `GG-T2-Helpdesk` |
| `DL-` | Domain local group that receives resource permissions (AGDLP) | `DL-ZT-FS-Finances-RW` |
| `SG-` | Cloud-only Microsoft Entra security group | `SG-CA-Exclusion-EmergencyAccess` (role-assignable) |
| `CA0xx-` | Conditional Access policy: number, scope, apps, platform, control | `CA001-Global-AllApps-AnyPlatform-BlockLegacyAuthentication` |
| `CP-` | Intune compliance policy | `CP-Win11-Baseline` |
| `ES-` | Intune endpoint security profile | `ES-BitLocker-Win11`, `ES-LAPS-Win11`, `ES-ASR-Win11` |
| `WUfB-` | Windows Update for Business ring | `WUfB-Ring0-Pilot`, `WUfB-Ring1-Broad` |
| `FLT-` | Intune assignment filter | `FLT-Windows11-Corporate` |
| `GPO-` / `FGPP-` | Group Policy object / fine-grained password policy | `GPO-Workstations-Hardening`, `FGPP-Tier0-Admins` |
| `NL-` | Conditional Access named location | `NL-Allowed-Countries` |
| `t0-` / `t2-` | Tiered on-premises admin account (never synced) | `t0-alavoie`, `t2-ogagne` |
| `adm.` / `bg-admin-` | Cloud-only admin account / break-glass account | `adm.cloudops`, `bg-admin-01`, `bg-admin-02` |
| `rg-` `law-` `ag-` `alert-` `ds-` | Azure resource group, Log Analytics workspace, action group, alert rule, diagnostic setting | `rg-zt-lab-monitoring`, `law-zt-lab`, `ag-zt-breakglass`, `alert-breakglass-signin`, `ds-intune-to-law` |

`ZT` marks objects that belong to the Zero Trust lab scope; `T0` / `T2` mark the admin tier.

## Data and privacy

All users are fictitious. The tenant domain appears as `<tenant>.onmicrosoft.com`. Tenant, subscription, device and object IDs, passwords and recovery keys are never published; screenshots are redacted.

## Related documents

| Document | Content |
|---|---|
| [Evidence gallery](../screenshots/README.md) | The 16 redacted screenshots, by phase |
| [Design decisions](../design-decisions.md) | Why each architecture choice was made |
| [Troubleshooting](../troubleshooting.md) | Real incidents: symptom, diagnosis, root cause, fix, lesson |
| [Skills matrix](../skills-matrix.md) | Skills mapped to evidence and certifications |
| [Architecture diagram](../architecture/architecture-diagram.png) | **Target** end state; see the phase table above for the current status |
| [Automation (bonus)](../../automation/README.md) | Scripted version that passes offline CI (PSScriptAnalyzer, Pester, ARM validation); not run end to end on a tenant |
| [French original](../fr/guide-etape-par-etape.md) | The step-by-step guide as first written, in French |

---

← [Home](../../README.md) · Next: [Phase 1: Active Directory →](01-active-directory.md)
