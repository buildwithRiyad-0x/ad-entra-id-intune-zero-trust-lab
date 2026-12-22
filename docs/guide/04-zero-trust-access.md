[Home](../../README.md) › [Build guide](README.md) › Phase 4: Zero Trust access

# Phase 4: Zero Trust access (Microsoft Entra ID)

**Status:** ✅ Done (policies in Report-only) · **Built in:** Microsoft Entra admin center, by hand · **Licenses:** Microsoft 365 Business Premium + Microsoft Entra ID P2 (trials) · **Evidence:** screenshots 05 to 10 and 13

> The 9 Conditional Access policies are in **Report-only**: evaluated and logged at every sign-in, but not enforced. Enforcement is [phase 8](08-validation-and-demo.md) (⏳ planned).

## Goal

Every cloud sign-in must prove **who** the user is, **from which device**, **from where** and **at what risk level**. Nobody keeps standing admin rights. And no policy mistake can lock the tenant out.

## What you build

| Component | Name in the tenant | Status |
|---|---|---|
| 2 emergency access accounts (cloud-only) | `bg-admin-01`, `bg-admin-02` ("Break Glass 01/02") | ✅ |
| Role-assignable exclusion group | `SG-CA-Exclusion-EmergencyAccess` | ✅ |
| Break-glass sign-in alert, Severity 0 | `alert-breakglass-signin` → action group `ag-zt-breakglass` (built in [phase 2](02-azure-monitoring.md)) | ✅ fired for real |
| Authentication methods policy | Passkey, Authenticator and TAP on; SMS and voice off | ✅ |
| Security defaults | Disabled, replaced by Conditional Access | ✅ |
| Named location | `NL-Allowed-Countries` = Canada | ✅ |
| Conditional Access | 9 policies, `CA001` to `CA009` | ✅ Report-only |
| Privileged Identity Management (PIM) | Global Administrator activation rules + eligible admin `adm.cloudops` | ✅ |
| Identity Protection | Risk-based policies `CA008` and `CA009` (P2) | ✅ Report-only |
| Identity Secure Score | Baseline **57.20 %** | ✅ measured |

## Steps

Everything below was done by hand in the Microsoft Entra admin center. A scripted version exists in [`automation/`](../../automation/README.md): it is a bonus, validated offline by CI, and **not run end to end on a tenant**.

### 4.1 Emergency access (break-glass) accounts

