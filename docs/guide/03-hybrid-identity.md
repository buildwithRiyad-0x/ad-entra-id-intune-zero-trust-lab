[Home](../../README.md) › [Build guide](./README.md) › Phase 3: Hybrid identity

# Phase 3: Hybrid identity with Microsoft Entra Connect Sync

**Status:** ✅ Done · **Built in:** AD Domains and Trusts, ADUC, Microsoft Entra Connect Sync (DC01), Entra admin center, PowerShell

**Skills shown:** hybrid identity design, Entra Connect Sync, Password Hash Sync, OU filtering, hybrid join SCP, troubleshooting (SC-300, MD-102)

## Goal

Synchronize the on-premises staff identities from `corp.zerotrust.internal` to Microsoft Entra ID, keep every admin tier
on-premises only, and publish the **Service Connection Point (SCP)** so domain-joined Windows devices know which tenant to
hybrid join.

## What you build

| Component | Setting | Status |
|---|---|---|
| UPN suffix | `<tenant>.onmicrosoft.com` added to the forest and set on synced users | ✅ |
| Microsoft Entra Connect Sync on DC01 | **Password Hash Sync** + **password writeback** | ✅ |
| OU filtering | `Staff`, `Groups\Security`, `Workstations` synced; `Admin` tier OUs not synced | ✅ |
| User sign-in methods | Seamless SSO, pass-through authentication, federation **disabled on purpose** | ✅ |
| Hybrid join SCP | Created **manually with PowerShell** (the wizard could not authenticate) | ✅ |
| Licensing | Business Premium assigned **directly** to the pilot user (group-based licensing not applied) | ✅ |
| Self-service password reset (SSPR) | Writeback is ready; SSPR is still an open Secure Score quick win | ⏳ Planned |

```mermaid
flowchart LR
    subgraph ONPREM["On-premises AD: corp.zerotrust.internal (DC01)"]
        STAFF["OU Staff (users)"]
        GRP["OU Groups / Security"]
        WKS["OU Workstations (computers)"]
        ADM["OU Admin Tier0-2 (never synced)"]
        SCP["SCP (configuration partition)"]
    end
    STAFF --> SYNC["Entra Connect Sync: PHS + writeback"]
    GRP --> SYNC
    WKS --> SYNC
    SYNC --> ENTRA["Microsoft Entra ID: Zero Trust Lab"]
    SCP -.->|"tenant name + tenant ID"| CL01["Domain-joined CL01"]
    CL01 -.->|"hybrid join, phase 6"| ENTRA
```

## Steps

### 3.1 Add a routable UPN suffix

1. DC01 → **Active Directory Domains and Trusts** → right-click the root → **Properties → UPN Suffixes** → add `<tenant>.onmicrosoft.com`.
2. **ADUC** → each user in `Staff`:
   - *Properties → Account* → UPN suffix **@`<tenant>`.onmicrosoft.com**;
   - *General* → **E-mail** = the same address.
3. Admin tier accounts (`t0-…`, `t2-…`) keep the internal suffix. They are never synchronized.

Quick check on DC01:

```powershell
(Get-ADForest).UPNSuffixes
Get-ADUser -SearchBase "OU=Staff,DC=corp,DC=zerotrust,DC=internal" -Filter * | Select-Object Name, UserPrincipalName
```

**Why:** the UPN is the sign-in name in the cloud. `.internal` is an ICANN-reserved private TLD, so it can never be
verified in Entra ID. Sync would still work (Entra falls back to the `onmicrosoft.com` domain), but the Windows device
uses the on-premises UPN for Intune automatic enrollment, and enrollment fails with **`0x8018002b`**.

### 3.2 Install and configure Entra Connect Sync

1. Entra admin center → **Microsoft Entra Connect → Get started** → download the installer, copy it to DC01.
2. If the sign-in window stays blank: *Server Manager → Local Server → IE Enhanced Security Configuration* = **Off** for administrators.
3. Run the installer → **Customize**:

| Wizard page | Choice | Why |
|---|---|---|
| User sign-in | **Password Hash Synchronization**, single sign-on **unchecked** | No on-premises dependency to sign in; leaked credential detection. Hybrid joined devices get SSO from the PRT. |
| Connect to Microsoft Entra ID | The main cloud-only Global Administrator | Needed once to set up the sync identity in the tenant. |
| Connect your directories | Add directory → **Create new AD account** → enterprise admin (`CORP\Administrator`) | The wizard creates a dedicated AD DS connector account with only the rights it needs. |
| Microsoft Entra sign-in configuration | **Continue without matching all UPN suffixes** | `corp.zerotrust.internal` stays *Not Added*: expected. |
| Domain and OU filtering | **Sync selected**: `Staff`, `Groups\Security`, `Workstations` | Admin tiers never reach the cloud. `Workstations` must be in scope for hybrid join. |
| Optional features | ✅ Password hash synchronization, ✅ **Password writeback** | Password changes and resets made in the cloud are written back to AD. |
| Configure | ✅ Start the synchronization process | |

