# Zero Trust Lab: Active Directory · Microsoft Entra ID · Intune

🇫🇷 [Version française](README.md)

**Status:** 🚧 in progress — steps 1 to 4 of 8 completed (see [Progress](#progress)).

---

## In 30 seconds

I built, **on my own and entirely by hand**, a miniature version of a company's IT environment:
a server that manages employee accounts on premises (**Active Directory**), connected to Microsoft's cloud (**Microsoft Entra ID**).

I then secured it with the **Zero Trust** approach ("never trust, always verify"):
nobody is trusted by default, and every sign-in is checked: **who** is signing in, **from which device**, **from where**, and with **what level of risk**.

**The real-world problems this lab addresses:**

| Business risk | What I implemented |
|---|---|
| One stolen password is enough to get in | Multifactor authentication (MFA) and Conditional Access rules |
| Phishing of administrators | Phishing-resistant passkeys; SMS disabled |
| Administrator accounts that are always all-powerful | **Temporary** admin rights, requested and approved (PIM) |
| An attack goes unnoticed | Centralized logs and an **automatic alert**, tested |
| A bad rule locks everyone out | Emergency accounts and rules tested in **simulation mode** before enforcement |

**Keywords:** Active Directory · Group Policy · DNS · Microsoft Entra ID · Entra Connect · Conditional Access · MFA · PIM · Identity Protection ·
Azure (Log Analytics, KQL, Azure Policy) · Microsoft Intune *(in progress)* · PowerShell · VMware

---

## Progress

| Step | Scope | Status |
|---|---|---|
| 1 | On-premises **Active Directory**: accounts, groups, organizational units, Group Policy | ✅ Done |
| 2 | **Azure monitoring**: centralized logs, governance rules, budget | ✅ Done |
| 3 | **Hybrid identity**: Active Directory synchronized to the cloud (Entra Connect) | ✅ Done |
| 4 | **Zero Trust**: MFA, Conditional Access, just-in-time admin rights (PIM), alerts | ✅ Done |
| 5 | **Intune**: workstation management and compliance | 🚧 In progress |
| 6 | **Windows 11** workstation joined to both the domain and the cloud (hybrid join) | ⏳ Planned |
| 7 | *(Bonus)* Cloud-only Windows 11 workstation | ⏳ Planned |
| 8 | Rule enforcement, demo and final evidence | ⏳ Planned |

---

## How it is built

```mermaid
flowchart LR
  subgraph SITE["On premises (VMware)"]
    DC01["DC01 - Windows Server 2022<br/>Active Directory, DNS, GPO<br/>Entra Connect"]
    CL01["CL01 - Windows 11<br/>(planned)"]:::planned
  end
  subgraph CLOUD["Microsoft cloud"]
    ENTRA["Microsoft Entra ID<br/>MFA, Conditional Access, PIM"]
    INTUNE["Microsoft Intune<br/>(in progress)"]:::planned
    LAW["Azure Log Analytics<br/>logs, KQL, alerts"]
  end
  DC01 -->|syncs accounts and groups| ENTRA
  ENTRA -->|sign-in and audit logs| LAW
  CL01 -.->|hybrid join| ENTRA
  CL01 -.->|enrollment| INTUNE
  INTUNE -.->|compliance status| ENTRA
  classDef planned stroke-dasharray: 5 5
```

*Solid lines: in place. Dashed lines: planned.*

### What I built

| Area | Done | Why it matters |
|---|---|---|
| **Active Directory** | `corp.zerotrust.internal` forest, organizational units per department, **tiered administration model** (Tier 0/1/2), AGDLP groups, password reset delegated to the help desk, stronger password policy for admins (FGPP), *Protected Users* group, AD Recycle Bin, Group Policy (automatic Intune enrollment, LLMNR disabled, PowerShell logging) | Most companies still run Active Directory. The tiered model limits the damage when an account is stolen. |
| **Hybrid identity** | Entra Connect Sync with password hash synchronization and password writeback, **OU filtering** (accounts that control AD are never sent to the cloud), routable sign-in suffix (UPN) | One identity for the employee, everywhere. If the cloud is compromised, the attacker cannot move back to the domain. |
| **Zero Trust** | 2 emergency (*break-glass*) accounts excluded from the rules, **exclusion proven** with the *What If* tool; Authenticator, FIDO2 passkeys and Temporary Access Pass, SMS disabled; **9 Conditional Access policies** in simulation mode; **PIM**: *Global Administrator* limited to 2 h, with MFA, justification and approval; Identity Protection | Access is checked at every sign-in, and no administrator keeps standing privileges. |
| **Monitoring and governance** | Log Analytics workspace, Entra ID logs streamed automatically, **KQL** queries, **alert on every emergency-account sign-in attempt** (tested and fired), Azure Policy (Canadian regions only), delete lock, budget | Blocking is not enough: we **detect** and we **prove**. |

### Key decisions

- **Test before enforcing.** The 9 Conditional Access policies were first deployed in *report-only* mode: they are evaluated and logged without blocking anyone.
- **What you remove in protection, you make up for in detection.** Emergency accounts bypass the rules, so every sign-in attempt raises an alert.
- **Accounts that control Active Directory never go to the cloud.** OU filtering keeps them on premises.
- **Zero standing administrators.** Sensitive roles are *eligible*: they are activated when needed, for a limited time.

Full rationale (in French): [docs/02-choix-techniques.md](docs/02-choix-techniques.md)

---

## Evidence

Screenshots are added step by step in [docs/captures](docs/captures/README.md).

---

## Learn more

| Document | Audience | Content |
|---|---|---|
| [Step-by-step guide](docs/01-guide-etape-par-etape.md) *(French)* | Technician | Every lab step: where to click, what to enter, why, how to check |
| [Technical decisions](docs/02-choix-techniques.md) *(French)* | Manager, technician | Each decision: context, choice, reason, rejected alternative |
| [MD-102 and AZ-104 mapping](docs/03-certifications-md102-az104.md) | Technical recruiter | How the lab maps to Microsoft certification skills |
| [Scripted version](automation/README.md) *(French)* | Technician | Bonus: the same lab automated with PowerShell and Microsoft Graph |

## Repository layout

```
README.md             ← you are here
docs/                 ← guide, technical decisions, certifications, screenshots
automation/           ← scripted version (PowerShell, Azure templates, KQL queries, tests)
```

---

## About

**Riyad Trii** — Microsoft identity and endpoint administrator: Entra ID, Intune, Active Directory, Azure, PowerShell.
Experience in a hybrid environment in the public sector.

<!-- LinkedIn: add the profile link here -->

> Lab environment with fictitious users. No real employer or customer data. Not affiliated with Microsoft.
