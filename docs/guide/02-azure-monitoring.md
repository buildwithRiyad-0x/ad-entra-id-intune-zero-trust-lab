[Home](../../README.md) › [Build guide](./README.md) › Phase 2: Azure monitoring and governance

# Phase 2: Azure monitoring and governance

**Status:** ✅ Done · **Built in:** Azure portal, Microsoft Entra admin center, Log Analytics, Azure Monitor · **Skills shown:** Azure governance (Policy, locks, budgets), Log Analytics and KQL, log search alerts, alert triage (AZ-104, SC-300, SC-200 basics)

> Built by hand in the portals. The same resources also exist as an ARM template in
> [`automation/infra/azuredeploy.json`](../../automation/infra/azuredeploy.json). That template is a scripted bonus: it passes
> ARM validation in CI but has **not** been deployed to the tenant, and some names differ from the manual build.

## Goal

Send Microsoft Entra ID identity logs to a Log Analytics workspace that is governed (data stays in Canada, cannot be
deleted by mistake, costs are capped) and get a **Severity 0 alert** whenever an emergency access (break-glass) account
is used.

This phase comes early on purpose: Entra logs take time to start flowing, so they are ready by the time Conditional
Access ([phase 4](./04-zero-trust-access.md)) and the Windows client ([phase 6](./06-cl01-hybrid-join-and-intune.md)) produce sign-ins.

## What you build

| Resource | Name | Key setting | Status |
|---|---|---|---|
| Resource group | `rg-zt-lab-monitoring` | Canada Central, tag `project = hybrid-zero-trust-lab` | ✅ |
| Log Analytics workspace | `law-zt-lab` | Daily cap **1 GB** | ✅ |
| Azure Policy assignment | *Allowed locations* | Canada Central, Canada East, scope = the resource group | ✅ |
| Resource lock | `lock-law-cannotdelete` | Type **Delete** on the workspace | ✅ |
| Budget | Monthly cost budget | Email alerts at 80 % and 100 % | ✅ |
| Entra diagnostic setting | → `law-zt-lab` | Audit, sign-in (all types) and risk logs | ✅ |
| Action group | `ag-zt-breakglass` | Email notification | ✅ |
| Log search alert rule | `alert-breakglass-signin` | **Severity 0**, any break-glass sign-in | ✅ Fired for real, triaged, closed |

```mermaid
flowchart LR
    A["Entra ID sign-in and audit logs"] -->|"Diagnostic settings"| B["Log Analytics: law-zt-lab"]
    B -->|"KQL, every 5 min"| C["Alert rule: alert-breakglass-signin (Sev 0)"]
    C --> D["Action group: ag-zt-breakglass (email)"]
    D --> E["Admin triages, closes with a comment"]
```

## Steps

### 2.1 Resource group

1. Azure portal → **Resource groups → Create**.
2. Name `rg-zt-lab-monitoring`, region **Canada Central**.
3. *Tags* tab: `project = hybrid-zero-trust-lab`.

### 2.2 Log Analytics workspace and daily cap

1. **Log Analytics workspaces → Create** → `law-zt-lab`, resource group `rg-zt-lab-monitoring`, region Canada Central.
2. Open the workspace → **Usage and estimated costs → Daily cap** → **1 GB/day**.

### 2.3 Governance: policy, lock, budget

1. **Azure Policy → Assignments → Assign policy**
   - Scope: `rg-zt-lab-monitoring`.
   - Definition: built-in **Allowed locations**.
   - Parameter: *Canada Central*, *Canada East*.
2. Workspace → **Locks → Add** → `lock-law-cannotdelete`, lock type **Delete**.
3. **Cost Management → Budgets → Add** → small monthly amount (the [original French guide](../fr/guide-etape-par-etape.md) uses $10), email alerts at **80 %** and **100 %**.

### 2.4 Send Entra logs to the workspace

1. Entra admin center → **Monitoring & health → Diagnostic settings → + Add diagnostic setting**.
2. Select the categories:
   - `AuditLogs`, `SignInLogs`
   - `NonInteractiveUserSignInLogs`, `ServicePrincipalSignInLogs`, `ManagedIdentitySignInLogs`
   - Risk logs: `RiskyUsers`, `UserRiskEvents` (Entra ID P2)
3. Destination: **Send to Log Analytics workspace** → `law-zt-lab`.