### 3.3 Verify synchronization

1. **Synchronization Service Manager** (on DC01) → the import, sync and export runs end in *success*.
2. Force a sync when needed:

   ```powershell
   Get-ADSyncScheduler                      # SyncCycleEnabled = True, next run time
   Start-ADSyncSyncCycle -PolicyType Delta  # Initial = full sync after a scope change
   ```

3. Entra admin center → **Microsoft Entra Connect → Connect Sync**: sync enabled, last sync less than 1 hour ago,
   Password Hash Sync enabled, federation / Seamless SSO / pass-through authentication disabled (screenshot 03).
4. Entra admin center → **Users**: the 6 staff users show *On-premises sync = Yes*. The `t0-` / `t2-` admin accounts are
   absent. The 4 cloud-only accounts (2 break-glass, `adm.cloudops`, the main admin) show *No* (screenshot 04).

### 3.4 Hybrid join: publish the SCP

**What the SCP is.** The Service Connection Point is an object in the forest-wide **configuration partition** of AD.
During the *discover* phase of hybrid join, every domain-joined Windows device reads it over LDAP to learn **which
tenant** to register in (`azureADName`) and the **tenant ID** (`azureADId`). Without it, the device does not know where
to register.

**Planned path:** Entra Connect → **Configure → Configure device options → Configure Microsoft Entra hybrid join** →
*Windows 10 or later domain-joined devices* → SCP for the forest, authentication service = Microsoft Entra ID.

