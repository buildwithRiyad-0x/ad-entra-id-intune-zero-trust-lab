[Home](../../README.md) › [Build guide](README.md) › Phase 6: CL01 hybrid join and Intune

# Phase 6: CL01, from domain join to hybrid join to Intune

> **Status: 🔄 In progress (almost done)**
>
> | ✅ Done (2026-12-21/22) | 🔄 Remaining |
> |---|---|
> | Windows 11 VM built, DNS pointed to DC01, domain joined, renamed `CL01`, moved to `Workstations\Windows11` | BitLocker re-encryption with **XTS-AES 256**, then CL01 shows **Compliant** |
> | **Microsoft Entra hybrid joined** (`dsregcmd` + Entra admin center) | Proof that the **LAPS password** and the **BitLocker recovery key** are escrowed in Entra ID |
> | **Enrolled in Intune** through the GPO: *Managed by = Intune*, *Ownership = Corporate*, primary user Émilie Roy | `manage-bde -status` output showing XTS-AES 256 and protection on |
> | Compliance: **8 of 9** settings compliant | |

## Goal

Take a fresh Windows 11 VM and turn it into a corporate device that is joined to Active Directory, registered in Microsoft Entra ID (hybrid join), managed by Intune and evaluated for compliance.
This device is the "trusted device" that Conditional Access policy CA007 will require in [phase 8](08-validation-and-demo.md).

| Item | Value |
|---|---|
| VM | CL01, Windows 11 Pro 26H2 (build 26300), UEFI + Secure Boot + vTPM, 4 vCPU, 4 GB RAM, 65 GB disk, NAT network |
| Domain | `corp.zerotrust.internal` (NetBIOS `CORP`), DC01 = 192.168.214.10 |
| Target OU | `Workstations\Windows11` (GPOs linked, synchronized by Entra Connect) |
| Pilot user | Émilie Roy (`CORP\emilie.roy`), synced, UPN suffix `<tenant>.onmicrosoft.com` |
| Depends on | [Phase 1](01-active-directory.md) (OUs, GPOs) · [Phase 3](03-hybrid-identity.md) (sync, SCP) · [Phase 5](05-intune.md) (compliance, BitLocker, LAPS) |

## Steps

### 6.1 Build the VM

In VMware Workstation Pro 17: **File → New Virtual Machine → Custom → I will install the operating system later → Windows 11 x64**.

- Firmware **UEFI** with **Secure Boot**.
- Encryption: **Only the files needed to support a TPM**. This adds the **vTPM** that Windows 11 requires.
- 4 vCPU, 4 GB RAM, 65 GB disk, **NAT** network (same network as DC01).
- **Turn off *Accelerate 3D graphics*** (VM settings → Display) before the first boot.
- Leave *Virtualize Intel VT-x/EPT* unchecked: the host runs virtualization-based security and the VM would not start.
- Install Windows 11 with a local administrator account, disconnect the ISO, install VMware Tools, take a snapshot.

