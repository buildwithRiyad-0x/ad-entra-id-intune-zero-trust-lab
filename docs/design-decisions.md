[← Back to README](../README.md) · [Version française (original)](fr/choix-techniques.md)

# Design decisions

These are the architecture decision records for the lab. Each one answers the questions of an architecture review: what was the **context**, what was **decided**, **why**, what **alternative** was considered, and what the decision **costs**.

- **DD-01 to DD-14** translate and update the original French design notes ([fr/choix-techniques.md](fr/choix-techniques.md)).
- **DD-15 to DD-25** were added during the build, based on what actually happened.
- Where the build differs from the original plan, this page records what was really done.

**Status:** ✅ Done · 🔄 In progress · ⏳ Planned · ✂️ Descoped (deliberately cut to keep the lab focused)

> **How the lab was built.** Everything was configured by hand in the portals and consoles (Entra admin center, Intune admin center, Azure portal, ADUC, GPMC, Entra Connect). The [`automation/`](../automation/README.md) folder is a bonus scripted version. It passes offline CI (PSScriptAnalyzer, Pester, ARM validation) but **has not been run end to end on a tenant**. Decisions that exist only in code say so.

---

## Summary

| ID | Decision | Why, in one line | Status |
|---|---|---|---|
| [DD-01](#dd-01-microsoft-entra-connect-sync-rather-than-cloud-sync) | Microsoft Entra Connect Sync rather than Cloud Sync | One tool for sync, password writeback and hybrid join options | ✅ |
| [DD-02](#dd-02-password-hash-sync-without-pta-ad-fs-or-seamless-sso) | Password Hash Sync, without PTA, AD FS or Seamless SSO | No on-premises dependency at sign-in; hybrid-joined devices get SSO from the PRT | ✅ |
| [DD-03](#dd-03-non-routable-internal-forest-routable-upn-suffix) | Non-routable `.internal` forest, routable UPN suffix | Reproduces the common legacy-forest case; Intune needs a routable UPN | ✅ |
| [DD-04](#dd-04-tiered-administration-admin-accounts-never-synchronized) | Tiered administration, admin accounts never synchronized | An AD compromise must not become a tenant compromise | ✅ |
| [DD-05](#dd-05-two-device-paths-hybrid-join-now-entra-join-for-new-devices) | Hybrid join for the existing fleet, Entra join for new devices | Shows the target state and the migration path | ✅ hybrid · ✂️ cloud-only |
| [DD-06](#dd-06-conditional-access-as-a-numbered-baseline-by-persona) | Conditional Access as a numbered baseline, by persona | Readable, testable policies, also kept as code | ✅ Report-only |
| [DD-07](#dd-07-assignment-filters-rather-than-dynamic-groups-for-devices) | Assignment filters rather than dynamic groups for devices | Evaluated at check-in, no group processing delay | ✅ |
| [DD-08](#dd-08-compliance-adapted-to-virtual-machines) | Compliance adapted to virtual machines | Health attestation is unreliable on VMs; encryption is still required | ✅ |
| [DD-09](#dd-09-windows-laps-backed-up-to-microsoft-entra-id) | Windows LAPS backed up to Microsoft Entra ID | A unique, rotating local admin password blocks lateral movement | ✅ policy · 🔄 proof |
| [DD-10](#dd-10-gpo-and-intune-side-by-side-without-overlap) | GPO and Intune side by side, without overlap | Migrate one setting at a time, without conflicts | ✅ GPO · ✂️ settings catalog |
| [DD-11](#dd-11-asr-rules-in-block-psexec-and-wmi-rule-in-audit) | ASR rules in Block, PSExec and WMI rule in Audit | Stop common attack techniques without breaking ConfigMgr | ✅ |
| [DD-12](#dd-12-monitoring-in-canada-governed-and-capped) | Monitoring in Canada, governed and capped | Data residency, protected logs, near-zero cost | ✅ |
| [DD-13](#dd-13-microsoft-graph-only-through-invoke-mggraphrequest) | Microsoft Graph only through `Invoke-MgGraphRequest` | One dependency, explicit API version, PowerShell 5.1 and 7 | ✅ code only |
| [DD-14](#dd-14-measure-before-and-after) | Measure before and after | Show a result, not a list of features | ✅ baseline · ⏳ after |
| [DD-15](#dd-15-report-only-what-if-and-evidence-review-before-enforcement) | Report-only, What If and evidence review before enforcement | Caught 6 real misconfigurations before anything was enforced | ✅ · ⏳ enforcement |
| [DD-16](#dd-16-break-glass-accounts-excluded-from-conditional-access-but-monitored) | Break-glass accounts excluded from CA, but monitored | A recovery path that cannot be used silently | ✅ |
| [DD-17](#dd-17-pim-eligible-only-admin-roles-approval-for-global-administrator) | PIM: eligible-only admin roles, approval for Global Administrator | No standing admin rights | ✅ |
| [DD-18](#dd-18-ou-filtering-synchronize-only-what-the-cloud-needs) | OU filtering: synchronize only what the cloud needs | Admin tiers stay on-premises; computers stay in scope for hybrid join | ✅ |
| [DD-19](#dd-19-strict-compliance-noncompliant-immediately-no-grace-period) | Strict compliance: noncompliant immediately, no grace period | The compliance state shows the real state at once | ✅ |
| [DD-20](#dd-20-bitlocker-silent-xts-aes-256-recovery-key-escrowed-first) | BitLocker: silent, XTS-AES 256, recovery key escrowed first | No user action, strongest cipher, no disk without a recovery key | ✅ policy · 🔄 CL01 |
| [DD-21](#dd-21-create-the-hybrid-join-scp-manually-when-the-wizard-fails) | Create the hybrid join SCP manually when the wizard fails | Microsoft's documented procedure, same result, unblocked hybrid join | ✅ |
| [DD-22](#dd-22-direct-license-assignment-as-a-lab-shortcut) | Direct license assignment as a lab shortcut | Smallest fix for enrollment error `0x80180018`; production uses group-based licensing | ✅ shortcut |
| [DD-23](#dd-23-authentication-methods-phishing-resistant-first-sms-and-voice-off) | Authentication methods: phishing-resistant first, SMS and voice off | Remove phishable methods | ✅ |
| [DD-24](#dd-24-mfa-for-device-registration-through-conditional-access) | MFA for device registration through Conditional Access | Exclusions, Report-only testing and logs, unlike the device setting | ✅ Report-only |
| [DD-25](#dd-25-windows-update-rings-pilot-first-then-broad) | Windows Update rings: pilot first, then broad | Catch regressions before they reach everyone | ✅ |

### Find a decision by topic

| Topic | Decisions |
|---|---|
| Hybrid identity | [DD-01](#dd-01-microsoft-entra-connect-sync-rather-than-cloud-sync) · [DD-02](#dd-02-password-hash-sync-without-pta-ad-fs-or-seamless-sso) · [DD-03](#dd-03-non-routable-internal-forest-routable-upn-suffix) · [DD-18](#dd-18-ou-filtering-synchronize-only-what-the-cloud-needs) · [DD-21](#dd-21-create-the-hybrid-join-scp-manually-when-the-wizard-fails) · [DD-22](#dd-22-direct-license-assignment-as-a-lab-shortcut) |
| Privileged access | [DD-04](#dd-04-tiered-administration-admin-accounts-never-synchronized) · [DD-16](#dd-16-break-glass-accounts-excluded-from-conditional-access-but-monitored) · [DD-17](#dd-17-pim-eligible-only-admin-roles-approval-for-global-administrator) |
| Conditional Access and authentication | [DD-06](#dd-06-conditional-access-as-a-numbered-baseline-by-persona) · [DD-15](#dd-15-report-only-what-if-and-evidence-review-before-enforcement) · [DD-23](#dd-23-authentication-methods-phishing-resistant-first-sms-and-voice-off) · [DD-24](#dd-24-mfa-for-device-registration-through-conditional-access) |
| Devices and Intune | [DD-05](#dd-05-two-device-paths-hybrid-join-now-entra-join-for-new-devices) · [DD-07](#dd-07-assignment-filters-rather-than-dynamic-groups-for-devices) · [DD-08](#dd-08-compliance-adapted-to-virtual-machines) · [DD-09](#dd-09-windows-laps-backed-up-to-microsoft-entra-id) · [DD-10](#dd-10-gpo-and-intune-side-by-side-without-overlap) · [DD-11](#dd-11-asr-rules-in-block-psexec-and-wmi-rule-in-audit) · [DD-19](#dd-19-strict-compliance-noncompliant-immediately-no-grace-period) · [DD-20](#dd-20-bitlocker-silent-xts-aes-256-recovery-key-escrowed-first) · [DD-25](#dd-25-windows-update-rings-pilot-first-then-broad) |
| Monitoring, automation and measurement | [DD-12](#dd-12-monitoring-in-canada-governed-and-capped) · [DD-13](#dd-13-microsoft-graph-only-through-invoke-mggraphrequest) · [DD-14](#dd-14-measure-before-and-after) |

---

## Decisions from the original design

### DD-01: Microsoft Entra Connect Sync rather than Cloud Sync

✅ Done · Evidence: [Connect Sync health](screenshots/03-entra-connect-sync-health.png) · Build steps: [Phase 3](guide/03-hybrid-identity.md)

- **Context:** The on-premises forest must be synchronized to Microsoft Entra ID, with password writeback for self-service password reset and support for Microsoft Entra hybrid join.
- **Decision:** Microsoft Entra Connect Sync, installed on DC01.
- **Why:** One tool covers users and groups, password hash sync, password writeback and the hybrid join device options. It is the long-established sync engine in large and public-sector environments, so it matches what an administrator meets on the job.
- **Alternative considered:** Microsoft Entra Cloud Sync, a lightweight agent managed from the cloud. It suits disconnected forests, for example after a merger or acquisition. Its feature set differs from Connect Sync and keeps changing, so Microsoft's comparison chart (linked from the Connect Sync page) is the reference before choosing.
- **Trade-off:** Running Connect Sync on a domain controller is supported, but it makes that server **Tier 0**: it must be hardened and administered like a DC. In production it would run on a dedicated Tier 0 server, with a second server in staging mode for recovery. The *Configure device options* wizard could not sign in during this build, see [DD-21](#dd-21-create-the-hybrid-join-scp-manually-when-the-wizard-fails).
- **Not verified:** Recent Connect Sync releases can authenticate to Entra ID with an application identity (certificate) instead of a sync user account. This lab did not verify which mode its installation uses, and no Connect Sync version is claimed here.

[↑ Summary](#summary)

### DD-02: Password Hash Sync, without PTA, AD FS or Seamless SSO

✅ Done · Evidence: [Connect Sync health: PHS on, federation, Seamless SSO and PTA off](screenshots/03-entra-connect-sync-health.png) · [CL01 `AzureAdPrt: YES`](screenshots/15-cl01-hybrid-join-dsregcmd.png)

- **Context:** Synced users sign in to the cloud with their AD password. Entra ID offers three methods: Password Hash Sync (PHS), Pass-through Authentication (PTA) and federation (AD FS). Seamless SSO is a separate option.
- **Decision:** PHS with password writeback. PTA, federation and Seamless SSO are **disabled on purpose**.
- **Why:**
  - Cloud sign-in has no on-premises dependency: it keeps working if DC01 or the sync server is down.
  - PHS enables **leaked credential detection** in Identity Protection, which raises user risk (used by CA008).
  - It is the method Microsoft recommends.
  - Seamless SSO is not needed: hybrid-joined Windows 11 devices get single sign-on from the **Primary Refresh Token (PRT)**. CL01 shows `AzureAdPrt: YES`. Seamless SSO would also add the `AZUREADSSOACC` computer account to AD, whose Kerberos key must be rolled over regularly.
- **Alternative considered:** PTA (authentication depends on on-premises agents). AD FS (heavy infrastructure; its token-signing certificate is a Golden SAML target).
- **Trade-off:** A hash of the AD password hash is stored in Entra ID, which some security policies refuse. An account disabled in AD stays usable in the cloud until the next sync cycle (30 minutes by default), so a leaver process should also revoke the user's Entra sessions. PTA would enforce the on-premises account state at sign-in time.

[↑ Summary](#summary)

### DD-03: Non-routable internal forest, routable UPN suffix

✅ Done · Evidence: [synced users](screenshots/04-synced-users.png) (domains blurred) · Build steps: [Phase 1](guide/01-active-directory.md), [Phase 3](guide/03-hybrid-identity.md)

- **Context:** Many organizations still run an older forest with a non-routable name such as `.local`. Hybrid identity has to work with it.
- **Decision:** Forest `corp.zerotrust.internal` (NetBIOS `CORP`). `.internal` is the top-level domain ICANN reserved for private use. The UPN suffix `<tenant>.onmicrosoft.com` is added in AD and set on synced users. Admin accounts keep the internal suffix because they are never synchronized.
- **Why:** It reproduces the real migration case. The forest name does not matter for hybrid join, but the **user's UPN must be a routable domain verified in the tenant**. With a non-routable UPN, sync still works but Intune enrollment fails (Microsoft documents error `0x8018002b` for this case).
- **Alternative considered:** `.local` (conflicts with multicast DNS). A subdomain of a public domain the organization owns, such as `ad.example.com`, which is the cleanest choice for a new forest.
- **Trade-off:** A `.internal` name can never get a publicly trusted TLS certificate, so internal services need an internal PKI. In production the UPN suffix would be a verified custom domain that matches the email address; `<tenant>.onmicrosoft.com` keeps the lab independent of a public domain.

[↑ Summary](#summary)

### DD-04: Tiered administration, admin accounts never synchronized

✅ Done · Evidence: [tiered OU structure](screenshots/01-ad-tiered-ou-structure.png) · [synced vs cloud-only accounts](screenshots/04-synced-users.png) · Build steps: [Phase 1](guide/01-active-directory.md)

- **Context:** A compromised workstation or help desk account must not lead to a domain compromise, and an AD compromise must not lead to a tenant compromise.
- **Decision:**
  - OU `Admin` with `Tier0`, `Tier1` and `Tier2` (each with Accounts and Groups). Tier 0 = AD, domain controllers, Entra Connect. Tier 1 = servers. Tier 2 = workstations and help desk.
  - Separate admin accounts per tier (for example `t0-alavoie`, `t2-ogagne`), distinct from the daily accounts.
  - Tier 0 accounts: member of **Protected Users**, *Account is sensitive and cannot be delegated*, fine-grained password policy `FGPP-Tier0-Admins` (precedence 10, minimum 20 characters, lockout after 5 attempts).
  - The help desk group gets only *reset user passwords* on the `Staff` OU through delegation, not Domain Admins.
  - The `Admin` OUs are excluded from sync ([DD-18](#dd-18-ou-filtering-synchronize-only-what-the-cloud-needs)). Privileged Entra roles go only to **cloud-only** accounts (`adm.cloudops`, break-glass).
- **Why:** An AD compromise must not become a tenant compromise, and the reverse. The read-only assessment script in `automation/` includes a check (ID-05) that fails if a synced account holds a privileged Entra role.
- **Alternative considered:** One synced admin account per person, holding both Domain Admins and Entra roles. Simpler, but one stolen password opens both planes.
- **Trade-off:** More accounts and credentials to manage. The lab has no privileged access workstations (PAWs), so tier separation stops at accounts, groups and policies. Production would add PAWs and per-tier logon restrictions.

[↑ Summary](#summary)

### DD-05: Two device paths: hybrid join now, Entra join for new devices

✅ Hybrid path (compliance 🔄) · ✂️ Cloud-only path descoped · Evidence: [GPOs on Workstations](screenshots/02-gpo-linked-to-workstations.png) · [`dsregcmd /status`](screenshots/15-cl01-hybrid-join-dsregcmd.png) · [CL01 hybrid joined](screenshots/16-cl01-entra-hybrid-joined.png)

- **Context:** Most organizations have a domain-joined fleet they cannot reinstall, while new devices should be cloud-native.
- **Decision:**
  - **Existing fleet (built, CL01):** domain join → Microsoft Entra hybrid join → automatic Intune enrollment by GPO (`GPO-Workstations-MDM-AutoEnrollment`, credential type *User Credential*).
  - **New devices (designed, not built):** Microsoft Entra join with Windows Autopilot device preparation (no hardware hash upload; the device joins a device group during provisioning). This was phase 7 (CL02), descoped to keep the lab focused.
- **Why:** It shows the target (cloud-native) and the migration path, without reinstalling the fleet. The hybrid path is what most administrators maintain today.
- **Alternative considered:** Entra join only (clean, but unrealistic for an existing AD estate). Hybrid join only (no path to cloud-native).
- **Trade-off:** Hybrid join keeps a dependency on AD, Entra Connect and line of sight to a DC, and it took several passes to get right (see [Troubleshooting](troubleshooting.md)). *User Credential* enrollment needs a licensed user who has a PRT. The cloud-only path is design only.

[↑ Summary](#summary)

### DD-06: Conditional Access as a numbered baseline, by persona

✅ Built, all **Report-only** · ⏳ enforcement in phase 8 · Evidence: [the 9 policies](screenshots/06-conditional-access-policies.png) · Build steps: [Phase 4](guide/04-zero-trust-access.md)

- **Context:** Conditional Access replaces security defaults (the two cannot coexist). It must cover users, admins, risk and devices without locking anyone out.
- **Decision:** 9 policies built by hand in the Entra admin center, all in Report-only. Security defaults are disabled. Named location `NL-Allowed-Countries` = Canada. Every policy excludes the break-glass group ([DD-16](#dd-16-break-glass-accounts-excluded-from-conditional-access-but-monitored)).

  | Policy | Who | Control |
  |---|---|---|
  | `CA001-Global-AllApps-AnyPlatform-BlockLegacyAuthentication` | All users | Block legacy authentication |
  | `CA002-Global-AllApps-AnyPlatform-RequireMFA` | All users | Require MFA |
  | `CA003-Admins-AllApps-AnyPlatform-RequirePhishingResistantMFA` | Admin roles | Require phishing-resistant MFA |
  | `CA004-Admins-AllApps-AnyPlatform-SessionControls` | Admin roles | Session controls |
  | `CA005-Global-AllApps-AnyPlatform-BlockNonAllowedCountries` | All users | Block outside `NL-Allowed-Countries` |
  | `CA006-Global-RegisterOrJoinDevice-RequireMFA` | All users, user action *Register or join devices* | Require MFA |
  | `CA007-Global-AllApps-Windows-RequireCompliantOrHybridJoined` | All users on Windows | Require a compliant **or** hybrid-joined device |
  | `CA008-HighUserRisk-SecurePasswordChange` (P2) | User risk High | MFA + secure password change, sign-in frequency every time |
  | `CA009-MediumHighSignInRisk-RequireMFA` (P2) | Sign-in risk Medium or High | MFA, sign-in frequency every time |

  - **Naming convention:** `CA###-Scope-Apps-Platform-Control`, shortened where a segment does not apply (CA006 targets a user action, not apps).
  - **Bonus, as code:** the same 9 policies exist as parameterized JSON in [`automation/config/conditional-access/`](../automation/config/conditional-access/) (`{{EXCLUDE_GROUP}}`, `{{ADMIN_ROLES}}`, `{{SYNC_ROLES}}`, `{{ALLOWED_LOCATION}}`). The deployment script forces the Report-only state, so the code never enforces. Not run on a tenant.
- **Why:** One policy per persona and control is easier to read, test and roll out than a few large policies. The naming convention sorts the list and says what each policy does without opening it. The JSON version adds version control, peer review, reproducibility across tenants, and no tenant IDs in Git.
- **Alternative considered:** Security defaults (free, but all or nothing: no exclusions, no device or risk conditions). Microsoft-managed policies (a good start, but less control).
- **Trade-off:** Nine policies must be read together; What If and the sign-in logs are needed to understand the combined result. While in Report-only, nothing is enforced ([DD-15](#dd-15-report-only-what-if-and-evidence-review-before-enforcement)).

[↑ Summary](#summary)

### DD-07: Assignment filters rather than dynamic groups for devices

✅ Done · Build steps: [Phase 5](guide/05-intune.md)

- **Context:** Endpoint security profiles must reach corporate Windows 11 devices only, as soon as they enroll.
- **Decision:** Profiles are assigned to **All devices** with the filter `FLT-Windows11-Corporate`:
  ```text
  (device.operatingSystemVersion -ge 10.0.22000.0) and (device.deviceOwnership -eq "Corporate")
  ```
  Groups stay for identities: `GG-ZT-AllStaff` (compliance policy, broad update ring) and `GG-ZT-Intune-Pilot` (pilot update ring).
- **Why:** A filter is evaluated when the device enrolls or checks in, with no wait for dynamic group membership processing. `operatingSystemVersion` supports version comparisons such as `-ge`, so "Windows 11 or later" is one rule.
- **Alternative considered:** Dynamic device groups (visible membership, reusable in reports, but membership updates can lag).
- **Trade-off:** There is no member list to read; troubleshooting uses the filter evaluation on each device. A wrong filter on an *All devices* assignment has a wide reach, so a new filter should be checked with its device preview before use.

[↑ Summary](#summary)

### DD-08: Compliance adapted to virtual machines

✅ Done (corrected during the evidence review on 2026-12-21) · Evidence: [`CP-Win11-Baseline`](screenshots/14-intune-compliance-policy.png)

- **Context:** CL01 is a VMware VM with a vTPM, UEFI and Secure Boot. Device Health Attestation (BitLocker, Secure Boot, Code Integrity) is measured at boot and is not reliable on a VM.
- **Decision:** `CP-Win11-Baseline` requires encryption through *System Security → Require encryption of data storage on device*. The Device Health Attestation settings are *Not configured*. The first version required attestation; the evidence review caught it ([DD-15](#dd-15-report-only-what-if-and-evidence-review-before-enforcement)). In the scripted version, attestation is opt-in (`-IncludeHealthAttestation`).
- **Why:** A check that cannot pass on the hardware gives a false "noncompliant" result that says nothing about the device's security. Encryption is still required, through a check that works on a VM.
- **Alternative considered:** Keep attestation and accept permanent noncompliance in the lab, or build on physical hardware.
- **Trade-off:** Without attestation, Intune does not verify boot integrity. On physical devices in production, attestation should be on, with a grace period during rollout.
- **Bonus, as code:** a custom compliance script in [`automation/scripts/03-Intune/custom-compliance/`](../automation/scripts/03-Intune/custom-compliance/) covers checks Intune does not offer natively (LLMNR off, PowerShell script block logging, LAPS backup to Entra, XTS-AES 256, SMBv1 server off). It is not deployed to CL01.

[↑ Summary](#summary)

### DD-09: Windows LAPS backed up to Microsoft Entra ID

✅ Policy · 🔄 proof of the escrowed password on CL01 · Servers: design only · Build steps: [Phase 5](guide/05-intune.md)

- **Context:** A local administrator password shared across devices lets one stolen credential move laterally everywhere (pass-the-hash, MITRE ATT&CK T1550.002).
- **Decision:**
  - **Workstations (built):** LAPS enabled in Entra device settings. `ES-LAPS-Win11` backs up to **Microsoft Entra ID**, password age 7 days, 16 characters, post-authentication actions = reset the password and log off.
  - **Servers (design only):** Windows LAPS backed up, encrypted, to AD DS by GPO (`ADPasswordEncryptionEnabled`). This is scripted in [`03-Set-ADSecurityBaseline.ps1`](../automation/scripts/01-OnPrem/03-Set-ADSecurityBaseline.ps1) (bonus, not run). The lab has no member servers.
- **Why:** Each population is managed by its own control plane. Every device gets a unique, rotating password. It is retrieved from the Entra or Intune portal under role-based access and audit logs, and it can be rotated remotely from Intune. The post-authentication reset limits how long a used password stays valid.
- **Alternative considered:** Legacy Microsoft LAPS (deprecated; needs a schema extension and a client-side extension). Disabling the local admin account entirely (no way in when the device loses its trust relationship).
- **Trade-off:** Windows LAPS backs up to one directory per device. Choosing Entra ID means the help desk retrieves passwords from the cloud portal, not from AD, and needs the matching Entra role. A 7-day rotation is short for a lab demo; the Windows LAPS default is 30 days.

[↑ Summary](#summary)

### DD-10: GPO and Intune side by side, without overlap

✅ GPO hardening · ✂️ settings catalog duplicate and Group Policy analytics descoped · Evidence: [GPOs linked to Workstations](screenshots/02-gpo-linked-to-workstations.png)

- **Context:** Hybrid-joined workstations receive both GPOs and Intune policies. Two control planes can configure the same setting.
- **Decision (built):** The GPOs linked to the `Workstations` OU keep what a domain-joined fleet already uses: `GPO-Workstations-MDM-AutoEnrollment` and `GPO-Workstations-Hardening` (LLMNR off, PowerShell Script Block Logging, event 4104). Intune owns compliance, endpoint security and update rings. The two sets do not overlap.
- **Decision (designed, descoped):** Duplicate the hardening in a settings catalog profile (`CFG-Win11-Hardening`) for cloud-only devices, let *MDM wins over GP* arbitrate, and use Group Policy analytics to measure what can migrate.
- **Why:** Migrate one setting at a time, without conflicting double management. LLMNR off defeats Responder-style poisoning (MITRE ATT&CK T1557.001); script block logging records malicious PowerShell.
- **Alternative considered:** Move everything to Intune at once (big-bang, risky), or keep everything in GPO (no path to cloud-only devices).
- **Trade-off:** Two places to check when troubleshooting a setting. *MDM wins over GP* does not cover every setting, so overlaps still need review. The Intune duplicate and the analytics report were cut to keep the lab focused.

[↑ Summary](#summary)

### DD-11: ASR rules in Block, PSExec and WMI rule in Audit

✅ Done (profile created on 2026-12-22 during validation; it was missing) · Build steps: [Phase 5](guide/05-intune.md)

- **Context:** Attack surface reduction (ASR) rules stop common ransomware and credential theft techniques, but some rules break management tools.
- **Decision:** `ES-ASR-Win11`, assigned to All devices with `FLT-Windows11-Corporate`:
  - **Block:** abuse of exploited vulnerable signed drivers · credential stealing from LSASS · persistence through WMI event subscription · Office apps creating child processes · execution of potentially obfuscated scripts · executable content from email and webmail · untrusted and unsigned processes that run from USB.
  - **Audit:** process creations originating from PSExec and WMI commands.
- **Why:** The first three are Microsoft's "standard protection" rules and have little impact on users (LSASS: MITRE ATT&CK T1003.001). The Office, script, email and USB rules stop common initial-access techniques. The PSExec and WMI rule is **incompatible with the Configuration Manager client**, which relies on WMI. Audit keeps the lab ready for ConfigMgr co-management while still logging the activity.
- **Alternative considered:** Every rule in Audit first (the safest production path), or every rule in Block.
- **Trade-off:** Lateral movement through PSExec or WMI is logged, not blocked. The Block rules went straight to Block without an audit period; that is acceptable on one lab VM, but production should audit each rule against line-of-business apps first.

[↑ Summary](#summary)

### DD-12: Monitoring in Canada, governed and capped

✅ Built by hand in the Azure portal · ARM version is a bonus · Evidence: [KQL query](screenshots/11-kql-break-glass-signins.png) · [Sev 0 alert fired](screenshots/12-break-glass-alert-fired.png) · Build steps: [Phase 2](guide/02-azure-monitoring.md)

- **Context:** Sign-in and audit logs must be kept, queried and alerted on, in Canada, at near-zero cost.
- **Decision (built):**
  - Resource group `rg-zt-lab-monitoring` (Canada Central), tag `project = hybrid-zero-trust-lab`.
  - Log Analytics workspace `law-zt-lab`, daily cap 1 GB.
  - Azure Policy *Allowed locations* (Canada Central, Canada East) on the resource group, delete lock on the workspace, budget with alerts.
  - Entra diagnostic settings (audit, sign-in and risk logs) and the Intune diagnostic setting `ds-intune-to-law` send to `law-zt-lab`.
  - Scheduled alert `alert-breakglass-signin`, Severity 0, action group `ag-zt-breakglass` (email).
- **Bonus, as code:** [`automation/infra/azuredeploy.json`](../automation/infra/azuredeploy.json) describes the same in ARM JSON (the AZ-104 format), plus a Conditional Access change alert and an optional *Log Analytics Reader* assignment for a SOC group. CI validates the template; it has not been deployed.
- **Why:** Security, cost and compliance that can be checked. Logs stay in Canadian regions. The lock prevents accidental deletion of security logs. The daily cap and the budget keep the lab cost near zero.
- **Alternative considered:** Keep logs only in the Entra portal (short retention, no KQL across sources, no custom alerts), or archive to a storage account (cheap, but no queries or alerts).
- **Trade-off:** When the daily cap is reached, ingestion stops until the next day, so security logs can be lost; production would use cost alerts rather than a hard cap. In Quebec, Law 25 adds obligations before personal information leaves the province, and Canada Central is in Ontario, so a stricter design could allow Canada East only.

[↑ Summary](#summary)

### DD-13: Microsoft Graph only through Invoke-MgGraphRequest

✅ In code, checked by offline CI · not run on a tenant · Code: [`automation/src/ZTLab/`](../automation/src/ZTLab/)

- **Context:** The bonus scripts call Entra and Intune APIs and must run in Windows PowerShell 5.1 and PowerShell 7.
- **Decision:** Every call goes through `Invoke-MgGraphRequest`, wrapped by `Invoke-ZTGraph` in the `ZTLab` module. The only dependency is `Microsoft.Graph.Authentication`. Each call names its API version (`v1.0` or `beta`).
- **Why:** The MSOnline and AzureAD modules are retired. One small dependency replaces dozens of SDK submodules, the v1.0 / beta choice is explicit, and the same scripts run on 5.1 and 7.
- **Alternative considered:** The full Microsoft Graph PowerShell SDK cmdlets (easy to discover, but a large install with many submodules to keep at the same version).
- **Trade-off:** Request bodies are raw REST JSON and the wrapper handles paging, so there are fewer guardrails than with typed cmdlets.

[↑ Summary](#summary)

### DD-14: Measure before and after

✅ Baseline captured · ⏳ "after" score in phase 8 · Evidence: [Identity Secure Score baseline](screenshots/13-identity-secure-score-baseline.png)

- **Context:** A list of enabled features does not prove a better security posture.
- **Decision:** Capture the **Identity Secure Score baseline (57.20%)** before enforcement. Measure again after phase 8, once the policies are enforced and the open quick wins are done (block user consent to unverified apps, least-privileged roles, self-service password reset).
- **Bonus, as code:** a read-only Zero Trust assessment ([`40-Invoke-ZeroTrustAssessment.ps1`](../automation/scripts/05-Validation/40-Invoke-ZeroTrustAssessment.ps1): 30 controls across identity, devices and operations, each mapped to MITRE ATT&CK) meant to run before and after, and a JSON export of the Conditional Access and Intune configuration for drift detection with `git diff`. Neither has been run on the lab tenant.
- **Why:** It shows a measurable result, not only a list of features.
- **Alternative considered:** Rely on portal screenshots alone.
- **Trade-off:** Secure Score only counts Microsoft's recommendations, and some do not fit a lab. The score is a signal, not the goal.

[↑ Summary](#summary)

---

## Decisions added during the build

### DD-15: Report-only, What If and evidence review before enforcement

✅ Review done on 2026-12-21 · ⏳ enforcement in phase 8 · Evidence: [Report-only policies](screenshots/06-conditional-access-policies.png) · [What If for a break-glass account](screenshots/07-what-if-break-glass-excluded.png) · Plan: [Phase 8](guide/08-validation-and-demo.md)

- **Context:** One enforced Conditional Access mistake can lock out every user, admins included.
- **Decision:** Three gates before any policy is switched to *On*:
  1. **Report-only:** every policy is evaluated and logged, not enforced.
  2. **What If:** simulate sign-ins. For a break-glass account, all 9 policies appear under *Policies that will not apply*: reason "Users and groups" (excluded), except CA006, whose reason is "Cloud apps" because it targets a user action.
  3. **Evidence review:** compare each screenshot with the design before publishing it.

  Planned enforcement order, in five waves (see [Phase 8](guide/08-validation-and-demo.md)): CA001, CA002, CA006 → CA005 → CA007 once CL01 is compliant → CA008 and CA009 → CA003 and CA004 after a passkey is registered on every admin account in scope, with a break-glass account at hand.
- **Why:** The evidence review caught **6 real misconfigurations** before anything was enforced:
  1. CA009 had no target resources → set to *All resources*.
  2. CA006 targeted *All resources* instead of the user action *Register or join devices* → fixed.
  3. PIM approval for Global Administrator had no approver → approver added.
  4. `adm.cloudops` was missing the Security Administrator eligibility → added.
  5. The 2 break-glass alerts were still *New* → triaged and closed with a comment.
  6. The compliance policy required Device Health Attestation, unreliable on VMs → *Not configured*, encryption still required.
- **Alternative considered:** Enforce directly and fix problems as users report them.
- **Trade-off:** Report-only gives no protection: until phase 8 the policies only log. The rollout is slower.

[↑ Summary](#summary)

### DD-16: Break-glass accounts excluded from Conditional Access, but monitored

✅ Done · Evidence: [What If: excluded](screenshots/07-what-if-break-glass-excluded.png) · [permanent Global Administrator](screenshots/10-pim-break-glass-permanent.png) · [KQL sign-in attempts](screenshots/11-kql-break-glass-signins.png) · [Sev 0 alert fired](screenshots/12-break-glass-alert-fired.png)

- **Context:** A Conditional Access mistake or an MFA outage can lock out every administrator.
- **Decision:** Two cloud-only emergency accounts, `bg-admin-01` and `bg-admin-02`:
  - **permanent active Global Administrator**, the only permanent Global Admins in the tenant;
  - members of the **role-assignable** group `SG-CA-Exclusion-EmergencyAccess`, excluded from every Conditional Access policy;
  - every sign-in triggers `alert-breakglass-signin` (**Severity 0**) through the action group `ag-zt-breakglass`.
- **Why:** There is always a way back in. A role-assignable group can only be changed by privileged administrators, so a lower-level admin cannot add an account to the exclusion. An account that Conditional Access does not cover must be covered by logs and alerts instead.
- **Detection evidence:** The alert fired for real on sign-in attempts by `bg-admin-02` (ResultType `50126` invalid username or password, `50055` password expired). Both alerts were triaged and closed with a comment. The rows show `ConditionalAccessStatus = notApplied`, which is consistent with the exclusion but does not prove it: Conditional Access is evaluated after the first factor, so a failed password attempt never reaches it. The exclusion itself is proved by the What If result ([DD-15](#dd-15-report-only-what-if-and-evidence-review-before-enforcement)). Query used:
  ```kql
  SigninLogs
  | where UserPrincipalName startswith "bg-admin"
  | extend Account = tostring(split(UserPrincipalName, "@")[0])
  | project TimeGenerated, Account, AppDisplayName, ResultType, ResultDescription, ConditionalAccessStatus
  | order by TimeGenerated desc
  ```
- **Alternative considered:** No emergency accounts (recovery depends on Microsoft support), or a single account (single point of failure).
- **Trade-off:** Two permanently privileged accounts outside Conditional Access are prime targets. They need long unique credentials stored offline, no daily use, and an alert on every sign-in. The `50055` result shows that emergency credentials must be tested on a schedule, or they fail when needed. Microsoft now requires MFA to sign in to its admin portals, so in production each account should also hold a phishing-resistant method (a FIDO2 key kept in a safe).

[↑ Summary](#summary)

### DD-17: PIM: eligible-only admin roles, approval for Global Administrator

✅ Done · Evidence: [Global Administrator role settings](screenshots/08-pim-global-admin-settings.png) · [eligible assignments](screenshots/09-pim-eligible-admin-roles.png) · [break-glass as the only permanent admins](screenshots/10-pim-break-glass-permanent.png)

- **Context:** Standing admin rights are the main prize of an account takeover.
- **Decision:** Privileged Identity Management (Entra ID P2):
  - `adm.cloudops` (cloud-only) is **eligible**, not active, for **Intune Administrator** and **Security Administrator**.
  - Global Administrator activation: maximum 2 hours, MFA, justification, and **approval** (approver: the main admin).
  - Only the break-glass accounts are permanent active Global Administrators ([DD-16](#dd-16-break-glass-accounts-excluded-from-conditional-access-but-monitored)).
- **Why:** Just-in-time access: a privilege exists only when needed, for a limited time, with a reason in the audit log. Approval adds a second person for the most powerful role. Least privilege: day-to-day work uses Intune Administrator and Security Administrator, not Global Administrator. The evidence review found the missing approver and the missing Security Administrator eligibility; both were fixed ([DD-15](#dd-15-report-only-what-if-and-evidence-review-before-enforcement)).
- **Alternative considered:** Permanent active role assignments (simpler, but privileges are always on).
- **Trade-off:** Activation adds a few minutes of friction to admin work. In the lab the eligibility is permanent and there is a single approver; production would use an approver group, time-bound eligibility and access reviews.

[↑ Summary](#summary)

### DD-18: OU filtering: synchronize only what the cloud needs

✅ Done · Evidence: [OU structure](screenshots/01-ad-tiered-ou-structure.png) · [synced vs cloud-only accounts](screenshots/04-synced-users.png) · Build steps: [Phase 3](guide/03-hybrid-identity.md)

- **Context:** Entra Connect synchronizes the whole forest unless it is filtered.
- **Decision:** Domain and OU filtering. Synced, as planned in the build guide: `Staff` (users), `Groups\Security` (groups used for targeting and licensing) and `Workstations` (computer objects for hybrid join). The `Admin` tier OUs are **not** synchronized.
- **Why:**
  - Admin tier accounts never exist in the cloud ([DD-04](#dd-04-tiered-administration-admin-accounts-never-synchronized)). In Entra, synced users show *On-premises sync = Yes*; cloud-only admin and break-glass accounts show *No*.
  - Workstations must be in scope. In a managed (PHS) domain, hybrid join completes only after Entra Connect exports the computer object with its `userCertificate` (see [Troubleshooting, incident 4](troubleshooting.md#4-hybrid-join-fails-in-the-join-phase-device-object-not-found)).
- **Alternative considered:** Sync everything (more objects exposed in the cloud). Group-based filtering (Microsoft supports it only for pilots).
- **Trade-off:** OU placement becomes a security control. A computer left in the default `Computers` container is never hybrid joined: CL01 had to be moved to `Workstations\Windows11`. Moving a user to an unsynced OU deletes the cloud account (soft delete, restorable for 30 days), so leaver processes must take this into account.

[↑ Summary](#summary)

### DD-19: Strict compliance: noncompliant immediately, no grace period

✅ Done · Evidence: [`CP-Win11-Baseline`, *Mark device noncompliant: Immediately*](screenshots/14-intune-compliance-policy.png)

- **Context:** In Zero Trust, the device compliance state feeds access decisions (CA007).
- **Decision:**
  - `CP-Win11-Baseline` marks a device noncompliant **immediately** (no grace period). It requires: minimum OS `10.0.26100.0` (24H2; 23H2 is out of support), firewall, TPM, antivirus, antispyware, Microsoft Defender Antimalware, real-time protection, up-to-date security intelligence, and encryption. It is assigned to `GG-ZT-AllStaff`.
  - Tenant setting: devices with **no compliance policy assigned = Not compliant**.
- **Why:** The state shown is the real state, with no window where a failing device still counts as compliant. On CL01 it immediately surfaced the encryption problem (8 of 9 settings compliant, see [DD-20](#dd-20-bitlocker-silent-xts-aes-256-recovery-key-escrowed-first)). A device that escapes every policy is not trusted by default.
- **Alternative considered:** A grace period of a few days, with email notifications to the user.
- **Trade-off:** Once access requires compliance, a temporary failure (for example out-of-date security intelligence after a device was off for a while) cuts access at once. Production would usually add a short grace period with end-user notifications. Here CA007 accepts a compliant **or** hybrid-joined device, which limits the impact on CL01.

[↑ Summary](#summary)

### DD-20: BitLocker: silent, XTS-AES 256, recovery key escrowed first

✅ Policy · 🔄 CL01 re-encryption and proof of the escrowed recovery key · Build steps: [Phase 5](guide/05-intune.md), [Phase 6](guide/06-cl01-hybrid-join-and-intune.md)

- **Context:** A lost or stolen device must not expose its data, compliance requires encryption, and users should not have to do anything.
- **Decision:** `ES-BitLocker-Win11` (All devices with `FLT-Windows11-Corporate`): require device encryption; **silent** (no warning for other disk encryption, standard users allowed to encrypt); **XTS-AES 256**; TPM only (no startup PIN); recovery information stored in Entra ID **before** encryption starts; recovery password rotation.
- **Why:** Silent encryption needs no user action and creates no help desk tickets. XTS-AES 256 is the strongest cipher option (Windows defaults to XTS-AES 128). Escrow first means no disk is ever encrypted without a recoverable key. Rotation replaces a recovery password after it has been used.
- **What happened:** Windows 11 automatic device encryption had already encrypted CL01 during setup, before the Intune policy arrived. `manage-bde -status C:` showed XTS-AES 128, protection off, no key protectors. BitLocker cannot change the cipher of an encrypted volume, so compliance reported *Error* on encryption. The fix in progress: `manage-bde -off C:`, then let Intune re-encrypt silently with XTS-AES 256 and escrow the key (see [Troubleshooting, incident 7](troubleshooting.md#7-compliance-error-on-encryption-wrong-bitlocker-cipher)).
- **Alternative considered:** TPM + startup PIN (stronger against physical attacks, but the user types a PIN at every boot). The default XTS-AES 128.
- **Trade-off:** TPM-only protects a powered-off disk but not every physical attack on a running or sleeping device. Policies must land before the desktop: production would use Autopilot with the Enrollment Status Page, so encryption settings apply before automatic device encryption starts.

[↑ Summary](#summary)

### DD-21: Create the hybrid join SCP manually when the wizard fails

✅ Done · Evidence: [`dsregcmd /status`](screenshots/15-cl01-hybrid-join-dsregcmd.png) · [CL01 hybrid joined in Entra](screenshots/16-cl01-entra-hybrid-joined.png) · Build steps: [Phase 3](guide/03-hybrid-identity.md) · Details: Troubleshooting [incident 3](troubleshooting.md#3-hybrid-join-fails-in-the-discover-phase-scp-missing) and [incident 4](troubleshooting.md#4-hybrid-join-fails-in-the-join-phase-device-object-not-found)

- **Context:** The service connection point (SCP) tells domain-joined devices which tenant to register with. The Entra Connect *Configure device options* wizard could not authenticate ("We couldn't sign you in", even with IE Enhanced Security Configuration off). Without an SCP, CL01 failed in the discover phase: `AD Configuration Test: FAIL [0x80070002]`, client error code `0x801c001d`.
- **Decision:** Create the SCP manually with PowerShell in the AD configuration partition, following Microsoft's documented manual procedure:
  ```powershell
  $tenantName = "<tenant>.onmicrosoft.com"
  $tenantId   = "<tenant id>"
  $services   = "CN=Services," + (Get-ADRootDSE).configurationNamingContext
  $drc        = "CN=Device Registration Configuration,$services"
  try { Get-ADObject $drc | Out-Null } catch { New-ADObject -Name "Device Registration Configuration" -Type container -Path $services }
  New-ADObject -Name "62a0ff2e-97b9-4513-943f-0d221bd30080" -Type serviceConnectionPoint -Path $drc -OtherAttributes @{keywords = @("azureADName:$tenantName", "azureADId:$tenantId")}
  ```
- **Why:** The SCP is one AD object with two keywords. The documented manual procedure gives the same result as the wizard and unblocked the lab without reinstalling Entra Connect. Afterwards, the AD Configuration, DRS Discovery and DRS Connectivity tests passed, and after a delta sync CL01 registered as Microsoft Entra hybrid joined.
- **Alternative considered:** Keep troubleshooting the wizard sign-in, or reinstall Entra Connect. Client-side registry targeting (`TenantId` and `TenantName` under `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\CDJ\AAD`, deployed by GPO), which Microsoft documents for a controlled hybrid join rollout.
- **Trade-off:** The object lives outside the wizard's configuration, so it must be documented (here and in the build guide) and updated by hand if the tenant changes. Writing to the configuration partition is a forest-level, Tier 0 action.

[↑ Summary](#summary)

### DD-22: Direct license assignment as a lab shortcut

✅ Lab shortcut · group-based licensing **not** in place · Details: [Troubleshooting, incident 6](troubleshooting.md#6-intune-auto-enrollment-fails-silently-no-license)

- **Context:** The build guide planned group-based licensing on `GG-ZT-AllStaff`, but it had not been applied. Intune auto-enrollment then failed silently: no event 75 or 76, and the enrollment task's last result was `0x80180018` (`MENROLL_E_USERLICENSE`).
- **Decision:** Assign the Microsoft 365 Business Premium license **directly** to the pilot user (Émilie Roy) on 2026-12-22, to unblock enrollment.
- **Why:** It is the smallest change that fixes the root cause (licensing), without touching the GPO or the hybrid join that already worked.
- **Alternative considered:** In production: **group-based licensing** on the synced group `GG-ZT-AllStaff`. A user added to the group in AD gets the license automatically, which ties licensing to the joiner-mover-leaver process.
- **Trade-off:** Direct assignments do not scale and drift away from AD membership. When group-based licensing is applied, the direct assignment should be removed so the group is the single source.

[↑ Summary](#summary)

### DD-23: Authentication methods: phishing-resistant first, SMS and voice off

✅ Done · Evidence: [authentication methods policies](screenshots/05-authentication-methods.png) · Build steps: [Phase 4](guide/04-zero-trust-access.md)

- **Context:** MFA is only as strong as the weakest method a user is allowed to use.
- **Decision:** Authentication methods policy:
  - **Enabled for a targeted group:** Passkey (FIDO2), Microsoft Authenticator, Temporary Access Pass.
  - **Enabled for all users:** Software OATH tokens, Email OTP, password.
  - **Off:** SMS, voice call, hardware OATH tokens, certificate-based authentication, Verified ID, QR code.
- **Why:** SMS and voice codes can be phished and are exposed to SIM swapping. Passkeys resist phishing and are what CA003 requires for admins. A Temporary Access Pass onboards a new user or replaces a lost phone without falling back to a weaker method.
- **Alternative considered:** Keep SMS as a fallback for users without a smartphone.
- **Trade-off:** Users without a smartphone need another method, such as a FIDO2 key or an OATH token. In the lab, passkeys, Authenticator and TAP are scoped to one group; before enforcing CA002 for everyone, production would enable them for all users and run a registration campaign.

[↑ Summary](#summary)

### DD-24: MFA for device registration through Conditional Access

✅ Done (CA006 in Report-only) · ⏳ enforcement in phase 8 · Evidence: [the 9 policies](screenshots/06-conditional-access-policies.png)

- **Context:** Registering or joining a device to Entra ID should require MFA. There are two ways: a tenant-wide device setting, or a Conditional Access policy on the user action *Register or join devices*.
- **Decision:** In Entra device settings, *Require MFA to register or join devices* = **No** and *Users may join devices* = All. **CA006** targets the user action instead.
- **Why:** Microsoft recommends the Conditional Access user action, with the device setting set to No when that policy is used. Conditional Access adds exclusions (break-glass), Report-only testing, sign-in logs and authentication strengths. The evidence review caught CA006 targeting *All resources* instead of the user action; it was fixed ([DD-15](#dd-15-report-only-what-if-and-evidence-review-before-enforcement)).
- **Alternative considered:** The device setting alone (simple, but no exclusions, no Report-only mode, no logs).
- **Trade-off:** While CA006 is in Report-only, device registration does not require MFA at all. The gap closes with the first enforcement batch in phase 8.

[↑ Summary](#summary)

### DD-25: Windows Update rings: pilot first, then broad

✅ Done · Build steps: [Phase 5](guide/05-intune.md)

- **Context:** Monthly quality updates and feature updates can break applications or drivers.
- **Decision:**

  | Ring | Deferral (quality / feature) | Deadline (quality / feature) | Grace period | Assigned to |
  |---|---|---|---|---|
  | `WUfB-Ring0-Pilot` | 0 / 0 days | 2 / 7 days | 1 day | `GG-ZT-Intune-Pilot` |
  | `WUfB-Ring1-Broad` | 7 / 30 days | 3 / 7 days | 2 days | `GG-ZT-AllStaff`, excluding the pilot group |

- **Why:** The pilot ring catches regressions a week before everyone else. Deadlines force installation, so devices do not drift below the minimum OS version required by compliance.
- **Alternative considered:** A single ring (simpler, but every update reaches everyone on day one). Windows Autopatch (Microsoft-managed rings). WSUS or ConfigMgr (on-premises).
- **Trade-off:** The broad ring stays 7 days behind on security fixes; a zero-day may need an expedited update outside the rings.

[↑ Summary](#summary)

---

**Related:** [Build guide](guide/README.md) · [Troubleshooting](troubleshooting.md) · [Skills matrix](skills-matrix.md) · [Evidence gallery](screenshots/README.md) · [Version française](fr/choix-techniques.md)

[← Build guide](guide/README.md) · [Back to README](../README.md) · [Troubleshooting →](troubleshooting.md)
