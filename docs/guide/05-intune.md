[Home](../../README.md) › [Build guide](README.md) › Phase 5: Intune

# Phase 5: Microsoft Intune configuration

**Status:** ✅ Done, with some items ✂️ descoped (see [5.6](#56-descoped-items)) · **Built in:** Microsoft Intune admin center + Microsoft Entra admin center, by hand · **Evidence:** screenshot 14

> Results on the first managed device (CL01) are in [phase 6](06-cl01-hybrid-join-and-intune.md).

## Goal

Define what a healthy Windows 11 device is, **measure** it (compliance) and **harden** it (encryption, unique local admin passwords, attack surface reduction) **before** the first device enrolls. The compliance result is the device signal that Conditional Access policy CA007 consumes ([phase 4](04-zero-trust-access.md)).

## What you build

| Component | Name | Assigned to | Status |
|---|---|---|---|
| Automatic MDM enrollment | MDM user scope = **All** | All users | ✅ |
| Entra device settings | Join = All · MFA to join = No (CA006 does it) · Entra LAPS = Yes | Tenant | ✅ |
| Default compliance state | No policy assigned = **Not compliant** | Tenant | ✅ |
| Intune logs to Log Analytics | `ds-intune-to-law` → `law-zt-lab` | Tenant | ✅ |
| Assignment filter | `FLT-Windows11-Corporate` | Used by the endpoint security profiles | ✅ |
| Compliance policy | `CP-Win11-Baseline` | `GG-ZT-AllStaff` | ✅ |
| Update ring, pilot | `WUfB-Ring0-Pilot` | `GG-ZT-Intune-Pilot` | ✅ |
| Update ring, broad | `WUfB-Ring1-Broad` | `GG-ZT-AllStaff`, pilot excluded | ✅ |
| Disk encryption | `ES-BitLocker-Win11` | All devices + filter | ✅ created · 🔄 CL01 re-encryption in progress |
| Local admin passwords | `ES-LAPS-Win11` | All devices + filter | ✅ created · 🔄 escrow proof pending |
| Attack surface reduction | `ES-ASR-Win11` | All devices + filter | ✅ created during validation (2026-12-22) |
| Antivirus / firewall profiles, settings catalog hardening, Group Policy analytics, apps | None | None | ✂️ Descoped |

## Steps

Everything below was done by hand. The scripted bonus [`20-New-IntuneFoundation.ps1`](../../automation/scripts/03-Intune/20-New-IntuneFoundation.ps1) covers the filter, the compliance policy and the update rings. It is validated offline by CI and **not run end to end on a tenant**.

### 5.1 Tenant foundations

1. Intune → **Devices → Enrollment → Windows → Automatic Enrollment** → **MDM user scope = All**.
2. Entra → **Devices → Device settings**:
   - *Users may join devices to Microsoft Entra* = **All**;
   - *Require Multifactor Authentication to register or join devices* = **No**, because Conditional Access policy CA006 handles it;
   - *Enable Microsoft Entra Local Administrator Password Solution (LAPS)* = **Yes**.
3. Intune → **Devices → Compliance → Compliance settings** → *Mark devices with no compliance policy assigned as* = **Not compliant**.
4. Intune → **Tenant administration → Diagnostic settings → Add** → `ds-intune-to-law` → AuditLogs, OperationalLogs, DeviceComplianceOrg, Devices → workspace `law-zt-lab`.

> **Why?** When a Conditional Access policy uses the *Register or join devices* action (CA006), the device setting must be **No**: the policy is the flexible, logged version. The default compliance state is *Compliant*, so a device that no policy targets would pass CA007; *Not compliant* closes that gap. The diagnostic setting puts Intune audit and compliance data next to the sign-in logs, in the same KQL workspace.

### 5.2 Assignment filter

**Tenant administration → Filters → Create** → platform *Windows 10 and later* → `FLT-Windows11-Corporate`:

```text
(device.operatingSystemVersion -ge 10.0.22000.0) and (device.deviceOwnership -eq "Corporate")
```

> **Why a filter, not a dynamic group?** A filter is evaluated when the device checks in, with no wait for dynamic group membership to be calculated. `10.0.22000` is the first Windows 11 build, and `Corporate` keeps personal devices out. `operatingSystemVersion` replaces the deprecated `osVersion` property.

### 5.3 Compliance policy `CP-Win11-Baseline`

**Devices → Compliance → Create policy → Windows 10 and later** ([screenshot 14](#evidence)):

| Section | Setting | Value | Why |
|---|---|---|---|
| Device Properties | Minimum OS version | **10.0.26100.0** | Windows 11 24H2. 23H2 is out of support. |
| System Security | Require encryption of data storage on device | Required | Data at rest is protected if the device is lost. |
| System Security | Firewall | Required | Basic network protection. |
| System Security | Trusted Platform Module (TPM) | Required | Hardware root of trust for BitLocker and for the hybrid join device key. |
| System Security | Antivirus / Antispyware | Required | An active antimalware product must be reported. |
| System Security | Microsoft Defender Antimalware | Required | The Defender antimalware service must be on, and users cannot turn it off. |
| System Security | Defender security intelligence up to date | Required | Stale signatures make the device noncompliant. |
| System Security | Real-time protection | Required | Scan on access, not only on schedule. |
| Device Health | BitLocker, Secure Boot, Code integrity (attestation) | **Not configured** | Unreliable on VMs (see below). |
| Actions for noncompliance | Mark device noncompliant | **Immediately** | No grace period (see below). |
| Assignments | Include | `GG-ZT-AllStaff` | The synced all-staff group. |

> **Why is Device Health Attestation not configured?** Attestation is measured at boot by the TPM and checked by a Microsoft service. Inside a VMware VM it is not reliable, so a device would fail compliance for reasons unrelated to its real security. It was set at first and removed during the [evidence review](04-zero-trust-access.md#evidence-review-6-misconfigurations-found-and-fixed) (item 6). Encryption is still required through *System Security → Require encryption*. On physical hardware, enable attestation.
>
> **Why no grace period?** During a grace period, a noncompliant device keeps access to resources protected by a "require compliant device" policy. *Immediately* keeps the signal that Conditional Access reads honest from the first evaluation. In production, a short grace period plus an email notification avoids surprise lockouts during the rollout.

### 5.4 Windows Update for Business rings

**Devices → Windows updates → Update rings → Create**:

| Ring | Quality deferral | Feature deferral | Deadline quality / feature | Grace period | Assigned to |
|---|---|---|---|---|---|
| `WUfB-Ring0-Pilot` | 0 days | 0 days | 2 / 7 days | 1 day | `GG-ZT-Intune-Pilot` |
| `WUfB-Ring1-Broad` | 7 days | 30 days | 3 / 7 days | 2 days | `GG-ZT-AllStaff`, **excluding** `GG-ZT-Intune-Pilot` |

> **Why?** The pilot gets updates first. If nothing breaks, everyone else follows a week later for quality updates and a month later for feature updates. Deadlines force the install and restart; the grace period gives the user a short window to save work.

### 5.5 Endpoint security profiles

Every profile is assigned to **All devices** with the filter **`FLT-Windows11-Corporate` (Include)**.

#### `ES-BitLocker-Win11` (Endpoint security → Disk encryption → BitLocker)

| Setting | Value | Why |
|---|---|---|
| Require device encryption | Enabled | Every corporate Windows 11 device is encrypted. |
| Allow warning for other disk encryption | **Disabled** | Silent: no prompt about third-party encryption. |
| Allow standard user encryption | Enabled | Silent encryption works even when the signed-in user is not a local admin. |
| Encryption method (OS drive) | **XTS-AES 256** | Stronger than the Windows default, XTS-AES 128. |
| Startup authentication | **TPM only**, no startup PIN | No pre-boot prompt for the user. A PIN is the stronger option for high-risk laptops. |
| Recovery information | Stored in **Microsoft Entra ID before** encryption starts | No disk is ever encrypted without an escrowed recovery key. |
| Recovery password rotation | Enabled | A recovery password shown once (for example by the help desk) is replaced. |

> 🔄 **Real issue on CL01.** Windows 11 *automatic device encryption* had already encrypted the disk with **XTS-AES 128** during setup, before Intune policy arrived. BitLocker cannot change the cipher of an encrypted volume, so compliance showed *Encryption: Error*. Fix in progress: `manage-bde -off C:`, then Intune re-encrypts silently with XTS-AES 256 and escrows the key. Production lesson: Autopilot + Enrollment Status Page, so policies land before the desktop. Full story in [troubleshooting](../troubleshooting.md#7-compliance-error-on-encryption-wrong-bitlocker-cipher).

#### `ES-LAPS-Win11` (Endpoint security → Account protection → Windows LAPS)

| Setting | Value | Why |
|---|---|---|
| Backup directory | **Microsoft Entra ID** | The password is readable in the portal by authorized admins and can be rotated remotely. |
| Password age | **7 days** | A leaked password is short-lived. |
| Password length | **16 characters** | Long enough to resist guessing. |
| Post-authentication actions | **Reset password + log off** | A password used once by the help desk is rotated right after use. |

> **Why LAPS?** Without it, the local admin password is often the same on every PC. An attacker who steals its hash on one device can reuse it everywhere (**pass-the-hash**, MITRE ATT&CK T1550.002, and **lateral movement**). With LAPS, each device has its own password that rotates. Prerequisite: Entra LAPS enabled in the device settings (step 5.1).

#### `ES-ASR-Win11` (Endpoint security → Attack surface reduction → ASR rules)

This profile was **missing** and was created on 2026-12-22, when the configuration was checked against the design.

| ASR rule | Mode | What it stops |
|---|---|---|
| Block abuse of exploited vulnerable signed drivers | **Block** | "Bring your own vulnerable driver" attacks that reach the kernel to disable security tools |
| Block credential stealing from the Windows local security authority subsystem (LSASS) | **Block** | Credential dumping from memory (Mimikatz-style) |
| Block persistence through WMI event subscription | **Block** | Fileless persistence that survives reboots |
| Block all Office applications from creating child processes | **Block** | Macro malware that launches PowerShell or cmd |
| Block execution of potentially obfuscated scripts | **Block** | Obfuscated script droppers |
| Block executable content from email client and webmail | **Block** | Malicious attachments |
| Block untrusted and unsigned processes that run from USB | **Block** | Malware on removable media |
| Block process creations originating from PSExec and WMI commands | **Audit** | Remote execution used for lateral movement |

> **Why is PSExec/WMI in Audit?** That rule also blocks legitimate WMI-based management tools, such as the Configuration Manager client. Audit first, read the events, then decide. That keeps the lab ready for a co-management scenario.

### 5.6 Descoped items

> [!IMPORTANT]
> **✂️ Descoped: deliberately not done, to keep the lab focused**
>
> | Item | From the original plan | What covers the need for now |
> |---|---|---|
> | Antivirus profile (`ES-Defender-AV`) | Cloud protection, PUA blocking, network protection | Defender on by default; the compliance policy requires antivirus, real-time protection and up-to-date signatures |
> | Firewall profile (`ES-Firewall-Win11`) | All profiles on, inbound blocked | The compliance policy requires the firewall |
> | Settings catalog hardening (`CFG-Win11-Hardening`) | LLMNR off, script block logging, *MDM wins over GP* | The same hardening reaches CL01 through `GPO-Workstations-Hardening` ([phase 1](01-active-directory.md)) |
> | Group Policy analytics | Import the GPO backups and read the MDM support percentage | None |
> | App deployment | Microsoft 365 Apps, Company Portal | None |
>
> None of these is claimed as done anywhere in this repository.

## Why

- **Measure, then enforce.** Compliance gives each device a pass/fail state that Conditional Access can use. Configuration and endpoint security profiles make the device pass.
- **Signals must be honest.** No policy = not compliant, no grace period, and no attestation check that a VM cannot pass. Conditional Access is only as good as the compliance signal it reads.
- **Defense in depth on the endpoint.** BitLocker protects data at rest, LAPS stops credential reuse between devices, ASR blocks common attack techniques, and update rings keep the OS patched.
- **Safe rollout.** Pilot ring first, risky ASR rule in Audit first, and filters so that only corporate Windows 11 devices are targeted.

More context: [design decisions](../design-decisions.md).

## Verify

| Check | Where | Result |
|---|---|---|
| Compliance policy settings | Intune → Devices → Compliance → `CP-Win11-Baseline` → Properties | ✅ Screenshot 14 |
| CL01 enrolled and evaluated | Intune → Devices → Windows → CL01 | ✅ Managed by Intune, ownership Corporate, **8 of 9** compliance settings compliant ([phase 6](06-cl01-hybrid-join-and-intune.md)) |
| Encryption setting (the 9th) | `manage-bde -status C:` on CL01 | 🔄 Target: XTS-AES 256, protection On, key escrowed |
| CL01 **Compliant** | Intune device compliance | 🔄 Screenshot planned once re-encryption finishes |
| BitLocker key and LAPS password escrowed | Entra → Devices → CL01 → *BitLocker keys* / *Local administrator password recovery* | 🔄 Proof pending (values will be blurred) |
| ASR rules applied on the device | Defender ASR events on CL01 | ⏳ Not yet captured |
| Compliance data in Log Analytics | [`09-intune-compliance.kql`](../../automation/infra/kql/09-intune-compliance.kql) | ⏳ Not yet captured |

## Evidence

![Intune compliance policy CP-Win11-Baseline: minimum OS 10.0.26100.0, encryption, firewall, TPM, antivirus, antispyware, Defender antimalware, up-to-date security intelligence and real-time protection required, device marked noncompliant immediately](../screenshots/14-intune-compliance-policy.png)

Device-side evidence (hybrid join, enrollment) is in [phase 6](06-cl01-hybrid-join-and-intune.md). Planned captures are listed in the [evidence gallery](../screenshots/README.md).

## Key concepts

- **Compliance policy vs configuration.** A compliance policy *measures* and reports a state. Endpoint security and configuration profiles *change* settings. Both are needed.
- **The device signal chain.** Intune evaluates the device → writes *compliant* on the Entra device object → Conditional Access (CA007) reads it at sign-in.
- **Hybrid join is not enrollment.** Hybrid join gives the device an identity in Entra ID. Intune enrollment makes it managed. CL01 needed both ([phase 6](06-cl01-hybrid-join-and-intune.md)).
- **Assignment filters.** Assign to *All devices* and narrow with a filter: fast, and no dynamic group latency.
- **Silent BitLocker.** Needs a TPM, *Allow standard user encryption*, no third-party encryption warning, and key escrow before encryption.
- **Windows LAPS.** Built into Windows, with backup to Entra ID or to AD. It replaces the legacy Microsoft LAPS agent.
- **ASR modes.** Off, Audit, Warn, Block. Start risky rules in Audit and read the events before you block.
- **Update rings.** Deferral = how long to wait. Deadline = when the install is forced. Grace period = the extra time before a forced restart.

---

[← Phase 4: Zero Trust access](04-zero-trust-access.md) · [Build guide index](README.md) · [Phase 6: CL01 hybrid join and Intune →](06-cl01-hybrid-join-and-intune.md)