> **Lesson learned:** the first install hung on a black screen for about 3 hours. The VMware log showed `DXGI_ERROR_DEVICE_REMOVED` from the host GPU renderer while 3D acceleration was on, and disk activity proved the guest was still alive. Powering off, disabling 3D acceleration and disconnecting the ISO fixed it. See [Troubleshooting: CL01 setup black screen](../troubleshooting.md#1-cl01-setup-stuck-on-a-black-screen).

### 6.2 Point DNS to DC01

- **Settings → Network & internet → Ethernet → DNS server assignment → Edit → Manual → IPv4** → preferred DNS `192.168.214.10`.
- Verify name resolution:

```powershell
nslookup corp.zerotrust.internal      # must answer from 192.168.214.10
```

> **Why:** a domain join finds a domain controller through DNS. A public resolver does not know `corp.zerotrust.internal`, so the join would fail because no domain controller can be located.

### 6.3 Join the domain, then rename

- **Settings → System → About → Domain or workgroup → Change** → *Member of: Domain* `corp.zerotrust.internal` → domain credentials → restart.
- Rename the computer to `CL01` from an **elevated** PowerShell window:

```powershell
# Run as administrator. Renaming a domain member also renames its AD computer object.
Rename-Computer -NewName "CL01" -DomainCredential (Get-Credential) -Restart
```

> **Lesson learned:** the first attempt returned **"Access denied"** while logged on as a local admin. The console was not elevated, so UAC gave it a filtered token. Re-running it in an elevated terminal worked. See [Troubleshooting: Rename-Computer access denied](../troubleshooting.md#2-rename-computer-returns-access-denied).

### 6.4 Move CL01 to `Workstations\Windows11`

- On DC01, **Active Directory Users and Computers** → `Computers` container → right-click `CL01` → **Move** → `Workstations\Windows11`.
  PowerShell equivalent:

```powershell
Get-ADComputer CL01 | Move-ADObject -TargetPath "OU=Windows11,OU=Workstations,DC=corp,DC=zerotrust,DC=internal"
```

- On CL01: `gpupdate /force`, then restart.

> **Why move it?** The default `Computers` container is not an OU: no GPO can be linked to it, and it is outside the Entra Connect OU filter.
> In `Workstations\Windows11`, CL01 receives `GPO-Workstations-MDM-AutoEnrollment` and `GPO-Workstations-Hardening`, and Entra Connect synchronizes its computer object.
> Without that sync, a hybrid join in a managed domain can never complete. Evidence: CL01 in the OU tree, [screenshot 01](../screenshots/01-ad-tiered-ou-structure.png).

### 6.5 Hybrid join, step by step

The tenant uses **Password Hash Sync** (a *managed* domain, no AD FS). In a managed domain, the hybrid join takes **two passes**: the device writes a certificate to AD, Entra Connect syncs it, then the device completes its registration.

```mermaid
sequenceDiagram
    autonumber
    participant CL as CL01 (Windows 11)
    participant AD as AD DS (DC01)
    participant SYNC as Entra Connect Sync (DC01)
    participant ENTRA as Microsoft Entra ID
    actor USER as Émilie Roy
    CL->>AD: Read the SCP (tenant name and tenant ID)
    CL->>CL: Generate a TPM-backed key pair and a self-signed certificate
    CL->>AD: Write the certificate to its computer object (userCertificate)
    Note over CL,ENTRA: End of pass 1. Error 0x801c03f3 is expected until the sync runs.
    SYNC->>AD: Delta sync reads CL01 (Workstations OU is in scope)
    SYNC->>ENTRA: Export the device object with its userCertificate
    CL->>ENTRA: Automatic-Device-Join runs again and authenticates with the key
    ENTRA-->>CL: Registration complete (Microsoft Entra hybrid joined)
    USER->>CL: Windows sign-in
    CL->>ENTRA: Request a Primary Refresh Token (user and device)
    ENTRA-->>CL: PRT issued (SSO and device claims for Conditional Access)
```

What I ran, in order:

1. **On CL01**, sign in as `CORP\emilie.roy` and check the state:

   ```powershell
   dsregcmd /status
   ```

2. **First failure, discover phase.** `dsregcmd` showed *AD Configuration Test: FAIL [0x80070002]*, *Error Phase: discover*, *Client ErrorCode 0x801c001d*: the client could not read the **SCP**. The Entra Connect *Configure device options* wizard could not sign in, so I created the SCP manually with PowerShell, following Microsoft's documented procedure (code in [phase 3](03-hybrid-identity.md#34-hybrid-join-publish-the-scp)). After that, *AD Configuration*, *DRS Discovery* and *DRS Connectivity* tests: **PASS**. See [Troubleshooting: hybrid join discover phase](../troubleshooting.md#3-hybrid-join-fails-in-the-discover-phase-scp-missing).

3. **Second failure, join phase:** `0x801c03f3`, server sub-code `error_missing_device`. This is expected in a managed domain until Entra Connect exports the computer object (see [Troubleshooting: join phase](../troubleshooting.md#4-hybrid-join-fails-in-the-join-phase-device-object-not-found)). Check that the certificate is on the AD object (DC01):

   ```powershell
   Get-ADComputer CL01 -Properties userCertificate    # userCertificate must not be empty
   ```

4. **Force a delta sync** (DC01):

   ```powershell
   Start-ADSyncSyncCycle -PolicyType Delta
   ```

5. **Trigger the join task again** (CL01, elevated):

   ```powershell
   schtasks /run /tn "\Microsoft\Windows\Workplace Join\Automatic-Device-Join"
   ```

6. **Sign out and sign in again.** `AzureAdPrt` was still `NO` right after the join, because Émilie had signed in before the device finished registering. The PRT is issued at Windows sign-in, so a new sign-in fixed it. See [Troubleshooting: AzureAdPrt = NO](../troubleshooting.md#5-no-primary-refresh-token-after-the-join).

7. **Final check** (the exact command behind [screenshot 15](../screenshots/15-cl01-hybrid-join-dsregcmd.png)):

   ```powershell
   dsregcmd /status | Select-String "AzureAdJoined", "DomainJoined", "TpmProtected", "DeviceAuthStatus", "AzureAdPrt :"
   ```

   The pattern `"AzureAdPrt :"` includes the space and colon so it does not also match `AzureAdPrtUpdateTime` and similar lines.

| Field | Result | What it proves |
|---|---|---|
| `AzureAdJoined` | YES | The device is registered in Microsoft Entra ID |
| `DomainJoined` | YES | The device is an AD domain member. Both YES = hybrid joined |
| `TpmProtected` | YES | The device private key lives in the TPM and cannot be exported |
| `DeviceAuthStatus` | SUCCESS | The device can authenticate to Entra ID (object exists and is enabled) |
| `AzureAdPrt` | YES | The signed-in user holds a PRT: cloud SSO, and device claims that Conditional Access can evaluate |

Where to look when it fails: Event Viewer → **Applications and Services Logs → Microsoft → Windows → User Device Registration → Admin**.

### 6.6 Intune auto-enrollment through the GPO

`GPO-Workstations-MDM-AutoEnrollment` (credential type **User Credential**) creates a scheduled task under `\Microsoft\Windows\EnterpriseMgmt\` that enrolls the device with the signed-in user's Entra credentials. It needs four things:

| Prerequisite | State on CL01 |
|---|---|
| Device hybrid joined | ✅ (6.5) |
| User has a PRT (`AzureAdPrt : YES`) | ✅ (6.5, after sign-out/sign-in) |
| User in the MDM user scope (scope = **All**) | ✅ ([phase 5](05-intune.md)) |
| User has an **Intune license** | ❌ at first, then ✅ |

**What happened:** enrollment failed silently. Nothing in the UI said why. The troubleshooting chain, from the policy down to the error code:

| # | Command / place | What it showed |
|---|---|---|
| 1 | `gpresult /r /scope computer` | The auto-enrollment GPO is applied to CL01 |
| 2 | `schtasks /query /v /fo LIST` (find the task under `\Microsoft\Windows\EnterpriseMgmt\`) | The enrollment task exists and has run |
| 3 | Event Viewer → **Microsoft → Windows → DeviceManagement-Enterprise-Diagnostics-Provider → Admin** | No event **75** (auto-enrollment succeeded) and no event **76** (auto-enrollment failed) |
| 4 | The task's *Last Result* in the step 2 output | `-2145910760` = `0x80180018` = **MENROLL_E_USERLICENSE**: the user has no Intune license |

```powershell
'{0:X8}' -f -2145910760    # converts the signed task result to hex: 80180018
Get-WinEvent -LogName "Microsoft-Windows-DeviceManagement-Enterprise-Diagnostics-Provider/Admin" |
    Where-Object Id -in 75, 76 | Select-Object -First 5 TimeCreated, Id, Message
```

**Root cause and fix:** group-based licensing had not been applied, so Émilie had no license. I assigned Microsoft 365 Business Premium (which includes Intune) **directly** to her account, re-ran the enrollment task, and CL01 enrolled. The GPO task disappears once enrollment succeeds. In production, I would assign the license through the synced group so that every new hire gets it automatically. See [Troubleshooting: Intune auto-enrollment silently failed](../troubleshooting.md#6-intune-auto-enrollment-fails-silently-no-license).

- **Settings → Accounts → Access work or school**: the work account is connected and shows an **Info** button (MDM).
- Intune admin center → **Devices → Windows → CL01**: *Managed by = Intune*, *Ownership = Corporate*, *Primary user = Émilie Roy*.

### 6.7 Compliance: 8 of 9, and the encryption issue

Intune admin center → **Devices → Windows → CL01 → Device compliance → `CP-Win11-Baseline`** (policy settings: [screenshot 14](../screenshots/14-intune-compliance-policy.png)).

| Setting | Status |
|---|---|
| Firewall, antivirus, antispyware, Microsoft Defender Antimalware, real-time protection, security intelligence up to date, minimum OS version (10.0.26100.0; CL01 runs build 26300), TPM | ✅ 8 compliant |
| Encryption of data storage on device | 🔄 *Error, Remediation failed* |

**Diagnosis** (CL01, elevated):

```powershell
manage-bde -status C:
```

It showed **Encryption Method: XTS-AES 128**, **Protection Off**, **no key protectors**.

**Root cause:** Windows 11 (24H2 and later) **automatic device encryption** had already encrypted the disk during setup, before any Intune policy arrived. BitLocker cannot change the cipher of a volume that is already encrypted, so `ES-BitLocker-Win11` (XTS-AES 256, TPM protector, key backed up to Entra ID) could not apply.

**Fix (🔄 in progress):**

```powershell
manage-bde -off C:          # decrypt; repeat 'manage-bde -status C:' until "Fully Decrypted"
```

Then sync the device (**Settings → Accounts → Access work or school → Info → Sync**, or **Sync** in Intune) and let the BitLocker policy re-encrypt silently with XTS-AES 256 and escrow the recovery key in Entra ID.

> **Production lesson:** use **Windows Autopilot with the Enrollment Status Page**, so the BitLocker policy is in place before the disk is encrypted and before the user reaches the desktop. See [Troubleshooting: compliance error on encryption](../troubleshooting.md#7-compliance-error-on-encryption-wrong-bitlocker-cipher).

### 6.8 Remaining proof steps (🔄)

- [ ] `manage-bde -status C:` → expected: *XTS-AES 256*, *Protection On*, key protectors *TPM* and *Numerical Password*.
- [ ] Intune → CL01 → **Compliant**, all 9 settings green.
- [ ] Entra admin center → **Devices → BitLocker keys** → CL01 recovery key present (blur the value).
- [ ] Entra admin center → **Devices → Local administrator password recovery** → CL01 → **Show local administrator password** (blur the value). On CL01, `Invoke-LapsPolicyProcessing` forces a LAPS cycle if nothing is there yet.
- [ ] Optional remote action: Intune → CL01 → **Rotate local admin password**.

> Never publish a recovery key or a LAPS password, even from a lab. Screenshots show that the secret exists, with the value blurred.

## Why

| Decision | Reason |
|---|---|
| vTPM + UEFI + Secure Boot | Windows 11 requirements. The TPM also protects the device key (`TpmProtected : YES`) and will hold the BitLocker protector |
| Move CL01 out of `Computers` | GPOs cannot be linked to the default container, and the Entra Connect OU filter includes `Workstations`, not that container |
| Managed hybrid join (PHS, no AD FS, no Seamless SSO) | No on-premises dependency for sign-in. Hybrid-joined devices get SSO from the PRT ([design decisions](../design-decisions.md)) |
| SCP created with PowerShell | The Entra Connect wizard could not authenticate. The manual SCP is Microsoft's documented alternative and gives the same result |
| GPO auto-enrollment with *User Credential* | Enrolls an existing domain-joined fleet without touching each PC, using the user's PRT and license |
| License assigned directly to the pilot user | Unblocked enrollment quickly. In production: group-based licensing on the synced group |
| Decrypt and re-encrypt instead of accepting XTS-AES 128 | The policy requires XTS-AES 256 and a key escrowed in Entra ID. A volume with protection off and no protectors is not protected |

## Verify

| Check | Command / place | Result |
|---|---|---|
| DNS | `nslookup corp.zerotrust.internal` | ✅ Answers from DC01 |
| OU | ADUC → `Workstations\Windows11` | ✅ CL01 present |
| Hybrid join | `dsregcmd /status` | ✅ AzureAdJoined, DomainJoined, TpmProtected YES, DeviceAuthStatus SUCCESS, AzureAdPrt YES |
| Entra device | Entra → Devices → All devices | ✅ CL01, *Microsoft Entra hybrid joined*, registered 12/22/2026 |
| Intune | Intune → Devices → Windows | ✅ Managed by Intune, Corporate, primary user Émilie Roy |
| Compliance | Intune → CL01 → Device compliance | 🔄 8 of 9 (encryption pending) |
| BitLocker | `manage-bde -status C:` | 🔄 Re-encryption with XTS-AES 256 |
| Escrow | Entra → BitLocker keys / Local administrator password recovery | 🔄 Not captured yet |

## Evidence

**`dsregcmd /status` on CL01:** AzureAdJoined, DomainJoined and TpmProtected YES, DeviceAuthStatus SUCCESS, AzureAdPrt YES.

![dsregcmd /status filtered output on CL01](../screenshots/15-cl01-hybrid-join-dsregcmd.png)

**Entra admin center → Devices:** CL01, join type *Microsoft Entra hybrid joined*, registered 12/22/2026. The MDM column shows *None* because this was captured before the Intune enrollment was fixed (6.6).

![CL01 listed as Microsoft Entra hybrid joined in the Entra admin center](../screenshots/16-cl01-entra-hybrid-joined.png)

| Planned evidence | Status |
|---|---|
| CL01 *Compliant* in Intune, all settings green | ⏳ |
| LAPS password and BitLocker recovery key escrowed in Entra ID (values blurred) | ⏳ |

All screenshots: [evidence gallery](../screenshots/README.md).
Bonus: the scripted version includes a client evidence collector, [`Get-ClientEvidence.ps1`](../../automation/scripts/03-Intune/Get-ClientEvidence.ps1). It is part of the [automation](../../automation/README.md) bonus, which passes offline CI but has not been run end to end on a tenant.

## Key concepts

| Concept | In one sentence |
|---|---|
| **SCP** (Service Connection Point) | AD object in the configuration partition that tells domain-joined devices which Entra tenant to register with |
| **Managed hybrid join** | Without federation, the device writes a certificate to `userCertificate`, Entra Connect syncs it, then the device completes registration (two passes) |
| **Automatic-Device-Join** | Scheduled task under `\Microsoft\Windows\Workplace Join\` that performs the hybrid join. It runs at user sign-in and can be started manually |
| **PRT** (Primary Refresh Token) | Token issued at Windows sign-in to a registered device. It gives cloud SSO and carries the device identity that Conditional Access checks |
| **TPM-protected device key** | The device's private key is generated and kept in the TPM, so the device identity cannot be copied to another machine |
| **MDM auto-enrollment (GPO)** | Group Policy that creates a scheduled task to enroll the device in Intune with the user's Entra credentials |
| **0x80180018** | `MENROLL_E_USERLICENSE`: the enrolling user has no Intune license |
| **Automatic device encryption** | Windows 11 can encrypt the OS disk during setup (here XTS-AES 128) with protection off until a recovery key is backed up |
| **Windows LAPS (Entra)** | A unique, rotated local administrator password per device, stored in Entra ID, which blocks lateral movement with a shared password |

---

[← Phase 5: Intune](05-intune.md) · [Build guide index](README.md) · [Phase 8: Validation and demo →](08-validation-and-demo.md)

*Phase 7 (cloud-only Windows 11 device CL02, Entra joined) is ✂️ descoped to keep the lab focused, so the guide goes from phase 6 to phase 8.*