### 2.5 Break-glass alert: action group and Severity 0 rule

The two break-glass accounts (`bg-admin-01`, `bg-admin-02`) are created in [phase 4](./04-zero-trust-access.md).
Any use of them must page someone.

1. **Monitor → Alerts → Action groups → Create** → `ag-zt-breakglass`, notification type **Email** to the admin mailbox.
2. **Monitor → Alerts → Create → Alert rule**, scope = `law-zt-lab`:

   | Setting | Value |
   |---|---|
   | Signal | Custom log search |
   | Query | `SigninLogs \| where UserPrincipalName startswith "bg-admin"` |
   | Measure / aggregation | Table rows, Count |
   | Threshold | Greater than **0** |
   | Evaluation frequency | Every 5 minutes |
   | Severity | **0 - Critical** |
   | Action group | `ag-zt-breakglass` |
   | Rule name | `alert-breakglass-signin` |

3. The rule matches **every** attempt, successful or failed. A failed password guess on a break-glass account is as
   important as a successful sign-in.

### 2.6 Triage the alert

1. **Monitor → Alerts** → open the fired alert → read the matching rows (account, app, result code, IP).
2. Decide: explained activity (for example a planned test sign-in) or a real incident (reset the credentials,
   review `AuditLogs`, escalate).
3. **Change user response → Closed**, with a comment that records the decision.

