[Home](../../README.md) › [Build guide](README.md) › Phase 1: Active Directory

# Phase 1: On-premises Active Directory (DC01)

**Status:** ✅ Done · **Machine:** DC01 (Windows Server 2022) · **Built in:** Server Manager, Active Directory Users and Computers (ADUC), Active Directory Administrative Center (ADAC), DNS Manager, Group Policy Management (GPMC), by hand · **Skills shown:** AD DS, OU design, tiered administration, AGDLP, FGPP, Group Policy · **Evidence:** [screenshots 01, 02](#evidence)

## Goal

Build an on-premises Active Directory that is ready to sync to Microsoft Entra ID: a tiered admin model, least-privilege delegation, hardened admin accounts, and two GPOs that prepare workstations for Intune.

## What you build

| Item | Value |
|---|---|
| Forest / domain | `corp.zerotrust.internal` (NetBIOS `CORP`), functional level Windows Server 2016 |
| DC01 | Static IP `192.168.214.10/24`, AD DS + DNS |
| OU model | `Admin` (Tier0 / Tier1 / Tier2), `Groups`, `Staff`, `Servers`, `Workstations\Windows11`, `Disabled` |
| Admin accounts | `t0-alavoie` (Tier 0), `t2-ogagne` (Tier 2), separate from daily accounts, never synced to the cloud |
| Groups | `GG-ZT-AllStaff`, `GG-ZT-Intune-Pilot`, `GG-T0-Admins`, `GG-T2-Helpdesk`, `DL-ZT-FS-Finances-RW` |
| Hardening | AD Recycle Bin, Protected Users, `FGPP-Tier0-Admins`, domain minimum password length 14, help desk delegation |
| GPOs on `Workstations` | `GPO-Workstations-MDM-AutoEnrollment` (link order 1), `GPO-Workstations-Hardening` (link order 2) |

> Built by hand in the consoles. A scripted version exists in [`automation/scripts/01-OnPrem/`](../../automation/scripts/01-OnPrem/) as a bonus: it passes offline CI but has not been run end to end, and its OU names differ slightly from the hand-built lab.

## 1.1 Name, network and time zone

**Steps:** Server Manager → **Local Server**
- **Time zone** → *(UTC-05:00) Eastern Time*.
- **Ethernet0** → Properties → **Internet Protocol Version 4** → IP `192.168.214.10`, mask `255.255.255.0`, gateway `192.168.214.2`, preferred DNS `192.168.214.2` (temporary, until the DNS role exists).
- **Computer name** → Change → `DC01` → restart.

**Why:** A domain controller is also the domain's DNS server, so its address must never change. `192.168.214.2` is the VMware NAT gateway (VMnet8) that provides internet access. Correct time matters: by default Kerberos rejects tickets when clocks differ by more than 5 minutes.

**Verify:** `hostname`, `Get-NetIPConfiguration`, `Get-TimeZone`.

## 1.2 Install AD DS and create the forest

**Steps:**
1. Server Manager → **Manage → Add Roles and Features** → **Active Directory Domain Services** (include management tools) → Install.
2. Notification flag → **Promote this server to a domain controller** → **Add a new forest** → root domain `corp.zerotrust.internal`.
3. Forest and domain functional levels **Windows Server 2016**, **DNS server** ticked, DSRM password = passphrase of 16+ characters.
4. NetBIOS name `CORP` → Install (automatic restart) → sign in as `CORP\Administrator`.

**Why:**
- `.internal` is the top-level domain ICANN reserved in 2024 for private networks. It replaces the old `.local` habit (`.local` collides with multicast DNS).
- `.internal` is not routable on the internet, so users get a routable UPN suffix in [phase 3](03-hybrid-identity.md). This mirrors a real enterprise migration case.
- Windows Server 2016 is the highest functional level a Windows Server 2022 DC offers.
- The DSRM password is the offline recovery key of the DC: treat it as a Tier 0 secret.

**Verify:**
```powershell
Get-ADDomain | Select-Object DNSRoot, NetBIOSName, DomainMode
Get-ADForest | Select-Object ForestMode
dcdiag /q    # prints errors only; no output means no failed test
```

## 1.3 DNS

**Steps:**
- **Tools → DNS** → right-click **DC01 → Properties → Forwarders → Edit** → `192.168.214.2` and `1.1.1.1`.
- Network adapter → preferred DNS `192.168.214.10`, alternate `127.0.0.1`.

**Why:** The DC answers for the AD zone, including the SRV records that clients use to find a domain controller, and forwards every other query. Domain members must use the DC as their DNS server: a public resolver cannot see `_ldap._tcp.dc._msdcs` records, and domain join fails ([phase 6](06-cl01-hybrid-join-and-intune.md) points CL01 to `192.168.214.10`).

**Verify:**
```powershell
Get-DnsServerForwarder
Resolve-DnsName -Type SRV _ldap._tcp.dc._msdcs.corp.zerotrust.internal
Resolve-DnsName learn.microsoft.com    # external names resolve through the forwarders
```

## 1.4 OU structure (tiered model)

**Steps:** ADUC → right-click `corp.zerotrust.internal` → **New → Organizational Unit**. Keep *Protect container from accidental deletion* ticked.

```text
corp.zerotrust.internal
├── Admin
│   ├── Tier0          (Accounts, Groups)
│   ├── Tier1          (Accounts, Groups)
│   └── Tier2          (Accounts, Groups)
├── Groups             (Resource, Security)
├── Staff              (Direction, Finances, Security, TI)
├── Servers
├── Workstations
│   └── Windows11
└── Disabled
```

Department OUs use French names: *Direction* = management, *TI* = IT. The default `Users` and `Computers` containers stay untouched.

**Why:**

| Tier | Controls | Admin account |
|---|---|---|
| Tier 0 | Active Directory, domain controllers, Entra Connect | `t0-alavoie` |
| Tier 1 | Servers | OU ready, no account needed yet |
| Tier 2 | Workstations and help desk | `t2-ogagne` |

- A compromised Tier 2 account must never lead to Tier 0. Higher-tier credentials are never used on lower-tier machines.
- Separate OUs let GPOs, delegation and Entra Connect OU filtering target each layer. The `Admin` OU is **not synchronized** to the cloud ([phase 3](03-hybrid-identity.md)).
- GPOs cannot be linked to the default `Computers` or `Users` containers (they are containers, not OUs). This is why CL01 is moved to `Workstations\Windows11` in phase 6.

**Verify:** see [Figure 1](#evidence).
```powershell
Get-ADOrganizationalUnit -Filter * | Sort-Object DistinguishedName | Select-Object DistinguishedName
# Returns nothing when every OU is protected from accidental deletion
Get-ADOrganizationalUnit -Filter * -Properties ProtectedFromAccidentalDeletion |
    Where-Object { -not $_.ProtectedFromAccidentalDeletion }
```

## 1.5 Users

**Steps:** In each department OU → right-click → **New → User**. Then **Properties**: *General* → **Office**; *Organization* → **Department** and **Job title**. All users are fictitious; examples:

| Name | Logon name | OU | Pilot group |
|---|---|---|---|
| Isabelle Tremblay | `isabelle.tremblay` | `Staff\Direction` | Yes |
| Émilie Roy | `emilie.roy` | `Staff\Finances` | Yes (CL01 primary user) |
| Catherine Morin | `catherine.morin` | `Staff\Finances` | No |
| Alexandre Lavoie | `alexandre.lavoie` | `Staff\TI` | Yes |
| Olivier Gagné | `olivier.gagne` | `Staff\TI` | Yes |
| Philippe Pelletier | `philippe.pelletier` | `Staff\Security` | Yes |

**Why:** These attributes sync to Entra ID, where they drive dynamic groups, search and reports. Clean source data on premises means clean data in the cloud.

**Verify:**
```powershell
Get-ADUser -Filter * -SearchBase "OU=Staff,DC=corp,DC=zerotrust,DC=internal" -Properties Department, Title |
    Select-Object Name, Department, Title
```

## 1.6 Separate admin accounts

**Steps:**
- `Admin\Tier0\Accounts` → **New → User** `t0-alavoie` (display name *ADM T0 - Alexandre Lavoie*).
- `Admin\Tier2\Accounts` → **New → User** `t2-ogagne`.
- `t0-alavoie` → *Properties → Account* → tick **Account is sensitive and cannot be delegated**.

**Why:** Email and web browsing happen with the daily account, administration with the admin account. A phished daily account does not give admin rights. The *sensitive* flag stops Kerberos from delegating this account's credentials to any service.

**Verify:** `Get-ADUser t0-alavoie -Properties AccountNotDelegated | Select-Object Name, AccountNotDelegated` → `True`.

## 1.7 Groups and AGDLP

**Steps:** **New → Group** in the OUs below.

| OU | Group | Scope / type | Members |
|---|---|---|---|
| `Groups\Security` | `GG-ZT-AllStaff` | Global / Security | All staff users |
| `Groups\Security` | `GG-ZT-Intune-Pilot` | Global / Security | Pilot users |
| `Admin\Tier0\Groups` | `GG-T0-Admins` | Global / Security | `t0-alavoie`; the group itself is a member of **Domain Admins** |
| `Admin\Tier2\Groups` | `GG-T2-Helpdesk` | Global / Security | `t2-ogagne` |
| `Groups\Resource` | `DL-ZT-FS-Finances-RW` | Domain local / Security | `GG-ZT-AllStaff` (AGDLP example) |

**Why:** **AGDLP** = **A**ccounts go into **G**lobal groups, global groups go into **D**omain **L**ocal groups, and only the DL group receives **P**ermissions on the resource. Permissions are set once; people move between global groups. The `GG-ZT-*` groups are synced in phase 3 and target Intune policies in [phase 5](05-intune.md).

**Verify:**
```powershell
Get-ADGroupMember DL-ZT-FS-Finances-RW | Select-Object Name, objectClass   # GG-ZT-AllStaff, group
Get-ADGroupMember "Domain Admins" | Select-Object Name                     # includes GG-T0-Admins
```

## 1.8 Help desk delegation

**Steps:** ADUC → right-click the `Staff` OU → **Delegate Control** → add `GG-T2-Helpdesk` → task **Reset user passwords and force password change at next logon** → Finish.

**Why:** Least privilege: the help desk resets passwords without being Domain Admins. The delegation is scoped to `Staff`, so admin accounts in `Admin` stay out of reach. Members of protected groups such as Domain Admins are also covered by AdminSDHolder, which resets their permissions every 60 minutes by default.

**Verify:** ADUC → **View → Advanced Features** → `Staff` → Properties → **Security → Advanced** → entries for `GG-T2-Helpdesk` (*Reset password*, descendant User objects). Functional test: as `t2-ogagne`, reset a `Staff` user's password (allowed), then try `t0-alavoie` (denied).

## 1.9 AD hardening

**Steps:**

| Control | Where | Setting |
|---|---|---|
| AD Recycle Bin | ADAC → `corp (local)` → Tasks pane | **Enable Recycle Bin** (cannot be undone) |
| Protected Users | ADUC → `Users` container → **Protected Users** | Add `t0-alavoie` |
| Fine-grained password policy | ADAC → `corp (local)` → `System` → **Password Settings Container** → New → Password Settings | `FGPP-Tier0-Admins`, precedence **10**, minimum length **20**, lockout after **5** failed attempts, *Directly Applies To* `GG-T0-Admins` |
| Domain password policy | GPMC → `Default Domain Policy` → Edit → Computer Configuration → Policies → Windows Settings → Security Settings → Account Policies → Password Policy | **Minimum password length = 14** |

**Why:**
- **Recycle Bin:** restores a deleted object with all its attributes, including group memberships, without an authoritative restore from backup.
- **Protected Users:** members cannot use NTLM, Kerberos delegation, DES or RC4 pre-authentication, or cached credentials, and their TGT lasts 4 hours. This limits pass-the-hash and credential theft. Use it for human admin accounts only, never for service or computer accounts.
- **FGPP:** a domain has a single password policy (from the domain-level GPO). FGPP applies stricter rules to one group only; the lowest precedence number wins.

**Verify:**
```powershell
Get-ADOptionalFeature -Filter "Name -eq 'Recycle Bin Feature'" | Select-Object Name, EnabledScopes   # EnabledScopes not empty
Get-ADGroupMember "Protected Users" | Select-Object Name
Get-ADFineGrainedPasswordPolicy FGPP-Tier0-Admins |
    Select-Object Name, Precedence, MinPasswordLength, LockoutThreshold, AppliesTo
Get-ADUserResultantPasswordPolicy t0-alavoie            # returns FGPP-Tier0-Admins
(Get-ADDefaultDomainPasswordPolicy).MinPasswordLength   # 14
```

## 1.10 GPOs that prepare Intune

**Steps:** GPMC → right-click the `Workstations` OU → **Create a GPO in this domain, and Link it here**. All paths start at *Computer Configuration → Policies → Administrative Templates*.

| Link order | GPO | Path | Setting |
|---|---|---|---|
| 1 | `GPO-Workstations-MDM-AutoEnrollment` | Windows Components → MDM | **Enable automatic MDM enrollment using default Microsoft Entra credentials** = Enabled, **Select Credential Type to Use** = **User Credential** |
| 2 | `GPO-Workstations-Hardening` | Network → DNS Client | **Turn off multicast name resolution** = Enabled |
| 2 | `GPO-Workstations-Hardening` | Windows Components → Windows PowerShell | **Turn on PowerShell Script Block Logging** = Enabled |

Both GPOs are linked to `Workstations` and inherited by `Workstations\Windows11`.

**Why:**
- **MDM auto-enrollment:** once a device is hybrid joined ([phase 6](06-cl01-hybrid-join-and-intune.md)), a scheduled task enrolls it in Intune with the signed-in user's Entra credentials, with no user action. *User Credential* means the user needs an Intune license: exactly what broke during enrollment (see [troubleshooting](../troubleshooting.md#6-intune-auto-enrollment-fails-silently-no-license)).
- **LLMNR off:** when DNS fails, Windows falls back to LLMNR broadcasts. An attacker running Responder answers them and captures NTLMv2 hashes (MITRE ATT&CK **T1557.001**). Turning LLMNR off removes that vector.
- **Script Block Logging:** records the content of executed PowerShell script blocks, including de-obfuscated code, as **event 4104** in `Microsoft-Windows-PowerShell/Operational`, for detection and forensics.

**Verify:**
```powershell
# DC01: both links on the Workstations OU, order 1 and 2
(Get-GPInheritance -Target "OU=Workstations,DC=corp,DC=zerotrust,DC=internal").GpoLinks |
    Select-Object Order, DisplayName, Enabled
# CL01 (after phase 6), elevated:
gpresult /r /scope computer                                                               # both GPOs applied
Get-ItemProperty "HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient" | Select-Object EnableMulticast   # 0
Get-WinEvent -LogName "Microsoft-Windows-PowerShell/Operational" -FilterXPath "*[System[EventID=4104]]" -MaxEvents 3
```

Optional: right-click each GPO → **Save Report** for Intune Group Policy analytics (that Intune step is ✂️ descoped). Take a VM snapshot at this milestone.

## Evidence

![ADUC showing the tiered OU tree of corp.zerotrust.internal](../screenshots/01-ad-tiered-ou-structure.png)

*Figure 1: ADUC, tiered OU tree: `Admin` (Tier0, Tier1, Tier2), `Groups` (Resource, Security), `Staff` (Direction, Finances, Security, TI), `Servers`, `Workstations\Windows11`, `Disabled`. CL01 sits in `Workstations\Windows11` after the phase 6 domain join.*

![GPMC showing two GPOs linked to the Workstations OU](../screenshots/02-gpo-linked-to-workstations.png)

*Figure 2: GPMC, `Workstations` OU: `GPO-Workstations-MDM-AutoEnrollment` (link order 1) and `GPO-Workstations-Hardening` (link order 2), links enabled, GPOs enabled, not enforced.*

All screenshots: [evidence gallery](../screenshots/README.md).

## Key concepts

- **Tiering:** separate admin accounts and OUs by what they control (Tier 0 identity, Tier 1 servers, Tier 2 workstations) so that one compromised workstation cannot reach the domain controllers.
- **AGDLP:** accounts → global groups → domain local groups → permissions; you change membership, never resource ACLs.
- **Password policy scope:** only the domain-level GPO sets the password policy for domain accounts; a GPO linked to an OU cannot. FGPP (password settings objects) is the only way to give one group stricter rules.
- **Protected Users vs "sensitive and cannot be delegated":** the flag blocks Kerberos delegation of one account; Protected Users also removes NTLM, RC4/DES, cached credentials and long-lived TGTs.
- **LLMNR poisoning (T1557.001):** name-resolution fallback lets Responder capture NTLMv2 hashes; disable LLMNR by GPO and log PowerShell (event 4104) to detect what runs next.

**Not done in this lab, next steps in production:** disable NetBIOS name resolution (NBT-NS, the second Responder vector), use privileged access workstations for Tier 0, and forward event 4104 to a SIEM.

---

[← Build guide index](README.md) · [Phase 2: Azure monitoring and governance →](02-azure-monitoring.md)