**What really happened:** the wizard could not authenticate to Entra ID. The sign-in window returned *"We couldn't sign
you in"*, even with IE Enhanced Security Configuration turned off. Without an SCP, CL01 later failed hybrid join in the
discover phase (`0x801c001d`, *AD Configuration Test: FAIL*; see [troubleshooting](../troubleshooting.md#3-hybrid-join-fails-in-the-discover-phase-scp-missing)).

**Fix:** create the SCP manually with PowerShell, following Microsoft's documented manual procedure.

```powershell
# DC01, elevated PowerShell, Enterprise Admin rights (the configuration partition is forest-wide).
# Tenant ID: Entra admin center > Overview. Never commit the real values.
$tenantName = "<tenant>.onmicrosoft.com"
$tenantId   = "<tenant id>"
$services   = "CN=Services," + (Get-ADRootDSE).configurationNamingContext
$drc        = "CN=Device Registration Configuration,$services"
try { Get-ADObject $drc | Out-Null } catch { New-ADObject -Name "Device Registration Configuration" -Type container -Path $services }
New-ADObject -Name "62a0ff2e-97b9-4513-943f-0d221bd30080" -Type serviceConnectionPoint -Path $drc -OtherAttributes @{keywords = @("azureADName:$tenantName", "azureADId:$tenantId")}
```

`62a0ff2e-97b9-4513-943f-0d221bd30080` is the fixed, well-known name of the SCP object in every forest. It is not a
tenant secret.

Verify the SCP:

```powershell
$configNC = (Get-ADRootDSE).configurationNamingContext
Get-ADObject -LDAPFilter "(keywords=azureADName*)" -SearchBase "CN=Services,$configNC" -Properties keywords |
    Select-Object Name, keywords
# Expected: Name 62a0ff2e-97b9-4513-943f-0d221bd30080, keywords {azureADName:<tenant>.onmicrosoft.com, azureADId:<tenant id>}
```

**Result on the client:** after the SCP was created, `dsregcmd /status` on CL01 showed *AD Configuration*, *DRS
Discovery* and *DRS Connectivity* tests **PASS**. The join then completed in two passes (device certificate → delta sync
→ registration). Details in [phase 6](./06-cl01-hybrid-join-and-intune.md).

### 3.5 Password writeback and SSPR

- **Done:** password writeback is enabled in Entra Connect (optional features, step 3.2).
- **⏳ Planned:** self-service password reset for the staff group (Entra → *Password reset* → scope, *On-premises
  integration* → write back passwords). Secure Score still lists SSPR as an open quick win; it is part of the
  [phase 8](./08-validation-and-demo.md) quick wins.

### 3.6 Licensing: what was planned vs what was done

| Planned in the guide | What really happened |
|---|---|
| Group-based licensing: Business Premium assigned to the synced group `GG-ZT-AllStaff` | **Not applied.** The pilot user (Émilie Roy) had no Intune license, so automatic enrollment failed with `0x80180018` (`MENROLL_E_USERLICENSE`). The license was **assigned directly** to her on 2026-12-22, then enrollment succeeded ([incident](../troubleshooting.md#6-intune-auto-enrollment-fails-silently-no-license)). |

In production I would assign licenses through the synced group: a user added to the group **in AD** receives the
license in the cloud automatically. That is the hybrid joiner / mover / leaver lifecycle.

## Why

| Decision | Reason | Alternative not chosen |
|---|---|---|
| **Entra Connect Sync** on DC01 | The most common deployment in existing hybrid organizations; includes the hybrid join device options. Trade-off: the server becomes **Tier 0** and is hardened as such. | Cloud Sync: lighter agent, good for disconnected forests (mergers). |
| **Password Hash Sync** | Cloud sign-in keeps working if on-premises AD is down; enables leaked credential detection in Identity Protection. | Pass-through authentication (depends on on-premises agents), AD FS federation (heavy infrastructure, Golden SAML target). |
| **No Seamless SSO** | Hybrid joined devices get SSO through the **Primary Refresh Token (PRT)**. Seamless SSO would add a Kerberos computer account whose key must be rotated, for no gain here. | Seamless SSO: useful for domain-joined devices that are *not* hybrid joined. |
| **OU filtering**, admin tiers excluded | An AD compromise must not become a tenant compromise. Cloud privileged roles go only to cloud-only accounts. | Sync everything and filter later: exposes Tier 0 accounts in the cloud. |
| **Password writeback** | Prepares cloud SSPR for synced users. | On-premises password resets by the help desk only. |
| **Manual SCP** | Unblocked hybrid join when the wizard failed, with the exact object the wizard would create. | Client-side registry targeting (controlled pilot without a forest-wide SCP). |

More decisions: [design decisions](../design-decisions.md).

## Verify

| Check | Where / command | Expected | Result |
|---|---|---|---|
| UPN suffix | `(Get-ADForest).UPNSuffixes` | `<tenant>.onmicrosoft.com` listed | ✅ |
| Sync health | Entra admin center → Entra Connect → Connect Sync | Sync enabled, last sync < 1 h, PHS enabled, federation / Seamless SSO / PTA disabled | ✅ Screenshot 03 |
| Sync scope | Entra → Users → *On-premises sync* column | 6 staff users = Yes, 4 cloud-only = No, no `t0-` / `t2-` accounts | ✅ Screenshot 04 |
| SCP | `Get-ADObject -LDAPFilter "(keywords=azureADName*)" ...` | `azureADName` and `azureADId` keywords | ✅ |
| Client discovery | `dsregcmd /status` on CL01 | AD Configuration Test **PASS** | ✅ [Phase 6](./06-cl01-hybrid-join-and-intune.md) |

## Evidence

**Entra Connect Sync health: sync enabled, PHS enabled, federation / Seamless SSO / PTA disabled**

![Entra admin center Connect Sync page: sync status Enabled, last sync less than 1 hour ago, Password Hash Sync Enabled, federation, Seamless single sign-on and pass-through authentication Disabled](../screenshots/03-entra-connect-sync-health.png)

**Synced users (On-premises sync = Yes) vs cloud-only admin and break-glass accounts (No)**

![Entra users list: six staff users with on-premises sync Yes, and the cloud-only admin and break-glass accounts with No; domains blurred](../screenshots/04-synced-users.png)

All screenshots: [evidence gallery](../screenshots/README.md).

## Key concepts

- **UPN vs sAMAccountName:** the UPN (`user@suffix`) is the cloud sign-in name; `CORP\user` only works on-premises.
- **Non-routable suffix:** if the UPN suffix is not a verified domain, the cloud UPN falls back to `@<tenant>.onmicrosoft.com`, but the device still uses the on-premises UPN, so Intune enrollment fails (`0x8018002b`).
- **Password Hash Sync:** syncs a salted, PBKDF2-derived hash of the NT hash, never the password itself, every 2 minutes.
- **PTA vs federation:** PTA validates the password with on-premises agents; federation hands authentication to AD FS. Both add on-premises dependencies.
- **PRT:** issued at Windows sign-in on a joined device, protected by the TPM, used for SSO to Entra apps and to carry the device claim to Conditional Access.
- **Seamless SSO:** Kerberos-based SSO for domain-joined devices that are not hybrid joined. Not needed when devices are hybrid joined.
- **Source of authority:** synced objects are mastered in AD. Edit them on-premises, not in the cloud. `ms-DS-ConsistencyGuid` (source anchor) links the two objects.
- **Sync cycle:** delta every 30 minutes by default; `Start-ADSyncSyncCycle -PolicyType Delta` forces one, `Initial` after a scope change.
- **Entra Connect is Tier 0:** its AD connector account holds directory replication rights for PHS, so the server is protected like a domain controller.
- **SCP:** forest-wide object read over LDAP in the *discover* phase. Keywords `azureADName` and `azureADId`.
- **Managed-domain hybrid join:** the device writes a certificate to its AD computer object → Entra Connect syncs it → the device completes registration. The computer OU must be in the sync scope.
- **Group-based licensing:** needs Entra ID P1 (included in Business Premium); users also need a usage location.

---

[← Phase 2: Azure monitoring and governance](./02-azure-monitoring.md) · [Build guide index](./README.md) · [Phase 4: Zero Trust access →](./04-zero-trust-access.md)
