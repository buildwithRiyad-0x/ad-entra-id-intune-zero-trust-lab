# Skills matrix

[← Back to README](../README.md) · [Evidence gallery](screenshots/README.md) · [Build guide](guide/README.md) · [Troubleshooting](troubleshooting.md)

This page is for recruiters and hiring managers. Each row shows a skill, what I did in the lab, where to see the proof, and the real status.

- **How it was built:** by hand in the Microsoft Entra admin center, Intune admin center, Azure portal, ADUC, GPMC and Entra Connect (November - December 2026). The [`automation/`](../automation/README.md) folder is a bonus scripted version. It passes offline CI but has **not** been run end to end on a tenant, so rows that exist only as code are marked **Scripted only**.
- **Conditional Access is in Report-only mode:** the policies are evaluated and logged but not enforced yet. Enforcement and the blocked-device demo are phase 8 (planned). The phase-by-phase [status table](../README.md#status) is on the home page.
- **At a glance:** 16 redacted screenshots, 9 Conditional Access policies, 8 documented troubleshooting incidents, and 6 misconfigurations I found and fixed during the evidence review.

**Status legend:** ✅ Done · 🔄 In progress · ⏳ Planned · ✂️ Descoped (deliberately cut to keep the lab focused) · **Scripted only** (code in `automation/`, not run on a tenant). *✅ Report-only* means the policy is built and evaluated but not enforced.

**On this page:** [1. Roles](#1-roles-this-lab-prepares-for) · [2. Skills matrix](#2-skills-matrix) · [3. Certification alignment](#3-certification-alignment) · [4. Keywords](#4-keywords)

---

## 1. Roles this lab prepares for

| Role | Most relevant work in this lab | Look at first |
|---|---|---|
| **Identity and Access Administrator** (Entra ID, hybrid AD) | Entra Connect Sync (password hash sync, password writeback, OU filtering), 9 Conditional Access policies tested with What If, passkeys with SMS turned off, PIM with approval, break-glass accounts, risk-based policies, tiered AD administration | [Screenshot 03](screenshots/03-entra-connect-sync-health.png), [06](screenshots/06-conditional-access-policies.png), [07](screenshots/07-what-if-break-glass-excluded.png), [08](screenshots/08-pim-global-admin-settings.png) |
| **Endpoint / Intune Administrator** | Hybrid join of a Windows 11 client, Intune enrollment by GPO, compliance policy, assignment filter, update rings, BitLocker, Windows LAPS and ASR profiles, enrollment troubleshooting | [Screenshot 14](screenshots/14-intune-compliance-policy.png), [15](screenshots/15-cl01-hybrid-join-dsregcmd.png), [Intune guide](guide/05-intune.md), [Troubleshooting](troubleshooting.md) |
| **Microsoft 365 Administrator** | Microsoft 365 Business Premium tenant, license assignment (and a license-related enrollment failure), authentication methods, security defaults replaced by Conditional Access, Identity Secure Score baseline | [Screenshot 04](screenshots/04-synced-users.png), [05](screenshots/05-authentication-methods.png), [13](screenshots/13-identity-secure-score-baseline.png) |
| **Junior Cloud / Azure Administrator** | Resource group and tags, Log Analytics workspace with a daily cap, Azure Policy (allowed locations), resource lock, budget, diagnostic settings, log alert with an action group, ARM template (scripted only) | [Screenshot 11](screenshots/11-kql-break-glass-signins.png), [12](screenshots/12-break-glass-alert-fired.png), [Azure monitoring guide](guide/02-azure-monitoring.md) |
| **SOC / IAM-adjacent roles** | KQL on sign-in logs, reading sign-in result codes (50126, 50055), a Severity 0 alert that fired and was triaged and closed, detection queries (scripted only), MITRE ATT&CK references | [Screenshot 11](screenshots/11-kql-break-glass-signins.png), [12](screenshots/12-break-glass-alert-fired.png), [KQL queries](../automation/infra/kql) |

---

## 2. Skills matrix

Jump to: [2.1 Active Directory, GPO, DNS](#21-on-premises-identity-active-directory-group-policy-dns) · [2.2 Hybrid identity](#22-hybrid-identity) · [2.3 Zero Trust access](#23-zero-trust-access-conditional-access-mfa-pim-emergency-access) · [2.4 Monitoring and detection](#24-monitoring-and-detection-log-analytics-kql-azure-monitor) · [2.5 Azure governance](#25-azure-governance) · [2.6 Intune](#26-endpoint-management-microsoft-intune) · [2.7 Troubleshooting](#27-troubleshooting) · [2.8 PowerShell, automation, documentation](#28-powershell-automation-and-documentation)

### 2.1 On-premises identity: Active Directory, Group Policy, DNS

| Area | Skill | What I did | Evidence | Status |
|---|---|---|---|---|
| AD DS | Forest and domain controller deployment | Promoted DC01 (Windows Server 2022, static IP 192.168.214.10) as the domain controller of `corp.zerotrust.internal` (NetBIOS `CORP`). `.internal` is the ICANN-reserved private top-level domain. | [Guide: Active Directory](guide/01-active-directory.md) | ✅ |
| AD DS | OU design and tiered administration | OU tree: `Admin` (`Tier0`, `Tier1`, `Tier2`, each with Accounts and Groups), `Groups`, `Staff` (4 departments), `Servers`, `Workstations\Windows11`, `Disabled`. Tier 0 = AD, DCs, Entra Connect; Tier 1 = servers; Tier 2 = workstations and help desk. Separate admin accounts per tier (`t0-alavoie`, `t2-ogagne`), never synchronized to the cloud. | [Screenshot 01](screenshots/01-ad-tiered-ou-structure.png) | ✅ |
| AD DS | Group strategy (AGDLP) | Accounts go into global groups, global groups into domain local groups, domain local groups get the permissions: `DL-ZT-FS-Finances-RW` contains `GG-ZT-AllStaff`. | [Guide: Active Directory](guide/01-active-directory.md) | ✅ |
| AD DS | Least-privilege delegation | Delegated "reset user passwords and force password change at next logon" on the `Staff` OU to the help desk group, without domain admin rights. | [Guide: Active Directory](guide/01-active-directory.md) | ✅ |
| AD DS | AD hardening | Fine-grained password policy `FGPP-Tier0-Admins` (precedence 10, 20 characters minimum, lockout after 5 attempts); Tier 0 admin account in *Protected Users*; AD Recycle Bin enabled. | [Guide: Active Directory](guide/01-active-directory.md) | ✅ |
| Group Policy | GPO design and linking | Two GPOs linked to the `Workstations` OU, link order 1 and 2, both enabled. | [Screenshot 02](screenshots/02-gpo-linked-to-workstations.png) | ✅ |
| Group Policy | MDM auto-enrollment by GPO | `GPO-Workstations-MDM-AutoEnrollment`: *Enable automatic MDM enrollment using default Microsoft Entra credentials* = Enabled, credential type *User Credential*. This GPO enrolled CL01 in Intune. | [Screenshot 02](screenshots/02-gpo-linked-to-workstations.png), [Guide: CL01](guide/06-cl01-hybrid-join-and-intune.md) | ✅ |
| Group Policy | Workstation hardening | `GPO-Workstations-Hardening`: LLMNR turned off (defeats Responder poisoning, MITRE ATT&CK T1557.001) and PowerShell Script Block Logging (event 4104). | [Screenshot 02](screenshots/02-gpo-linked-to-workstations.png) | ✅ |
| Group Policy | GPO to MDM migration | Group Policy analytics (import GPO reports into Intune to measure MDM support). | — | ✂️ |
| DNS | Domain name resolution | DNS installed with AD DS on DC01. CL01 DNS pointed to DC01 (192.168.214.10) and resolution checked with `nslookup corp.zerotrust.internal` before the domain join. | [Guide: Active Directory](guide/01-active-directory.md), [Guide: CL01](guide/06-cl01-hybrid-join-and-intune.md) | ✅ |

### 2.2 Hybrid identity

| Area | Skill | What I did | Evidence | Status |
|---|---|---|---|---|
| Hybrid identity | Routable UPN suffix | Added `<tenant>.onmicrosoft.com` as a UPN suffix in AD and set it on synced users. The `.internal` suffix is not routable; without this change, Intune enrollment fails. | [Screenshot 04](screenshots/04-synced-users.png), [Guide: hybrid identity](guide/03-hybrid-identity.md) | ✅ |
| Entra Connect | Directory synchronization | Microsoft Entra Connect Sync on DC01 with **Password Hash Sync** and **password writeback**. | [Screenshot 03](screenshots/03-entra-connect-sync-health.png) | ✅ |
| Entra Connect | Sync scoping (OU filtering) | Admin tier OUs are not synchronized: the accounts that control AD never exist in the cloud. | [Screenshot 03](screenshots/03-entra-connect-sync-health.png), [Screenshot 04](screenshots/04-synced-users.png) | ✅ |
| Entra Connect | Sign-in method choice | Seamless SSO, pass-through authentication and federation disabled on purpose. Hybrid-joined devices get single sign-on through the Primary Refresh Token (PRT). | [Screenshot 03](screenshots/03-entra-connect-sync-health.png), [Design decisions](design-decisions.md) | ✅ |
| Entra ID | Synced vs cloud-only accounts | Synced users show *On-premises sync = Yes*. Break-glass accounts, `adm.cloudops` and the main admin are cloud-only (*No*). | [Screenshot 04](screenshots/04-synced-users.png) | ✅ |
| Hybrid join | Service connection point (SCP) | The Entra Connect *Configure device options* wizard could not sign in, so I created the SCP manually with PowerShell in the AD configuration partition, following Microsoft's documented manual procedure. | [Troubleshooting 3](troubleshooting.md#3-hybrid-join-fails-in-the-discover-phase-scp-missing), [Guide: hybrid identity](guide/03-hybrid-identity.md) | ✅ |
| Hybrid join | Microsoft Entra hybrid join of a Windows 11 client | CL01: `dsregcmd /status` shows AzureAdJoined, DomainJoined and TpmProtected = YES, DeviceAuthStatus = SUCCESS, AzureAdPrt = YES. Entra shows *Microsoft Entra hybrid joined*. | [Screenshot 15](screenshots/15-cl01-hybrid-join-dsregcmd.png), [Screenshot 16](screenshots/16-cl01-entra-hybrid-joined.png) | ✅ |
| Licensing | License assignment | Assigned Microsoft 365 Business Premium directly to the pilot user (Émilie Roy) to unblock Intune enrollment. Group-based licensing on the synced group `GG-ZT-AllStaff` was in the plan but not applied; in production I would license through the synced group. | [Troubleshooting 6](troubleshooting.md#6-intune-auto-enrollment-fails-silently-no-license) | ✅ direct assignment |
| SSPR | Self-service password reset | Password writeback is enabled in Entra Connect. SSPR itself is an open Identity Secure Score quick win, scheduled with the phase 8 quick wins. | [Screenshot 13](screenshots/13-identity-secure-score-baseline.png) | ⏳ |

### 2.3 Zero Trust access: Conditional Access, MFA, PIM, emergency access

| Area | Skill | What I did | Evidence | Status |
|---|---|---|---|---|
| Conditional Access | Policy design | 9 numbered policies (`CA001` to `CA009`): block legacy authentication, MFA for all users, phishing-resistant MFA for admins, admin session controls, block countries outside named location `NL-Allowed-Countries` (Canada), MFA to register or join devices, compliant or hybrid-joined Windows devices, and two risk-based policies. | [Screenshot 06](screenshots/06-conditional-access-policies.png) | ✅ Report-only |
| Conditional Access | Safe rollout | Security defaults disabled (they cannot run alongside Conditional Access). All 9 policies deployed in Report-only: evaluated and logged, nobody blocked. | [Screenshot 06](screenshots/06-conditional-access-policies.png) | ✅ |
| Conditional Access | Policy testing with What If | What If for a break-glass account: all 9 policies listed under *Policies that will not apply* (reason "Users and groups"; CA006 shows "Cloud apps" because it targets a user action). | [Screenshot 07](screenshots/07-what-if-break-glass-excluded.png) | ✅ |
| Conditional Access | Device-based access | `CA007-Global-AllApps-Windows-RequireCompliantOrHybridJoined`: Windows sign-ins need a compliant or hybrid-joined device. | [Screenshot 06](screenshots/06-conditional-access-policies.png) | ✅ Report-only |
| Conditional Access | Device registration control | `CA006-Global-RegisterOrJoinDevice-RequireMFA` on the user action *Register or join devices*, replacing the tenant-wide "require MFA to join devices" setting. | [Screenshot 06](screenshots/06-conditional-access-policies.png) | ✅ Report-only |
| Conditional Access | Enforcement and demo | Switch the main policies to On (break-glass still excluded); show an unmanaged PC blocked by CA007 ("You can't get there from here") and CL01 allowed; sign-in log *Conditional Access* tab as proof. | [Guide: validation and demo](guide/08-validation-and-demo.md) | ⏳ |
| MFA and passkeys | Authentication methods policy | Passkey (FIDO2), Microsoft Authenticator and Temporary Access Pass enabled for a target group; software OATH tokens and email OTP enabled; **SMS and voice call turned off**. | [Screenshot 05](screenshots/05-authentication-methods.png) | ✅ |
| MFA and passkeys | Phishing-resistant MFA for admins | `CA003-Admins-AllApps-AnyPlatform-RequirePhishingResistantMFA` for admin roles, plus `CA004-Admins-AllApps-AnyPlatform-SessionControls`. | [Screenshot 06](screenshots/06-conditional-access-policies.png) | ✅ Report-only |
| PIM | Just-in-time admin access | Global Administrator role settings: maximum activation 2 hours, MFA, justification and approval required, approver assigned. | [Screenshot 08](screenshots/08-pim-global-admin-settings.png) | ✅ |
| PIM | Eligible role assignments | `adm.cloudops` is *eligible* (not active) for Intune Administrator and Security Administrator. The break-glass accounts are the only permanent active Global Administrators. | [Screenshot 09](screenshots/09-pim-eligible-admin-roles.png) | ✅ |
| Break-glass | Emergency access accounts | 2 cloud-only accounts, `bg-admin-01` and `bg-admin-02`: permanent active Global Administrator, members of the role-assignable group `SG-CA-Exclusion-EmergencyAccess`, excluded from every Conditional Access policy. | [Screenshot 10](screenshots/10-pim-break-glass-permanent.png), [Screenshot 07](screenshots/07-what-if-break-glass-excluded.png) | ✅ |
| Break-glass | Monitoring of emergency accounts | Every sign-in attempt, failed ones included, raises a Severity 0 alert (see 2.4). KQL shows the attempts with `ConditionalAccessStatus = notApplied`, consistent with the exclusion. The exclusion itself is proved by What If ([screenshot 07](screenshots/07-what-if-break-glass-excluded.png)). | [Screenshot 11](screenshots/11-kql-break-glass-signins.png), [Screenshot 12](screenshots/12-break-glass-alert-fired.png) | ✅ |
| Identity Protection | Risk-based Conditional Access (Entra ID P2) | `CA008-HighUserRisk-SecurePasswordChange` (high user risk: MFA and secure password change) and `CA009-MediumHighSignInRisk-RequireMFA` (medium or high sign-in risk: MFA), both with sign-in frequency *Every time*. Risk logs are sent to Log Analytics. | [Screenshot 06](screenshots/06-conditional-access-policies.png) | ✅ Report-only |
| Identity posture | Identity Secure Score | Baseline of 57.20 % captured before enforcement. Open quick wins identified: block user consent to unverified apps, least-privileged roles, SSPR. | [Screenshot 13](screenshots/13-identity-secure-score-baseline.png) | ✅ baseline · ⏳ "after" score |
| Configuration review | Evidence review before enforcement | Reviewing the screenshots before publishing found 6 real misconfigurations, all fixed: CA009 had no target resources; CA006 targeted all resources instead of the user action; PIM approval had no approver; a Security Administrator eligibility was missing; 2 alerts were still untriaged; the compliance policy required health attestation, which is unreliable on VMs. | [Troubleshooting 8](troubleshooting.md#8-evidence-review-catches-6-misconfigurations-before-enforcement) | ✅ |

### 2.4 Monitoring and detection: Log Analytics, KQL, Azure Monitor

| Area | Skill | What I did | Evidence | Status |
|---|---|---|---|---|
| Log Analytics | Workspace and cost control | Workspace `law-zt-lab` in Canada Central with a 1 GB daily cap. | [Guide: Azure monitoring](guide/02-azure-monitoring.md) | ✅ |
| Log Analytics | Entra ID log collection | Entra diagnostic settings to `law-zt-lab`: AuditLogs, SignInLogs, non-interactive, service principal and managed identity sign-ins, risk logs. | [Guide: Azure monitoring](guide/02-azure-monitoring.md) | ✅ |
| Log Analytics | Intune log collection | Intune diagnostic setting `ds-intune-to-law`: AuditLogs, OperationalLogs, DeviceComplianceOrg, Devices. | [Guide: Intune](guide/05-intune.md) | ✅ |
| KQL | Sign-in investigation | Query on `SigninLogs` for the break-glass accounts. It hides the domain (`split` on the UPN) and projects the app, result code and Conditional Access status. Result: `bg-admin-02` attempts with 50126 (invalid username or password) and 50055 (password expired), Conditional Access `notApplied`. | [Screenshot 11](screenshots/11-kql-break-glass-signins.png) | ✅ |
| KQL | Detection query library | 9 queries: Conditional Access report-only impact, legacy authentication, password spray, break-glass sign-ins, privileged role changes, risky sign-ins, device code flow, sign-ins by device trust, Intune compliance. | [`automation/infra/kql`](../automation/infra/kql) | Scripted only |
| Azure Monitor | Scheduled log alert and action group | `alert-breakglass-signin`, Severity 0, action group `ag-zt-breakglass` (email). It fired on real break-glass sign-in attempts. | [Screenshot 12](screenshots/12-break-glass-alert-fired.png) | ✅ |
| Azure Monitor | Alert triage | Both fired alerts were triaged and closed with a comment. | [Screenshot 12](screenshots/12-break-glass-alert-fired.png) | ✅ |
| Azure Monitor | Change alert on Conditional Access | `alert-conditional-access-change` (Conditional Access policy created, modified or deleted). | [`azuredeploy.json`](../automation/infra/azuredeploy.json) | Scripted only |

### 2.5 Azure governance

| Area | Skill | What I did | Evidence | Status |
|---|---|---|---|---|
| Resource organization | Resource group and tags | `rg-zt-lab-monitoring` in Canada Central, tag `project = hybrid-zero-trust-lab`. | [Guide: Azure monitoring](guide/02-azure-monitoring.md) | ✅ |
| Azure Policy | Data residency | Built-in policy *Allowed locations* (Canada Central, Canada East) assigned on the resource group. | [Guide: Azure monitoring](guide/02-azure-monitoring.md) | ✅ |
| Resource locks | Protect security logs | Delete lock on the Log Analytics workspace, so security logs cannot be deleted by mistake. | [Guide: Azure monitoring](guide/02-azure-monitoring.md) | ✅ |
| Cost management | Budget and ingestion cap | Budget with alerts, plus the 1 GB daily ingestion cap on the workspace. | [Guide: Azure monitoring](guide/02-azure-monitoring.md) | ✅ |
| Azure RBAC | Least-privilege read access | *Log Analytics Reader* for a SOC group at resource group scope. | [`azuredeploy.json`](../automation/infra/azuredeploy.json) | Scripted only |
| Infrastructure as code | ARM template | One template for the workspace, policy, lock, action group, alerts, budget and RBAC; syntax validated in CI. The lab resources themselves were created in the portal. | [`azuredeploy.json`](../automation/infra/azuredeploy.json) | Scripted only |

### 2.6 Endpoint management: Microsoft Intune

| Area | Skill | What I did | Evidence | Status |
|---|---|---|---|---|
| Enrollment | Tenant enrollment settings | MDM user scope = All. Entra device settings: users may join devices = All, device-join MFA handled by CA006 instead of the tenant setting, Entra LAPS enabled. Devices with no compliance policy are marked *Not compliant*. | [Guide: Intune](guide/05-intune.md) | ✅ |
| Enrollment | Automatic enrollment of a hybrid-joined device | CL01 enrolled through the GPO: *Managed by = Intune*, *Ownership = Corporate*, primary user Émilie Roy. | [Guide: CL01](guide/06-cl01-hybrid-join-and-intune.md), [Troubleshooting 6](troubleshooting.md#6-intune-auto-enrollment-fails-silently-no-license) | ✅ |
| Compliance | Compliance policy | `CP-Win11-Baseline`: minimum OS 10.0.26100.0 (24H2), firewall, TPM, antivirus, antispyware, Microsoft Defender Antimalware, real-time protection, security intelligence up to date, encryption required; marked noncompliant immediately; Device Health Attestation not configured (unreliable on a VM). Assigned to `GG-ZT-AllStaff`. | [Screenshot 14](screenshots/14-intune-compliance-policy.png) | ✅ |
| Compliance | Device compliance state | CL01 meets 8 of 9 settings. The last one, encryption, is being fixed (BitLocker re-encryption). | [Troubleshooting 7](troubleshooting.md#7-compliance-error-on-encryption-wrong-bitlocker-cipher) | 🔄 |
| Targeting | Assignment filters | `FLT-Windows11-Corporate`: `(device.operatingSystemVersion -ge 10.0.22000.0) and (device.deviceOwnership -eq "Corporate")`, used on every endpoint security profile. | [Guide: Intune](guide/05-intune.md) | ✅ |
| Updates | Windows Update for Business rings | `WUfB-Ring0-Pilot` (deferral 0/0 days, deadlines 2 days quality / 7 days feature, grace 1 day, pilot group) and `WUfB-Ring1-Broad` (deferral 7/30, deadlines 3/7, grace 2, all staff except the pilot group). | [Guide: Intune](guide/05-intune.md) | ✅ |
| Endpoint security | BitLocker | `ES-BitLocker-Win11`: silent encryption, XTS-AES 256, TPM only, recovery information stored in Entra ID before encryption, recovery password rotation. On CL01: re-encryption with XTS-AES 256 and proof of the escrowed recovery key are in progress. | [Guide: Intune](guide/05-intune.md) | ✅ profile · 🔄 CL01 |
| Endpoint security | Windows LAPS | `ES-LAPS-Win11`: backup to Microsoft Entra ID, password age 7 days, 16 characters, reset password and log off after use. Proof of the escrowed password for CL01 is in progress. | [Guide: Intune](guide/05-intune.md) | ✅ profile · 🔄 proof |
| Endpoint security | Attack surface reduction | `ES-ASR-Win11`. Block: vulnerable signed drivers, LSASS credential stealing, WMI event subscription persistence, Office child processes, obfuscated scripts, executable content from email, untrusted USB processes. Audit: process creation from PSExec and WMI (it would break WMI-based tools such as ConfigMgr). | [Guide: Intune](guide/05-intune.md), [Design decisions](design-decisions.md) | ✅ |
| Endpoint security | Antivirus and firewall profiles | Separate endpoint security profiles. Antivirus, real-time protection and firewall are still required by the compliance policy. | — | ✂️ |
| Configuration | Settings catalog hardening profile | `CFG-Win11-Hardening` with *MDM wins over GP*. | — | ✂️ |
| Apps | App deployment | Microsoft 365 Apps and Company Portal. | — | ✂️ |
| Cloud-native devices | Entra join and Autopilot device preparation | Cloud-only Windows 11 device CL02 (phase 7). | [Guide index](guide/README.md) | ✂️ |

### 2.7 Troubleshooting

Each incident is written up as symptom, diagnosis, root cause, fix and lesson in [troubleshooting.md](troubleshooting.md).

| Area | Skill | What I did | Evidence | Status |
|---|---|---|---|---|
| Hybrid join | Discover phase failure | `dsregcmd` showed *AD Configuration Test: FAIL* and client error `0x801c001d` (SCP not readable). I created the SCP manually; the AD configuration, DRS discovery and DRS connectivity tests then passed. | [Troubleshooting 3](troubleshooting.md#3-hybrid-join-fails-in-the-discover-phase-scp-missing) | ✅ |
| Hybrid join | Join phase failure | Error `0x801c03f3` with `error_missing_device`: expected in a managed (PHS) domain until Entra Connect exports the computer object with its `userCertificate`. Checked the certificate, ran `Start-ADSyncSyncCycle -PolicyType Delta`, ran the `Automatic-Device-Join` task again. | [Troubleshooting 4](troubleshooting.md#4-hybrid-join-fails-in-the-join-phase-device-object-not-found) | ✅ |
| Hybrid join | Missing Primary Refresh Token | AzureAdPrt = NO because the user signed in before registration finished. Sign out and back in: YES. GPO enrollment needs the PRT because it uses the user's credentials. | [Screenshot 15](screenshots/15-cl01-hybrid-join-dsregcmd.png), [Troubleshooting 5](troubleshooting.md#5-no-primary-refresh-token-after-the-join) | ✅ |
| Intune | Silent enrollment failure | No event 75/76; the enrollment task's last result was `0x80180018` (MENROLL_E_USERLICENSE): the user had no Intune license. Assigned the license, ran the task again, device enrolled. Chain used: `gpresult /r /scope computer`, `schtasks /query`, event log, task last result. | [Troubleshooting 6](troubleshooting.md#6-intune-auto-enrollment-fails-silently-no-license) | ✅ |
| Intune | BitLocker compliance error | `manage-bde -status C:` showed XTS-AES 128 from Windows automatic device encryption, applied before the Intune policy arrived. The cipher of an encrypted volume cannot change, so the volume is decrypted and Intune re-encrypts it with XTS-AES 256. | [Troubleshooting 7](troubleshooting.md#7-compliance-error-on-encryption-wrong-bitlocker-cipher) | 🔄 |
| Virtualization | VM setup issues | CL01 setup stuck on a black screen: the VMware log showed `DXGI_ERROR_DEVICE_REMOVED` with 3D acceleration on; disabled it. `Rename-Computer` "Access denied": console not elevated (UAC filtered token). | [Troubleshooting 1](troubleshooting.md#1-cl01-setup-stuck-on-a-black-screen), [2](troubleshooting.md#2-rename-computer-returns-access-denied) | ✅ |

### 2.8 PowerShell, automation and documentation

| Area | Skill | What I did | Evidence | Status |
|---|---|---|---|---|
| PowerShell | AD and sync administration | `Get-ADRootDSE` and `New-ADObject` to create the SCP, `Rename-Computer -DomainCredential`, `Start-ADSyncSyncCycle -PolicyType Delta`. | [Troubleshooting](troubleshooting.md), [Guide: hybrid identity](guide/03-hybrid-identity.md) | ✅ |
| Command line | Windows client diagnostics | `dsregcmd /status`, `gpresult`, `schtasks`, `manage-bde`, `nslookup`, Windows event logs (`DeviceManagement-Enterprise-Diagnostics-Provider/Admin`). | [Screenshot 15](screenshots/15-cl01-hybrid-join-dsregcmd.png), [Troubleshooting](troubleshooting.md) | ✅ |
| Automation | PowerShell and Microsoft Graph | Scripted version of the lab: `ZTLab` PowerShell module, scripts per phase, Microsoft Graph calls through `Invoke-MgGraphRequest`, Conditional Access policies as parameterized JSON. | [`automation/`](../automation/README.md) | Scripted only |
| Automation | CI pipeline | GitHub Actions workflow: PSScriptAnalyzer, Pester offline tests, ARM template validation. | [`ci.yml`](../.github/workflows/ci.yml) | ✅ |
| Documentation | Build guide | Step-by-step guide per phase in English, plus the original French guide. | [Build guide](guide/README.md), [French guide](fr/guide-etape-par-etape.md) | ✅ |
| Documentation | Design decisions | Architecture decision records: context, decision, reason, rejected alternative. | [Design decisions](design-decisions.md) | ✅ |
| Documentation | Evidence | 16 redacted screenshots mapped to the lab phases. | [Evidence gallery](screenshots/README.md) | ✅ |
| Documentation | Bilingual writing | Landing page in English and French; build guide and design decisions in both languages. | [README](../README.md), [README (French)](../README.fr.md) | ✅ |

---

## 3. Certification alignment

This section maps the lab to the skill areas of Microsoft role-based exams. It shows what the lab practices; it is not a statement about certifications held. The detailed, row-by-row mapping for MD-102 and AZ-104 is in [certifications-md102-az104.md](certifications-md102-az104.md).

| Exam | Lab parts that map | Not covered in this lab |
|---|---|---|
| **SC-300** Microsoft Identity and Access Administrator | Hybrid identity (Entra Connect Sync, PHS, password writeback, OU filtering, hybrid join); authentication methods and passkeys; 9 Conditional Access policies tested with What If; Identity Protection risk policies; PIM role settings and eligible assignments; break-glass accounts; sign-in and audit logs in Log Analytics; Identity Secure Score | App registrations and workload identities, access reviews, entitlement management; SSPR is planned |
| **MD-102** Endpoint Administrator | Hybrid join and GPO auto-enrollment; enrollment settings; compliance policy; Conditional Access with device compliance; assignment filters; update rings; BitLocker, Windows LAPS and ASR profiles; Intune logs in Log Analytics | Descoped: app deployment, Entra join and Autopilot (CL02), antivirus and firewall profiles, Group Policy analytics. Not covered: Defender for Endpoint integration |
| **AZ-104** Azure Administrator | Users and groups, license assignment, resource group and tags, Azure Policy, resource lock, budget, Log Analytics workspace, diagnostic settings, KQL, log alert and action group. Scripted only: ARM template, Azure RBAC role assignment | Azure networking, Azure virtual machines, storage, backup (the lab VMs run on VMware) |
| **SC-200** basics (KQL) | KQL on `SigninLogs`, reading sign-in result codes, a Severity 0 alert triaged and closed with a comment, MITRE ATT&CK references. Scripted only: 9 detection queries | Microsoft Sentinel, Defender XDR incidents, large-scale threat hunting |

---

## 4. Keywords

Active Directory Domain Services (AD DS) · Group Policy (GPO) · DNS · Windows Server 2022 · Windows 11 · Microsoft Entra ID (Azure AD) · Microsoft Entra Connect Sync · Password Hash Synchronization (PHS) · Password writeback · Microsoft Entra hybrid join (Hybrid Azure AD join) · Conditional Access · Multifactor authentication (MFA) · Passkeys (FIDO2) · Privileged Identity Management (PIM) · Identity Protection · Zero Trust · Identity and Access Management (IAM) · Microsoft Intune · Endpoint management · Device compliance · BitLocker · Windows LAPS · Attack Surface Reduction (ASR) · Windows Update for Business · Microsoft 365 Business Premium · Azure Monitor · Log Analytics · KQL · Azure Policy · Azure RBAC · ARM templates · PowerShell · Microsoft Graph · Pester · GitHub Actions · VMware Workstation · Troubleshooting · Technical documentation · Bilingual French / English

---

[← Back to README](../README.md) · [Detailed MD-102 and AZ-104 mapping →](certifications-md102-az104.md)
