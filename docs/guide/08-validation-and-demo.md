[Home](../../README.md) › [Build guide](README.md) › Phase 8: Validation and demo

# Phase 8: Enforcement, demo and final evidence

> **Status: ⏳ Planned. Nothing on this page has been done yet.**
>
> This page is the plan for the last phase. Today, all 9 Conditional Access policies are in **Report-only**: they are evaluated and logged, but they block no one.
> Results and screenshots will be added here once the phase runs. Until then, every item below is a plan, not a result.

## Goal

Switch the main Conditional Access policies from Report-only to **On** without locking anyone out, then prove with a live demo that only a trusted device gets in:
the **unmanaged host PC** is blocked by CA007, and **CL01** (hybrid joined and compliant) is allowed.

## Entry criteria

| Criterion | Current state |
|---|---|
| CL01 is *Compliant* in Intune | 🔄 [Phase 6](06-cl01-hybrid-join-and-intune.md), BitLocker re-encryption in progress |
| Break-glass accounts are excluded from every policy | ✅ Proven with What If ([screenshot 07](../screenshots/07-what-if-break-glass-excluded.png)) |
| A break-glass sign-in raises an alert | ✅ The Sev 0 alert fired for real ([screenshot 12](../screenshots/12-break-glass-alert-fired.png)) |
| Passkey registered on every admin account targeted by CA003 | ⏳ To confirm before wave 5 |
| Report-only impact reviewed (8.3) | ⏳ |

## Steps

### 8.1 Take snapshots
- VMware: snapshot **DC01** and **CL01** before any policy is switched on.
- Rollback on the cloud side is simple: set the policy back to Report-only (see 8.8).

### 8.2 Confirm security defaults are off
- Entra admin center → **Overview → Properties → Manage security defaults** → must show **Disabled** (set in [phase 4](04-zero-trust-access.md)).
- Security defaults and Conditional Access cannot be used together.

### 8.3 Review the Report-only impact
- Entra admin center → **Monitoring & health → Sign-in logs** → open a sign-in → **Report-only** tab: what each policy *would* have done.
- In Log Analytics (`law-zt-lab`), run [`01-ca-report-only-impact.kql`](../../automation/infra/kql/01-ca-report-only-impact.kql). A `reportOnlyFailure` result means the user would have been blocked or challenged. The output lists user names: blur them before any screenshot.
- **What If** for the pilot user Émilie Roy on Windows, and for a break-glass account (expected: no policy applies).

### 8.4 Switch policies to On, in waves

Rules for every wave:
- The exclusion group `SG-CA-Exclusion-EmergencyAccess` stays excluded from every policy.
- One wave at a time. After each wave, sign in as the pilot user (Émilie Roy) and check the sign-in log before moving on.
- Keep a break-glass account ready. Using it fires the Sev 0 alert, which is then triaged and closed with a comment.
- In production, each wave first targets a pilot group, then all users.

| Wave | Policies | Switch on only when | What breaks if rushed |
|---|---|---|---|
| 1 | `CA001` block legacy authentication · `CA002` require MFA · `CA006` require MFA to register or join devices | Pilot users have an MFA method registered | Legacy clients stop working, users without MFA are prompted to register |
| 2 | `CA005` block non-allowed countries | No user or admin signs in through a VPN exit outside Canada | Travel and foreign VPN sign-ins are blocked |
| 3 | `CA007` require compliant or hybrid-joined device (Windows) | CL01 is **Compliant**. CL01 already meets the *hybrid joined* control, but the demo should show the full posture | Every unmanaged Windows PC is blocked (see the note below) |
| 4 | `CA008` high user risk · `CA009` medium/high sign-in risk (P2) | Users are registered for MFA. Synced users can change their password thanks to password writeback | A risky user who cannot complete MFA is blocked |
| 5 | `CA003` phishing-resistant MFA for admins · `CA004` admin session controls | A passkey is registered on every admin account in scope. **Until then, CA003 stays Report-only** | Admin lockout |

> **Note on CA007:** it also applies to the admin account on the unmanaged host PC. Plan: do admin work from a compliant device during the demo, or return CA007 to Report-only afterwards. Break-glass accounts are never used for routine administration.

### 8.5 The demo

