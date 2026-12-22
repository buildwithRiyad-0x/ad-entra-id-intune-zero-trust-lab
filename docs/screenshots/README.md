[← Back to README](../../README.md) › **Evidence gallery**

# Evidence gallery

All screenshots come from my own lab (VMware VMs and a Microsoft 365 trial tenant). Sensitive values (tenant domain, IDs) are blurred.

**Jump to:** [Top 4](#top-4) · [1. Active Directory](#phase-1-on-premises-active-directory) · [2. Monitoring](#phase-2-azure-monitoring-and-alerting) · [3. Hybrid identity](#phase-3-hybrid-identity) · [4. Zero Trust access](#phase-4-zero-trust-access) · [5. Intune](#phase-5-intune) · [6. CL01](#phase-6-cl01-hybrid-join-and-intune-enrollment) · [Coming next](#-coming-next)

Screenshots are grouped by phase; their numbers follow capture order, so 11 and 12 (monitoring) appear in phase 2.

Status legend: ✅ Done · 🔄 In progress · ⏳ Planned · ✂️ Descoped

---

## Top 4

If you only have one minute, these four screenshots summarize the lab. Click an image to jump to its details.

<table>
  <tr>
    <td width="50%" valign="top">
      <a href="#06-nine-conditional-access-policies-in-report-only"><img src="06-conditional-access-policies.png" alt="Nine Conditional Access policies, all in Report-only" width="100%"></a>
      <br><b>Conditional Access</b>: 9 policies (legacy auth, MFA, admins, countries, device, risk), all in Report-only before enforcement.
    </td>
    <td width="50%" valign="top">
      <a href="#08-pim-global-administrator-needs-mfa-justification-and-approval"><img src="08-pim-global-admin-settings.png" alt="PIM settings for the Global Administrator role" width="100%"></a>
      <br><b>Privileged Identity Management</b>: Global Administrator limited to 2 hours, with MFA, justification and approval.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <a href="#12-severity-0-alert-fired-triaged-and-closed"><img src="12-break-glass-alert-fired.png" alt="Azure Monitor showing two critical break-glass alerts, closed" width="100%"></a>
      <br><b>Detection</b>: a Severity 0 alert on emergency-account sign-ins fired for real, then was triaged and closed.
    </td>
    <td width="50%" valign="top">
      <a href="#15-cl01-hybrid-join-confirmed-with-dsregcmd"><img src="15-cl01-hybrid-join-dsregcmd.png" alt="dsregcmd status output showing hybrid join" width="100%"></a>
      <br><b>Device identity</b>: CL01 is domain joined and Entra joined (hybrid), TPM-protected, with a Primary Refresh Token.
    </td>
  </tr>
</table>

---

## Phase 1: On-premises Active Directory

Status: ✅ Done

### 01. Tiered OU structure in Active Directory

<img src="01-ad-tiered-ou-structure.png" alt="Active Directory Users and Computers showing the tiered OU structure" width="660">

**What it shows:** Active Directory Users and Computers for `corp.zerotrust.internal`. The `Admin` OU is split into three tiers (Tier 0, 1, 2), next to `Groups` (Resource, Security), `Staff` (Direction, Finances, Security, TI), `Servers`, `Disabled` and `Workstations\Windows11`, where the computer object `CL01` sits.

**Why it matters:** The tiered model limits how far a stolen admin credential can reach, and a dedicated workstation OU lets GPOs and Entra Connect target devices precisely.

📖 Explained in: [Build guide, 1.4 OU structure (tiered model)](../guide/01-active-directory.md#14-ou-structure-tiered-model)

### 02. Two GPOs linked to the Workstations OU

<img src="02-gpo-linked-to-workstations.png" alt="Group Policy Management showing two GPOs linked to the Workstations OU" width="100%">

**What it shows:** Group Policy Management, `Workstations` OU: `GPO-Workstations-MDM-AutoEnrollment` (link order 1) and `GPO-Workstations-Hardening` (link order 2), both link-enabled, GPO status Enabled, not enforced, no WMI filter.

**Why it matters:** The first GPO enrolls domain-joined PCs into Intune with no user action; the second turns off LLMNR (blocks Responder-style credential capture) and enables PowerShell Script Block Logging.

📖 Explained in: [Build guide, 1.10 GPOs that prepare Intune](../guide/01-active-directory.md#110-gpos-that-prepare-intune)

---

## Phase 2: Azure monitoring and alerting

Status: ✅ Done

### 11. KQL query: break-glass sign-in attempts

<img src="11-kql-break-glass-signins.png" alt="Log Analytics KQL query results for break-glass sign-in attempts" width="100%">

**What it shows:** Log Analytics workspace `law-zt-lab`, a KQL query on `SigninLogs` for accounts starting with `bg-admin`. Four attempts by `bg-admin-02` on the Azure Portal: three with ResultType `50126` (invalid username or password), one with `50055` (password expired). `ConditionalAccessStatus` is `notApplied` on every row.

**Why it matters:** It proves Entra sign-in logs reach the workspace and that even failed attempts on an emergency account are visible; the Conditional Access exclusion itself is proved by What If ([07](#07-what-if-break-glass-accounts-excluded-from-every-policy)).

<details>
<summary>Query used (no domain shown by design)</summary>

```kql
SigninLogs
| where UserPrincipalName startswith "bg-admin"
| extend Account = tostring(split(UserPrincipalName, "@")[0])
| project TimeGenerated, Account, AppDisplayName, ResultType, ResultDescription, ConditionalAccessStatus
| order by TimeGenerated desc
```

Nine more queries are in [`automation/infra/kql/`](../../automation/infra/kql/).
</details>

📖 Explained in: [Build guide, phase 2: Verify (KQL)](../guide/02-azure-monitoring.md#verify)

### 12. Severity 0 alert fired, triaged and closed

<img src="12-break-glass-alert-fired.png" alt="Azure Monitor alerts page with two Severity 0 break-glass alerts, closed" width="100%">

**What it shows:** Azure Monitor alerts, last 30 days: 2 alerts named `alert-breakglass-signin`, severity **0 - Critical**, resource `law-zt-lab`, alert condition Fired, user response **Closed**. The subscription is blurred.

**Why it matters:** Emergency accounts bypass every policy, so any use must raise an alarm; this shows the full loop working: fired, triaged, closed.

📖 Explained in: [Build guide, 2.5 Break-glass alert rule](../guide/02-azure-monitoring.md#25-break-glass-alert-action-group-and-severity-0-rule) and [2.6 Triage the alert](../guide/02-azure-monitoring.md#26-triage-the-alert)

---

## Phase 3: Hybrid identity

Status: ✅ Done

### 03. Entra Connect Sync: password hash sync on, federation off

<img src="03-entra-connect-sync-health.png" alt="Microsoft Entra Connect Sync status page" width="810">

**What it shows:** Microsoft Entra admin center, Connect Sync: sync status Enabled, last sync less than 1 hour ago, Password Hash Sync Enabled. Under *User sign-in*, federation, Seamless single sign-on and pass-through authentication are all Disabled (0 domains, 0 agents).

**Why it matters:** Cloud sign-in keeps working if the on-premises server is down, with no federation or agent servers to defend; Seamless SSO is off on purpose because hybrid-joined devices get SSO through the Primary Refresh Token.

📖 Explained in: [Build guide, 3.2 Install and configure Entra Connect Sync](../guide/03-hybrid-identity.md#32-install-and-configure-entra-connect-sync)

### 04. Synced staff vs cloud-only admin accounts

<img src="04-synced-users.png" alt="Entra ID users list showing synced and cloud-only accounts" width="100%">

**What it shows:** Entra ID users (10 found). Six staff accounts show *On-premises sync = Yes* and company name "ZeroTrust Lab". Four accounts show *No*: the two break-glass accounts, `ADM CloudOps` and the main admin account. Domains are blurred.

**Why it matters:** Admin and emergency accounts exist only in the cloud, so a compromised on-premises AD cannot be used to take over the tenant.

📖 Explained in: [Build guide, 3.3 Verify synchronization](../guide/03-hybrid-identity.md#33-verify-synchronization)

---

## Phase 4: Zero Trust access

Status: ✅ Done. Conditional Access policies are in **Report-only** (evaluated and logged, not enforced); enforcement is phase 8 (⏳ Planned).

### 05. Authentication methods: phishing-resistant on, SMS and voice off

<img src="05-authentication-methods.png" alt="Authentication methods policies page" width="100%">

**What it shows:** Authentication methods policies. Passkey (FIDO2), Microsoft Authenticator and Temporary Access Pass are enabled for 1 group each; Software OATH tokens, Password and Email OTP for all users. SMS, Voice call, Hardware OATH tokens, certificate-based authentication, Verified ID and QR code are disabled.

**Why it matters:** SMS and voice codes can be intercepted or stolen through SIM swapping; turning them off moves users to Authenticator and phishing-resistant passkeys.

📖 Explained in: [Build guide, 4.2 Authentication methods](../guide/04-zero-trust-access.md#42-authentication-methods)

### 06. Nine Conditional Access policies in Report-only

<img src="06-conditional-access-policies.png" alt="Conditional Access policies list with nine Report-only policies" width="100%">

**What it shows:** Conditional Access: 9 user-created policies (0 Microsoft-managed), `CA001` to `CA009`, all in state **Report-only**. Names follow a numbered convention: target users, target apps, platform, control (for example `CA002-Global-AllApps-AnyPlatform-RequireMFA`).

**Why it matters:** Report-only logs what each policy would have done without blocking anyone, so the impact is measured before enforcement.

📖 Explained in: [Build guide, 4.5 The 9 Conditional Access policies](../guide/04-zero-trust-access.md#45-the-9-conditional-access-policies)

### 07. What If: break-glass accounts excluded from every policy

<img src="07-what-if-break-glass-excluded.png" alt="Conditional Access What If results: nine policies will not apply" width="100%">

**What it shows:** The What If tool, run for a break-glass account (the user selector is above the visible area). Under *Policies that will not apply*, all 9 policies are listed: reason "Users and groups" for eight of them, and "Cloud apps" for CA006, which targets the user action *Register or join devices* rather than apps.

**Why it matters:** If a policy ever locks everyone out, the emergency accounts still get in; this is tested, not assumed.

📖 Explained in: [Build guide, 4.6 What If: prove the break-glass exclusion](../guide/04-zero-trust-access.md#46-what-if-prove-the-break-glass-exclusion)

### 08. PIM: Global Administrator needs MFA, justification and approval

<img src="08-pim-global-admin-settings.png" alt="PIM role setting details for Global Administrator" width="100%">

**What it shows:** Privileged Identity Management, role settings for Global Administrator: maximum activation 2 hours, Azure MFA required on activation, justification required, approval required with 1 approver.

**Why it matters:** Day-to-day admins must request the most powerful role for a limited time, with a reason and a second person's approval, which limits the damage of a stolen admin account.

📖 Explained in: [Build guide, 4.7 Privileged Identity Management](../guide/04-zero-trust-access.md#47-privileged-identity-management-p2)

### 09. PIM: admin roles are eligible, not active

<img src="09-pim-eligible-admin-roles.png" alt="PIM eligible assignments for the cloud admin account" width="100%">

**What it shows:** PIM *Eligible assignments* for `ADM CloudOps`: Intune Administrator and Security Administrator, direct membership, end time Permanent (permanently eligible, not active).

**Why it matters:** The admin account holds no standing privilege; it activates a role only when needed, and every activation is logged.

📖 Explained in: [Build guide, 4.7 Privileged Identity Management](../guide/04-zero-trust-access.md#47-privileged-identity-management-p2)

### 10. PIM: break-glass accounts hold permanent Global Administrator

<img src="10-pim-break-glass-permanent.png" alt="PIM active assignments: two break-glass accounts with permanent Global Administrator" width="100%">

**What it shows:** PIM *Active assignments*: Break Glass 01 and Break Glass 02 hold Global Administrator, state Assigned, end time Permanent.

**Why it matters:** Emergency access must work even if PIM or the approver is unavailable; these two accounts are the only permanent Global Administrators and are watched by the Severity 0 alert ([11](#11-kql-query-break-glass-sign-in-attempts), [12](#12-severity-0-alert-fired-triaged-and-closed)).

📖 Explained in: [Build guide, 4.1 Emergency access (break-glass) accounts](../guide/04-zero-trust-access.md#41-emergency-access-break-glass-accounts)

### 13. Identity Secure Score baseline

<img src="13-identity-secure-score-baseline.png" alt="Identity Secure Score at 57.20 percent with seven recommendations" width="100%">

**What it shows:** Identity Secure Score **57.20 %** with 7 recommendations. Completed: more than one global admin, password hash sync, do not expire passwords. Still open: Insider Risk condition in Conditional Access, self-service password reset, least privileged administrative roles, and blocking user consent to unreliable applications.

**Why it matters:** It gives a measured starting point and a prioritized list of next fixes; an "after" score is planned for phase 8.

📖 Explained in: [Build guide, 4.9 Identity Secure Score baseline](../guide/04-zero-trust-access.md#49-identity-secure-score-baseline)

---

## Phase 5: Intune

Status: ✅ Done, with some items ✂️ Descoped (see [5.6 Descoped items](../guide/05-intune.md#56-descoped-items)).

### 14. Intune compliance policy CP-Win11-Baseline

<img src="14-intune-compliance-policy.png" alt="Intune compliance policy CP-Win11-Baseline properties" width="100%">

**What it shows:** Windows 10 and later compliance policy `CP-Win11-Baseline`: minimum OS `10.0.26100.0` (Windows 11 24H2); encryption, firewall, TPM, antivirus, antispyware, Microsoft Defender Antimalware, up-to-date security intelligence and real-time protection all Required; noncompliant devices are marked **immediately**.

**Why it matters:** Compliance is the device-health signal Conditional Access can require (CA007): an unencrypted or unprotected PC is flagged at once.

📖 Explained in: [Build guide, 5.3 Compliance policy](../guide/05-intune.md#53-compliance-policy-cp-win11-baseline)

---

## Phase 6: CL01 hybrid join and Intune enrollment

Status: 🔄 In progress. Hybrid join and Intune enrollment are done; full compliance (BitLocker re-encryption) is in progress.

### 15. CL01 hybrid join confirmed with dsregcmd

<img src="15-cl01-hybrid-join-dsregcmd.png" alt="dsregcmd status output: AzureAdJoined, DomainJoined, TpmProtected YES, DeviceAuthStatus SUCCESS, AzureAdPrt YES" width="807">

**What it shows:** `dsregcmd /status` run on CL01 as the pilot user, filtered: `AzureAdJoined : YES`, `DomainJoined : YES`, `TpmProtected : YES`, `DeviceAuthStatus : SUCCESS`, `AzureAdPrt : YES`.

**Why it matters:** The device is trusted by both AD and Entra ID, its key is protected by the TPM, and the user holds a Primary Refresh Token for single sign-on to cloud apps.

📖 Explained in: [Build guide, 6.5 Hybrid join, step by step](../guide/06-cl01-hybrid-join-and-intune.md#65-hybrid-join-step-by-step) · Getting there took real troubleshooting (missing SCP, sync timing, PRT): see the [troubleshooting chain](../troubleshooting.md#hybrid-join-and-intune-enrollment-troubleshooting-chain)

### 16. CL01 registered in Entra ID as hybrid joined

<img src="16-cl01-entra-hybrid-joined.png" alt="Entra ID all devices: CL01 Microsoft Entra hybrid joined" width="100%">

**What it shows:** Entra ID *All devices*: `CL01`, enabled, Windows `10.0.26300.10251`, join type **Microsoft Entra hybrid joined**, registered 12/22/2026. MDM shows None because this capture was taken before Intune enrollment, which was blocked by a missing license and then fixed (see [troubleshooting incident 6](../troubleshooting.md#6-intune-auto-enrollment-fails-silently-no-license)).

**Why it matters:** Hybrid-joined status is one of the two device conditions CA007 accepts (compliant or hybrid joined), so the cloud can now recognize CL01 as a corporate device.

📖 Explained in: [Build guide, 6.5 Hybrid join](../guide/06-cl01-hybrid-join-and-intune.md#65-hybrid-join-step-by-step) and [6.6 Intune auto-enrollment](../guide/06-cl01-hybrid-join-and-intune.md#66-intune-auto-enrollment-through-the-gpo)

---

## ⏳ Coming next

Planned evidence, not captured yet. It will be added here when the related steps are finished.

| Planned evidence | What it will prove | Phase |
|---|---|---|
| ⏳ CL01 **Compliant** in Intune, all settings green | BitLocker re-encryption with XTS-AES 256 (🔄 in progress) closed the last compliance gap | 6 |
| ⏳ LAPS password and BitLocker recovery key escrowed in Entra ID (values blurred) | Local admin password and recovery key are backed up to the cloud and retrievable by an authorized admin | 6 |
| ⏳ Sign-in from the unmanaged host PC blocked by CA007 ("You can't get there from here"), allowed from CL01 | Enforcement works: access depends on device trust | 8 |
| ⏳ Sign-in log, *Conditional Access* tab | Which policy applied to a sign-in and why, straight from the logs | 8 |
| ⏳ Identity Secure Score "after" | Measured improvement over the 57.20 % baseline | 8 |

---

[← Back to README](../../README.md) · [Build guide](../guide/README.md) · [Troubleshooting](../troubleshooting.md) · [Design decisions](../design-decisions.md) · [Skills matrix](../skills-matrix.md)