> During the evidence review on 2026-12-21, both alerts were still in the *New* state. They were triaged and closed
> with a comment (fix #5 of the [6 misconfigurations](./04-zero-trust-access.md#evidence-review-6-misconfigurations-found-and-fixed) found before enforcement). An alert
> that nobody closes is noise, not monitoring.

## Why

| Decision | Reason |
|---|---|
| Workspace in **Canada Central** + *Allowed locations* policy | Data residency in Canada, enforced by the policy rather than only documented. Canada Central is in Ontario: under Quebec's Law 25, communicating personal information outside Quebec requires an assessment, so a stricter design could allow Canada East only (see [DD-12](../design-decisions.md#dd-12-monitoring-in-canada-governed-and-capped)). |
| **1 GB daily cap** | Keeps a lab workspace cheap and predictable. |
| **Delete lock** | Security logs cannot be removed by mistake, even by an Owner, without first removing the lock. |
| **Budget** with alerts | Cost visibility before the bill arrives. |
| **Diagnostic settings** to Log Analytics | Entra keeps sign-in logs for a limited time. Exporting them allows KQL, alerting and longer retention. |
| **Sev 0** alert on break-glass accounts | These accounts are excluded from Conditional Access and hold permanent Global Administrator. Their only safeguard is that every use is seen and explained. |
| Action group separate from the rule | One notification target, reused by future rules (Conditional Access changes, risky sign-ins). |

## Verify

Run this query in `law-zt-lab` → **Logs**:

```kql
SigninLogs
| where UserPrincipalName startswith "bg-admin"
| extend Account = tostring(split(UserPrincipalName, "@")[0])
| project TimeGenerated, Account, AppDisplayName, ResultType, ResultDescription, ConditionalAccessStatus
| order by TimeGenerated desc
```

The `extend` keeps only the part before `@`, so the result shows no tenant domain. This makes it safe to publish as
evidence.

**Result:** 4 sign-in attempts by `bg-admin-02` to the Azure portal (screenshot 11).

| Signal | Meaning | What it proves |
|---|---|---|
| `ResultType` **50126** (3 rows) | Invalid username or password | Failed attempts reach the workspace and trigger the alert. Password guessing against a break-glass account would be seen. |
| `ResultType` **50055** (1 row) | Password expired | The account needed a password change. Lesson: test break-glass accounts on a schedule, so they work on the day they are needed. |
| `ConditionalAccessStatus` = **`notApplied`** | No Conditional Access policy applied | Consistent with the exclusion of break-glass accounts from every CA policy. |
| 2 alerts, **Sev 0 - Critical**, *Fired*, user response **Closed** (screenshot 12) | Detection chain works end to end | Entra → diagnostic setting → workspace → alert rule → action group → triage. |

> **Interview nuance.** `notApplied` on its own is weak proof: Conditional Access is evaluated after the first factor
> (a wrong password never reaches it), and Report-only policies never change this field. The exclusion is proved by
> the **What If** result in [phase 4](./04-zero-trust-access.md) (screenshot 07). After enforcement, a successful
> break-glass sign-in whose *Conditional Access* tab lists every policy as *Not applied* completes the proof.

## Evidence

**Log Analytics: break-glass sign-in attempts (50126, 50055, CA `notApplied`)**

![KQL query in law-zt-lab showing bg-admin-02 sign-in attempts with result codes 50126 and 50055 and Conditional Access status notApplied](../screenshots/11-kql-break-glass-signins.png)

**Azure Monitor: the Severity 0 break-glass alert fired twice, both closed after triage**

![Azure Monitor alerts list showing two alert-breakglass-signin alerts, severity 0 Critical, condition Fired, user response Closed](../screenshots/12-break-glass-alert-fired.png)

All screenshots: [evidence gallery](../screenshots/README.md).

## KQL library

Nine more queries are ready to paste into the workspace, in [`automation/infra/kql/`](../../automation/infra/kql/):

| File | Purpose |
|---|---|
| [`01-ca-report-only-impact.kql`](../../automation/infra/kql/01-ca-report-only-impact.kql) | Who would be blocked or challenged if the Report-only CA policies were turned On |
| [`02-legacy-authentication.kql`](../../automation/infra/kql/02-legacy-authentication.kql) | Legacy authentication attempts (cannot do MFA) |
| [`03-password-spray.kql`](../../automation/infra/kql/03-password-spray.kql) | One IP failing against many accounts (MITRE ATT&CK T1110.003) |
| [`04-breakglass-signins.kql`](../../automation/infra/kql/04-breakglass-signins.kql) | Every emergency access sign-in, with IP and location |
| [`05-privileged-role-changes.kql`](../../automation/infra/kql/05-privileged-role-changes.kql) | Direct and PIM role assignments (T1098.003) |
| [`06-risky-signins.kql`](../../automation/infra/kql/06-risky-signins.kql) | Medium and high risk sign-ins and what CA did (P2) |
| [`07-device-code-flow.kql`](../../automation/infra/kql/07-device-code-flow.kql) | Device code flow sign-ins (phishing hunting) |
| [`08-sign-ins-by-device-trust.kql`](../../automation/infra/kql/08-sign-ins-by-device-trust.kql) | Share of sign-ins from compliant or hybrid joined devices |
| [`09-intune-compliance.kql`](../../automation/infra/kql/09-intune-compliance.kql) | Intune compliance state by OS (needs the Intune diagnostic setting from [phase 5](./05-intune.md)) |

The scripted `04-breakglass-signins.kql` uses the `ea-breakglass` prefix of the automation naming. The manual build
names the accounts `bg-admin-01/02`, so adjust the prefix before running it.

## Key concepts

- **Log Analytics workspace:** the store behind Azure Monitor logs. Data lands in tables (`SigninLogs`, `AuditLogs`) and is queried with KQL.
- **Daily cap:** when it is reached, ingestion stops until the next reset. Fine for a lab; in production, alert on the cap instead of silently losing security logs.
- **Azure Policy vs RBAC:** RBAC controls *who* can act; Policy controls *what* can be deployed. *Allowed locations* uses the Deny effect and does not cover the location of the resource group itself or `global` resources.
- **Resource locks:** `CanNotDelete` blocks deletion, `ReadOnly` blocks changes. Locks apply to everyone, including Owners.
- **Budgets** alert, they do not stop spending.
- **Diagnostic settings:** the only way to stream Entra logs to Log Analytics, a storage account or an event hub. Exporting sign-in logs requires Entra ID P1 or P2.
- **Log search alert:** a KQL query + an evaluation frequency + a threshold. The **action group** decides who is notified and how.
- **Severity 0** is *Critical*, the highest level in Azure Monitor.
- **Break-glass monitoring:** Microsoft recommends alerting on every sign-in of an emergency access account, successful or not.
- **Sign-in error codes:** 50126 = invalid username or password, 50055 = password expired, 50053 = account locked (smart lockout).
- **Conditional Access timing:** CA is evaluated after the first factor. A failed password attempt shows `notApplied`, whatever the policies are.

---

[← Phase 1: On-premises Active Directory](./01-active-directory.md) · [Build guide index](./README.md) · [Phase 3: Hybrid identity →](./03-hybrid-identity.md)