1. **Users → New user → Create new user** → `bg-admin-01@<tenant>.onmicrosoft.com`, display name *Break Glass 01*. Repeat for `bg-admin-02`. Both are **cloud-only** (not synchronized from AD).
2. Give both accounts **Global Administrator** as a **permanent active** assignment. They are the only permanent active Global Administrators in the tenant ([screenshot 10](#pim-assignments)).
3. **Groups → New group** → security group `SG-CA-Exclusion-EmergencyAccess`, **Microsoft Entra roles can be assigned to the group = Yes**, members = the 2 break-glass accounts.
4. Exclude this group from **every** Conditional Access policy (step 4.5).
5. Store the credentials offline, outside the tenant.
6. **Detection.** The scheduled log alert `alert-breakglass-signin` (Severity 0) queries `SigninLogs` in `law-zt-lab` for any `bg-admin*` sign-in and emails the action group `ag-zt-breakglass`. Setup is in [phase 2](02-azure-monitoring.md).

> **Why a role-assignable group?** Only Global Administrators, Privileged Role Administrators and the group's owners can change its membership. A help desk or Groups Administrator cannot add an account to the exclusion group to bypass every policy.

> **The alert fired for real.** Sign-in attempts by `bg-admin-02` (ResultType `50055` password expired, then `50126` invalid username or password) raised the Severity 0 alert. The KQL result shows `ConditionalAccessStatus = notApplied`. This is consistent with the exclusion, but not proof of it: all attempts failed at the first factor, before Conditional Access is evaluated. The exclusion is proved by What If ([4.6](#46-what-if-prove-the-break-glass-exclusion), screenshot 07). Both alerts were triaged and closed with a comment. Evidence: [screenshot 11](../screenshots/11-kql-break-glass-signins.png) and [screenshot 12](../screenshots/12-break-glass-alert-fired.png).

### 4.2 Authentication methods

**Protection → Authentication methods → Policies** ([screenshot 05](#authentication-methods)):

| Method | Target | Enabled | Why |
|---|---|---|---|
| Passkey (FIDO2) | 1 group | Yes | Phishing-resistant. It is what admins need to satisfy CA003. |
| Microsoft Authenticator | 1 group | Yes | Push notifications with number matching, and passkeys in Authenticator. |
| Temporary Access Pass (TAP) | 1 group | Yes | Time-limited passcode to onboard a new hire or replace a lost phone, then register a passkey. |
| Software OATH tokens | All users | Yes | TOTP codes from an authenticator app, as a fallback. |
| Email OTP | All users | Yes | One-time passcode for external (guest) users. It is not an MFA method for member users. |
| Password | All users | Yes | First factor. |
| SMS | None | **No** | Vulnerable to SIM swapping and phishing. |
| Voice call | None | **No** | Same weakness as SMS. |
| Hardware OATH, certificate-based authentication, Verified ID, QR code | None | No | Not used in this lab. |

> **Why scope methods to one group?** That is how you stage a rollout: enable a method for a pilot group, check registration and sign-ins, then widen the scope.

### 4.3 Turn off security defaults

**Overview → Properties → Manage security defaults → Disabled** → reason *My organization is planning to use Conditional Access*.

> **Why?** Security defaults and Conditional Access cannot run together. Conditional Access is more precise: per user, per app, per device, per location and per risk level.

### 4.4 Named location

**Protection → Conditional Access → Named locations → + Countries location** → `NL-Allowed-Countries` → **Canada**. CA005 uses it as its allowed list.

### 4.5 The 9 Conditional Access policies

**Protection → Conditional Access → + Create new policy.** Settings shared by all 9 policies:

- **Users → Exclude** → `SG-CA-Exclusion-EmergencyAccess`. The user-scoped policies also exclude the *Directory Synchronization Accounts* role, so the Entra Connect sync account is never blocked.
- **Enable policy = Report-only.**
- Naming convention: `CA###-Scope-Apps-Platform-Control`. The scripted JSON templates in [`automation/config/conditional-access/`](../../automation/config/conditional-access/) use the long form of the CA008 and CA009 names. The table lists the real names in the tenant ([screenshot 06](#conditional-access-policies)).

| Policy | Users (include) | Target | Conditions | Grant / session | State |
|---|---|---|---|---|---|
| `CA001-Global-AllApps-AnyPlatform-BlockLegacyAuthentication` | All users | All resources | Client apps: Exchange ActiveSync + Other clients | **Block** | Report-only |
| `CA002-Global-AllApps-AnyPlatform-RequireMFA` | All users | All resources | None | Require MFA | Report-only |
| `CA003-Admins-AllApps-AnyPlatform-RequirePhishingResistantMFA` | Privileged directory roles ¹ | All resources | None | Authentication strength: **Phishing-resistant MFA** | Report-only |
| `CA004-Admins-AllApps-AnyPlatform-SessionControls` | Privileged directory roles ¹ | All resources | None | Session: sign-in frequency **4 h**, persistent browser **Never** | Report-only |
| `CA005-Global-AllApps-AnyPlatform-BlockNonAllowedCountries` | All users | All resources | Locations: include Any, **exclude** `NL-Allowed-Countries` | **Block** | Report-only |
| `CA006-Global-RegisterOrJoinDevice-RequireMFA` | All users | **User action: Register or join devices** | None | Require MFA | Report-only |
| `CA007-Global-AllApps-Windows-RequireCompliantOrHybridJoined` | All users | All resources | Device platforms: Windows | Require **compliant device** OR **Microsoft Entra hybrid joined device** (require one) | Report-only |
| `CA008-HighUserRisk-SecurePasswordChange` (P2) | All users | All resources | User risk: **High** | Require MFA **and** password change (require all); session: sign-in frequency **Every time** | Report-only |
| `CA009-MediumHighSignInRisk-RequireMFA` (P2) | All users | All resources | Sign-in risk: **Medium, High** | Require MFA; session: sign-in frequency **Every time** | Report-only |

¹ Global Administrator, Privileged Role Administrator, Security Administrator, Conditional Access Administrator, Intune Administrator, User Administrator and other privileged roles.

### 4.6 What If: prove the break-glass exclusion

**Conditional Access → Policies → What If** → user = a break-glass account → **What If** → tab **Policies that will not apply** ([screenshot 07](#what-if)):

- 8 policies: reason **Users and groups** (the account is excluded).
- CA006: reason **Cloud apps**. CA006 targets a user action (*Register or join devices*), not cloud apps, so the target is the first reason it does not apply.

### 4.7 Privileged Identity Management (P2)

1. **Users → New user** → `adm.cloudops@<tenant>.onmicrosoft.com`: a cloud-only admin account with **no direct role**.
2. **Identity Governance → Privileged Identity Management → Microsoft Entra roles → Roles** → *Intune Administrator* → **Add assignments** → `adm.cloudops` → type **Eligible**, permanently eligible. Same for *Security Administrator*.
3. **Settings → Global Administrator → Edit** ([screenshot 08](#pim-global-administrator-settings)):

| Setting | Value |
|---|---|
| Activation maximum duration | **2 hours** |
| On activation, require | **Azure MFA** |
| Require justification on activation | **Yes** |
| Require ticket information on activation | No |
| Require approval to activate | **Yes** |
| Approvers | 1 member: the main admin account |

Resulting assignments ([screenshots 09 and 10](#pim-assignments)):

| Account | Role | Assignment | Duration |
|---|---|---|---|
| `adm.cloudops` | Intune Administrator | **Eligible** (must activate) | Permanent eligibility |
| `adm.cloudops` | Security Administrator | **Eligible** (must activate) | Permanent eligibility |
| `bg-admin-01` | Global Administrator | **Active** | Permanent |
| `bg-admin-02` | Global Administrator | **Active** | Permanent |

> **Why?** Just-in-time access. `adm.cloudops` holds no privilege until it activates a role, with MFA and a justification. Global Administrator also needs an approval. Only the break-glass accounts keep standing rights, because they exist for the day nothing else works.

### 4.8 Identity Protection through Conditional Access (P2)

Identity Protection computes a **user risk** (for example leaked credentials) and a **sign-in risk** (for example an anonymous IP address or unfamiliar sign-in properties). Two Conditional Access policies act on these scores:

- **CA008** (user risk High): MFA, then a **secure password change**. Password writeback ([phase 3](03-hybrid-identity.md)) sends the new password back to on-premises AD for synced users.
- **CA009** (sign-in risk Medium or High): MFA challenge.
- Both use sign-in frequency **Every time**, so a risky session cannot reuse an older authentication.

> **Why in Conditional Access, not in the legacy Identity Protection policies?** Microsoft recommends risk-based Conditional Access. You get Report-only mode, exclusions, What If and sign-in log reporting, all in one place.

### 4.9 Identity Secure Score baseline

**Protection → Identity Secure Score** → **57.20 %**, captured before phase 8 ([screenshot 13](#identity-secure-score-baseline)). Open quick wins: block user consent to unverified apps, use least-privileged admin roles, enable self-service password reset (SSPR). The "after" score is part of [phase 8](08-validation-and-demo.md) (⏳ planned).

## Why

### Report-only first

- A policy in **Report-only** is evaluated at every sign-in and its result is logged (`reportOnlySuccess`, `reportOnlyFailure`...). It blocks nobody.
- This shows the impact **before** enforcement: who would be blocked, which apps break, which service accounts were forgotten. The query [`01-ca-report-only-impact.kql`](../../automation/infra/kql/01-ca-report-only-impact.kql) summarizes it per policy.
- Phase 8 switches the main policies to **On** in a planned order, with break-glass still excluded: CA007 only once CL01 is compliant, CA003 only once the admin account has a passkey.
- It works: the evidence review below found 6 real misconfigurations **before** anything was enforced.

### What each policy defends against

MITRE ATT&CK mapping, taken from the JSON templates:

| Policy | Threat |
|---|---|
| CA001 | T1110 Brute force: password spray over legacy protocols, which cannot do MFA |
| CA002 | T1078 Valid accounts: a stolen password alone is not enough |
| CA003 | T1566 Phishing and adversary-in-the-middle token theft against admins |
| CA004 | T1550.004 Web session cookie reuse on admin sessions |
| CA005 | T1078 Valid accounts used from outside the allowed countries |
| CA006 | T1098.005 Device registration by an attacker to gain persistence |
| CA007 | T1078 Valid accounts used from an unmanaged Windows device |
| CA008 | T1078 Leaked credentials (high user risk) |
| CA009 | T1110 / T1539 Risky sign-ins and stolen web session cookies |

## Verify

| Check | How | Result |
|---|---|---|
| 9 policies exist, all Report-only | Conditional Access → Policies | ✅ 9 user-created policies, state Report-only (screenshot 06) |
| Break-glass excluded (simulation) | What If for a break-glass account | ✅ 9 policies under *Policies that will not apply* (screenshot 07) |
| Break-glass sign-ins logged (real attempts) | KQL on `SigninLogs` | ✅ Attempts visible in `SigninLogs` (50055, 50126); `notApplied` is expected for failed first-factor attempts ([screenshot 11](../screenshots/11-kql-break-glass-signins.png)) |
| Break-glass detection works | Azure Monitor → Alerts | ✅ Severity 0 alert fired, triaged, closed with a comment ([screenshot 12](../screenshots/12-break-glass-alert-fired.png)) |
| PIM activation rules | PIM → Settings → Global Administrator | ✅ 2 h, MFA, justification, approval with 1 approver (screenshot 08) |
| No standing privilege for the daily admin | PIM → Assignments | ✅ `adm.cloudops` eligible only; break-glass the only permanent GA (screenshots 09, 10) |
| Report-only impact reviewed per policy | Sign-in logs → *Report-only* tab, or the KQL above | ⏳ Phase 8, before enforcement |
| Enforcement and block demo | Policies switched to On | ⏳ Phase 8 |

## Evidence review: 6 misconfigurations found and fixed

Before publishing, every screenshot was reviewed against the design (2026-12-21). The review caught 6 real issues, all fixed:

| # | What the review showed | Risk | Fix |
|---|---|---|---|
| 1 | CA009 had **no target resources** | The policy could never match a sign-in, so risky sign-ins would not be challenged | Target set to **All resources** |
| 2 | CA006 targeted **All resources** instead of the user action | It duplicated CA002 and did not cover the device registration action it was built for | Target set to user action **Register or join devices** |
| 3 | PIM Global Administrator: approval required, but **no approver** | No defined approval path for the most powerful role | Main admin account added as approver |
| 4 | `adm.cloudops` was missing the **Security Administrator** eligibility | The admin account did not match the design | Eligible assignment added |
| 5 | The 2 break-glass alerts were still **New** | A Severity 0 alert that nobody triages is detection without response | Triaged and **closed with a comment** |
| 6 | The compliance policy required **Device Health Attestation** (BitLocker, Secure Boot, Code Integrity) | Unreliable on virtual machines: devices fail for reasons unrelated to their real security | Set to *Not configured*. Encryption is still required through *System Security → Require encryption* ([phase 5](05-intune.md)). |

**Lesson:** Report-only + What If + evidence review = a safe rollout. These issues were found in a lab, but the same review catches the same issues in production before users are affected.

## Evidence

### Authentication methods

![Authentication methods policies: Passkey, Microsoft Authenticator and Temporary Access Pass enabled for one group, SMS and voice call disabled](../screenshots/05-authentication-methods.png)

### Conditional Access policies

![The 9 user-created Conditional Access policies, all in Report-only state](../screenshots/06-conditional-access-policies.png)

### What If

![What If for a break-glass account: all 9 policies listed under Policies that will not apply, 8 for Users and groups and CA006 for Cloud apps](../screenshots/07-what-if-break-glass-excluded.png)

### PIM Global Administrator settings

![PIM role settings for Global Administrator: 2 hour activation, Azure MFA, justification and approval required, 1 approver](../screenshots/08-pim-global-admin-settings.png)

### PIM assignments

![PIM eligible assignments: adm.cloudops eligible for Intune Administrator and Security Administrator, permanently](../screenshots/09-pim-eligible-admin-roles.png)

![PIM active assignments: Break Glass 01 and Break Glass 02 are permanent active Global Administrators](../screenshots/10-pim-break-glass-permanent.png)

### Identity Secure Score baseline

![Identity Secure Score baseline of 57.20 percent with the open recommendations](../screenshots/13-identity-secure-score-baseline.png)

## Key concepts

- **Report-only vs On.** Report-only evaluates and logs; On enforces. Switch policies in a planned order and keep break-glass excluded.
- **Grant operators.** *Require one of the selected controls* (CA007: compliant **or** hybrid joined) vs *Require all* (CA008: MFA **and** password change). With "require one", a hybrid joined device passes CA007 even before it is compliant. That eases the move for domain-joined fleets; *require compliant device* alone is the stricter option.
- **Authentication strength.** CA003 asks for a *kind* of MFA (passkey / FIDO2, Windows Hello for Business, certificate), not just any MFA.
- **Directory roles and PIM.** A policy that targets directory roles applies to active role holders. An eligible admin is covered once the role is activated.
- **Break-glass rules.** At least 2 accounts, cloud-only, permanent Global Administrator, excluded through a protected group, monitored by an alert. Microsoft's mandatory MFA for admin portals still applies to them, so production break-glass accounts get a FIDO2 security key.
- **User risk vs sign-in risk.** User risk = the account is probably compromised (fix: password change). Sign-in risk = this sign-in is probably not the user (fix: MFA).
- **Security defaults vs Conditional Access.** One or the other. Security defaults are a free baseline; Conditional Access needs Entra ID P1 and gives fine control.

---

[← Phase 3: Hybrid identity](03-hybrid-identity.md) · [Build guide index](README.md) · [Phase 5: Intune →](05-intune.md)