| | Unmanaged host PC | CL01 |
|---|---|---|
| Device state | Not joined, not enrolled | Hybrid joined, enrolled in Intune, compliant |
| How | Private browser window → `https://myapps.microsoft.com` as Émilie Roy | Microsoft Edge, signed in to Windows as `CORP\emilie.roy` → same URL |
| Expected result | **Blocked by CA007**: "You can't get there from here" | **Access granted**, single sign-on through the PRT |

Microsoft Edge passes the device identity to Entra ID natively. Other browsers need extra configuration, so the demo uses Edge.

### 8.6 Read the sign-in log Conditional Access tab

Entra admin center → **Monitoring & health → Sign-in logs** → filter on Émilie Roy → open each sign-in:

| Tab | Expected on the host PC | Expected on CL01 |
|---|---|---|
| **Basic info** | Failure, error code **53000** (device not in the required state) | Success |
| **Device info** | Not joined to the tenant, not compliant, not managed | Hybrid joined, compliant, managed |
| **Conditional Access** | `CA007` = **Failure** | `CA007` = **Success** |

Each policy in the Conditional Access tab shows *Success*, *Failure* or *Not applied*, and clicking it shows which condition matched and which control was required.
For a fleet-wide view, [`08-sign-ins-by-device-trust.kql`](../../automation/infra/kql/08-sign-ins-by-device-trust.kql) counts sign-ins by trust type, compliance and management state.

### 8.7 Secure Score quick wins
- Baseline: **Identity Secure Score 57.20 %**, taken before this phase ([screenshot 13](../screenshots/13-identity-secure-score-baseline.png)).
- Planned quick wins from the open recommendations: **block user consent to unverified apps**, **use least-privileged administrative roles**, **enable self-service password reset (SSPR)**.
- Capture the "after" score once it refreshes (it does not update instantly). No target number is set in advance.

### 8.8 Rollback plan
- If a policy locks users out: sign in with a break-glass account → set the policy back to **Report-only** → fix it → retry the wave.
- The break-glass sign-in fires the Sev 0 alert by design: triage it and close it with a comment, as was done for the earlier break-glass alerts (alert rule: [phase 2](02-azure-monitoring.md)).

## Why

| Choice | Reason |
|---|---|
| Report-only first, then waves | Impact is visible in the logs before anyone is blocked. The evidence review of phase 4 already caught 6 real misconfigurations before enforcement ([troubleshooting](../troubleshooting.md#8-evidence-review-catches-6-misconfigurations-before-enforcement)) |
| Break-glass excluded and monitored | A broken policy can never lock out the whole tenant, and any use of those accounts is detected |
| Admin policies last | Phishing-resistant MFA without a registered passkey means an admin lockout |
| Demo on two devices, same user | Proves the decision is based on the **device**, not the password |

## Verify / Evidence checklist

All planned. None of these screenshots exist yet.

| Planned evidence | Status |
|---|---|
| CL01 *Compliant* in Intune, all settings green | ⏳ |
| LAPS password and BitLocker recovery key escrowed in Entra ID (values blurred) | ⏳ |
| CA block on the unmanaged host PC ("You can't get there from here") | ⏳ |
| Sign-in log, Conditional Access tab | ⏳ |
| Identity Secure Score after the quick wins | ⏳ |

When captured, they will be added to the [evidence gallery](../screenshots/README.md), with tenant domain, IDs and secrets redacted.

## Key concepts

| Concept | In one sentence |
|---|---|
| **Report-only** | The policy is evaluated and logged for every sign-in but never enforced: a safe way to measure impact |
| **Require one of the selected controls** | CA007 grants access if the device is compliant **or** hybrid joined |
| **Device claims** | On a hybrid-joined device, the PRT carries the device identity, so Conditional Access can check join type and compliance |
| **Error 53000** | Sign-in blocked because the device does not meet the device state that Conditional Access requires |
| **Break-glass accounts** | Cloud-only emergency accounts, excluded from Conditional Access and monitored by an alert |
| **Identity Secure Score** | Microsoft's measure of the identity security posture, with prioritized recommendations |

---

[← Phase 6: CL01 hybrid join and Intune](06-cl01-hybrid-join-and-intune.md) · [Build guide index](README.md) · [Troubleshooting →](../troubleshooting.md)

*Phase 7 (cloud-only Windows 11 device CL02) is ✂️ descoped, so this guide goes from phase 6 straight to phase 8.*
