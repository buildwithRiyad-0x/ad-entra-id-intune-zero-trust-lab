[← Back to README](../README.md) · [Build guide](guide/README.md) · [Evidence gallery](screenshots/README.md) · [Design decisions](design-decisions.md)

# Troubleshooting: real incidents from the lab

Every incident on this page really happened while I built the lab. The error codes and messages come from the real output, and nothing was staged. Tenant names, device IDs and accounts are replaced with placeholders.

**Why this page matters.** A lab that only shows the happy path proves I can follow a procedure. This page shows what I do when something breaks: I capture the exact error, find the layer that failed, prove the cause before changing anything, then write down what I would do differently in production. Device registration, MDM auto-enrollment and BitLocker are the same failure points an endpoint or identity team handles in a hybrid environment.

**Method used for every incident**

1. Capture the exact symptom: message, error code, phase.
2. Locate the layer: hypervisor, Windows, Active Directory, Entra Connect, Entra ID, Intune, licensing.
3. Prove the cause with a command or a log **before** changing anything.
4. Change one thing, test again, record the result.

**Skills shown here:** reading `dsregcmd` diagnostics · Service Connection Point (SCP) and the managed-domain hybrid join flow · Entra Connect sync · Primary Refresh Token (PRT) · GPO-based MDM auto-enrollment internals · decoding HRESULTs · Intune licensing · BitLocker and automatic device encryption · Conditional Access and PIM configuration review.

---

## Summary

**Most relevant for identity and endpoint roles:** incidents [3](#3-hybrid-join-fails-in-the-discover-phase-scp-missing) to [8](#8-evidence-review-catches-6-misconfigurations-before-enforcement). Incidents 1 and 2 are lab-infrastructure issues.

| # | Symptom | Root cause | Fix | Area | Status |
|---|---|---|---|---|---|
| [1](#1-cl01-setup-stuck-on-a-black-screen) | CL01 setup stuck on a black screen for about 3 h | Host GPU renderer failure (`DXGI_ERROR_DEVICE_REMOVED`) with *Accelerate 3D graphics* on | Power off, disable 3D acceleration, disconnect the ISO | VMware / lab infrastructure | ✅ Resolved |
| [2](#2-rename-computer-returns-access-denied) | `Rename-Computer` returns *Access denied* for a local admin | Console not elevated (UAC filtered token) | Re-run in an elevated terminal | Windows / UAC | ✅ Resolved |
| [3](#3-hybrid-join-fails-in-the-discover-phase-scp-missing) | Hybrid join fails: *Error Phase: discover*, `0x801c001d` | No readable SCP in AD (the Entra Connect device options wizard could not sign in) | SCP created manually with PowerShell (Microsoft's documented procedure) | Active Directory / device registration | ✅ Resolved |
| [4](#4-hybrid-join-fails-in-the-join-phase-device-object-not-found) | Hybrid join fails: *Error Phase: join*, `0x801c03f3`, `error_missing_device` | Managed domain: no device object in Entra until Entra Connect exports the computer with its `userCertificate` | Check the certificate, delta sync, run `Automatic-Device-Join` again | Entra Connect / hybrid join | ✅ Resolved |
| [5](#5-no-primary-refresh-token-after-the-join) | `AzureAdPrt : NO` after a successful join | The user signed in before registration finished; the PRT is issued at Windows sign-in | Sign out and sign in again | Entra ID / SSO | ✅ Resolved |
| [6](#6-intune-auto-enrollment-fails-silently-no-license) | Intune auto-enrollment fails with no visible error | Task result `-2145910760` = `0x80180018` (`MENROLL_E_USERLICENSE`): the user had no Intune license | Assign the license, run the enrollment task again | Intune / licensing | ✅ Resolved |
| [7](#7-compliance-error-on-encryption-wrong-bitlocker-cipher) | Compliance *Error* on encryption, *Remediation failed* | Automatic device encryption used XTS-AES 128 before the XTS-AES 256 policy arrived; the cipher cannot change in place | Decrypt, let Intune re-encrypt with XTS-AES 256 and escrow the key | Intune / BitLocker | 🔄 In progress |
| [8](#8-evidence-review-catches-6-misconfigurations-before-enforcement) | 6 misconfigurations found while reviewing evidence | Configuration mistakes in Conditional Access, PIM, alert handling and compliance | Each one fixed before any policy was enforced | Entra ID / Azure Monitor / Intune | ✅ Resolved |

---

## Hybrid join and Intune enrollment: troubleshooting chain

Incidents 3 to 6 are links of one chain. Each step depends on the one before it, so I check them in this order and stop at the first failure.

```mermaid
flowchart TD
    A(["CL01 not hybrid joined<br/>or not enrolled in Intune"]) --> B{"SCP readable?<br/>dsregcmd: AD Configuration Test"}
    B -->|"FAIL 0x801c001d"| B1["Incident 3<br/>Create the SCP<br/>Entra Connect wizard or PowerShell"]
    B1 --> B
    B -->|PASS| C{"userCertificate on the AD object<br/>and exported by Entra Connect?"}
    C -->|"No: error_missing_device"| C1["Incident 4<br/>Check OU sync scope, delta sync,<br/>run Automatic-Device-Join again"]
    C1 --> D
    C -->|Yes| D{"Registered?<br/>AzureAdJoined YES<br/>DeviceAuthStatus SUCCESS"}
    D -->|No| D1["Read Error Phase and error codes<br/>in dsregcmd Diagnostic Data"]
    D1 --> B
    D -->|Yes| E{"PRT issued?<br/>AzureAdPrt YES"}
    E -->|No| E1["Incident 5<br/>Sign out and sign in again"]
    E1 --> E
    E -->|Yes| F{"GPO applied?<br/>gpresult /r /scope computer"}
    F -->|No| F1["Check GPO link and OU<br/>gpupdate /force"]
    F1 --> F
    F -->|Yes| G{"Enrollment task result<br/>and events 75 / 76"}
    G -->|"Event 75 or task gone"| H(["Enrolled<br/>Managed by Intune"])
    G -->|"Event 76 or error result"| I{"Decode the result to hex<br/>0x80180018?"}
    I -->|"Yes: no license"| I1["Incident 6<br/>Assign an Intune license<br/>run the task again"]
    I1 --> G
    I -->|"Other code"| J["Look up the MENROLL code<br/>check MDM user scope and UPN"]

    classDef fix fill:#fde2e1,stroke:#c0392b,color:#000
    classDef ok fill:#e3f5e1,stroke:#2e7d32,color:#000
    class B1,C1,E1,I1 fix
    class H ok
```

---

## 1. CL01 setup stuck on a black screen

**Area:** VMware Workstation / lab infrastructure · **Phase:** 6 (CL01 build) · **Status:** ✅ Resolved

### Symptom

- Windows 11 setup on CL01 sat on a black screen for about **3 hours**. No progress indicator, no error on screen.
- Earlier install attempts had failed with *No compatible bootloader found*.

### Diagnosis

- Disk activity from the VM proved the guest was still alive. Setup was running; only the display was dead. That ruled out a hung installer and pointed to the display path.
- The VM's `vmware.log` (in the VM folder on the host) contained `DXGI_ERROR_DEVICE_REMOVED` from the host GPU renderer. *Accelerate 3D graphics* was enabled on the VM.

  ```powershell
  # On the host: search the VM log for the graphics renderer error
  Select-String -Path "<VM folder>\vmware.log" -Pattern "DXGI_ERROR_DEVICE_REMOVED"
  ```

- The earlier *No compatible bootloader found* failures correlated with **40-60 second write stalls** on the host SSD.

### Root cause

- **Black screen:** the host GPU renderer used for 3D acceleration lost its device (`DXGI_ERROR_DEVICE_REMOVED`). The VM console stopped drawing while the guest kept working.
- **Install failures:** write stalls on the host storage. This is a lab infrastructure limitation, not a Windows problem.

### Fix

1. Power off the VM.
2. VM settings → **Display** → clear **Accelerate 3D graphics**.
3. Disconnect the Windows ISO from the virtual CD/DVD drive so the VM boots from its own disk.
4. Power on. Windows 11 then installed normally.

### Lesson / what I would do in production

- A black console is not a dead machine. Check activity (disk, CPU, network) and the hypervisor log before forcing a reset or a reinstall.
- Turn off features a VM does not need. An admin workstation VM has no use for 3D acceleration.
- Disconnect installation media once setup is done.
- Production equivalent: when a server "hangs", look at host and hypervisor telemetry first. A console or remote display failure can look exactly like an OS hang. Random install or boot errors that do not reproduce point to storage latency before they point to the image.

---

## 2. Rename-Computer returns Access denied

**Area:** Windows / UAC · **Phase:** 6 · **Status:** ✅ Resolved

### Symptom

After CL01 joined `corp.zerotrust.internal`, renaming it failed with *Access denied*, although the session belonged to a local administrator.

```powershell
Rename-Computer -NewName "CL01" -DomainCredential "CORP\<admin account>" -Restart
# Access denied
```

### Diagnosis

- The same command later worked unchanged, so the credentials were not the problem. The failure was local.
- The PowerShell window had been opened normally, not with **Run as administrator**. With UAC, a local admin's normal session runs with a filtered token (standard user rights). Renaming the computer needs the full token.
- Quick check of the current token:

  ```powershell
  # False = not elevated (UAC filtered token)
  ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
  ```

### Root cause

The console was not elevated (UAC filtered token).

### Fix

1. Ran the same `Rename-Computer` command in an **elevated** terminal. The computer restarted as `CL01`.
2. Moved the computer object from the default `Computers` container to **`Workstations\Windows11`**, where the GPOs apply and which Entra Connect synchronizes. PowerShell equivalent:

   ```powershell
   Get-ADComputer CL01 | Move-ADObject -TargetPath "OU=Windows11,OU=Workstations,DC=corp,DC=zerotrust,DC=internal"
   ```

### Lesson / what I would do in production

- *Access denied* for a local admin means "not elevated" first and "missing permission" second.
- The OU move matters as much as the rename. A computer left in `Computers` gets no workstation GPO and is outside the Entra Connect sync scope, so it would never hybrid join or auto-enroll (incidents 4 and 6).
- Production: pre-stage the computer object with its final name in the right OU, or name the device at deployment time, so no rename is needed after the join. Use a delegated Tier 2 account for workstation tasks, not a domain admin.

---

## 3. Hybrid join fails in the discover phase (SCP missing)

**Area:** Active Directory / device registration · **Phase:** 3 and 6 · **Status:** ✅ Resolved · **Guide:** [03 Hybrid identity](guide/03-hybrid-identity.md)

### Symptom

CL01 stayed `AzureAdJoined : NO`. Relevant lines of the `dsregcmd /status` *Diagnostic Data* section:

```text
AD Configuration Test : FAIL [0x80070002]
          Error Phase : discover
     Client ErrorCode : 0x801c001d
```

### Diagnosis

- `dsregcmd` reports the phase where the join stopped (pre-check, discover, auth, join). **Discover** means the device failed before it even talked to Entra ID: it could not find out which tenant to join.
- A hybrid-joined device learns its tenant from the **Service Connection Point (SCP)** in the AD configuration partition. `0x801c001d` means the client could not read the SCP; `0x80070002` is "file not found".
- The direct check, on DC01:

  ```powershell
  $configNC = (Get-ADRootDSE).configurationNamingContext
  Get-ADObject -SearchBase "CN=Device Registration Configuration,CN=Services,$configNC" `
      -LDAPFilter "(objectClass=serviceConnectionPoint)" -Properties keywords |
      Select-Object Name, keywords
  ```

- The SCP is normally written by the Entra Connect **Configure device options** wizard. That wizard could not authenticate: its sign-in window showed *We couldn't sign you in*, even with IE Enhanced Security Configuration turned off.

### Root cause

No readable SCP in Active Directory, because the Entra Connect wizard that normally writes it could not sign in.

### Fix

Rather than keep fighting the wizard's sign-in, I created the SCP manually with PowerShell on DC01, following Microsoft's documented manual procedure. The object name `62a0ff2e-97b9-4513-943f-0d221bd30080` is a fixed name, the same in every forest. The keywords point to the tenant.

```powershell
# DC01. Writes to the forest-wide configuration partition (requires Enterprise Admins rights).
$tenantName = "<tenant>.onmicrosoft.com"
$tenantId   = "<tenant id>"
$services   = "CN=Services," + (Get-ADRootDSE).configurationNamingContext
$drc        = "CN=Device Registration Configuration,$services"
try { Get-ADObject $drc | Out-Null } catch { New-ADObject -Name "Device Registration Configuration" -Type container -Path $services }
New-ADObject -Name "62a0ff2e-97b9-4513-943f-0d221bd30080" -Type serviceConnectionPoint -Path $drc -OtherAttributes @{keywords = @("azureADName:$tenantName", "azureADId:$tenantId")}
```

On the next join attempt, the same section of `dsregcmd /status` showed:

```text
AD Configuration Test : PASS
   DRS Discovery Test : PASS
DRS Connectivity Test : PASS
```

The join then moved on to the next phase, and to the next error ([incident 4](#4-hybrid-join-fails-in-the-join-phase-device-object-not-found)).

### Lesson / what I would do in production

- Read **Error Phase** first. It tells you which half of the chain to look at: discover = SCP and AD side, join = Entra side.
- A manual SCP is equivalent to the one the wizard writes. Because it is a forest-wide change made outside Entra Connect, it goes in the change log.
- Production: to pilot hybrid join on a few machines before writing the forest-wide SCP, Microsoft documents a client-side SCP (registry values deployed by GPO to targeted computers only).

---

## 4. Hybrid join fails in the join phase (device object not found)

**Area:** Entra Connect / hybrid join · **Phase:** 6 · **Status:** ✅ Resolved · **Guide:** [06 CL01 hybrid join and Intune](guide/06-cl01-hybrid-join-and-intune.md)

### Symptom

With the SCP in place, the next attempt failed later in the chain:

```text
     Error Phase : join
Client ErrorCode : 0x801c03f3
Server ErrorCode : error_missing_device
```

The server message said the device object was not found in Entra ID.

### Diagnosis

This is expected in a **managed** domain (Password Hash Sync, no federation). There, hybrid join takes two passes:

1. The device reads the SCP and writes a self-signed certificate to the `userCertificate` attribute of its own AD computer object.
2. Entra Connect exports the computer object, with that certificate, to Entra ID. This creates the device object.
3. On its next attempt, the device completes registration against that object.

`error_missing_device` meant step 2 had not happened yet. Checks on DC01:

```powershell
# Pass 1 done? The computer object should now carry a certificate.
Get-ADComputer CL01 -Properties userCertificate |
    Select-Object Name, DistinguishedName, @{ n = 'Certificates'; e = { $_.userCertificate.Count } }
```

The computer object must also sit in an OU that Entra Connect synchronizes (`Workstations\Windows11`). The admin tier OUs are deliberately excluded by OU filtering, so the workstation OU has to be explicitly in scope.

### Root cause

Timing, not configuration. Entra ID had no device object for CL01 yet, because Entra Connect had not yet exported the computer object with its new `userCertificate`.

### Fix

```powershell
# DC01: export the change now instead of waiting for the scheduler (every 30 minutes by default)
Start-ADSyncSyncCycle -PolicyType Delta
```

```powershell
# CL01, elevated: run the hybrid join task again, then check
schtasks /run /tn "\Microsoft\Windows\Workplace Join\Automatic-Device-Join"
dsregcmd /status
```

Result: CL01 registered (`AzureAdJoined : YES`, `DeviceAuthStatus : SUCCESS`). Entra ID lists it with *Join type = Microsoft Entra hybrid joined* ([screenshot 16](screenshots/16-cl01-entra-hybrid-joined.png)).

### Lesson / what I would do in production

- Managed-domain hybrid join takes two passes: the device writes its certificate → Entra Connect syncs → the device completes registration. `error_missing_device` right after the first attempt is normal. Check the certificate and the sync before changing anything.
- If it persists after a sync, check the OU filter first.
- Production: the device normally completes on its own after the next sync cycle, with no manual step. A synced device that has not finished registering shows as *Pending* in the Entra devices list, which is useful for the help desk to know before opening a ticket.

---

## 5. No Primary Refresh Token after the join

**Area:** Entra ID / SSO · **Phase:** 6 · **Status:** ✅ Resolved · **Guide:** [06 CL01 hybrid join and Intune](guide/06-cl01-hybrid-join-and-intune.md)

### Symptom

The device was registered, but the *SSO State* section of `dsregcmd /status` showed:

```text
AzureAdPrt : NO
```

### Diagnosis

- The Primary Refresh Token (PRT) is issued when the user signs in to Windows on a registered device. The pilot user (Émilie Roy) had signed in **before** the device finished registering, so her session never received one.
- Why it matters here:
  - The auto-enrollment GPO uses **User Credential**, so Intune enrollment needs the user's Entra token.
  - Seamless SSO is disabled on purpose in this lab. Hybrid-joined devices get their cloud SSO through the PRT.

### Root cause

Order of events: the user signed in before the device registration completed.

### Fix

Signed out and signed back in, then checked the filtered output:

```powershell
dsregcmd /status | Select-String "AzureAdJoined", "DomainJoined", "TpmProtected", "DeviceAuthStatus", "AzureAdPrt :"
```

All values `YES` / `SUCCESS`. `TpmProtected : YES` also confirms the device key is stored in the vTPM.

![dsregcmd /status on CL01: AzureAdJoined, DomainJoined, TpmProtected YES, DeviceAuthStatus SUCCESS, AzureAdPrt YES](screenshots/15-cl01-hybrid-join-dsregcmd.png)

### Lesson / what I would do in production

- Check `AzureAdPrt` before troubleshooting enrollment or Conditional Access. Without a PRT, user-credential auto-enrollment cannot work, and Conditional Access cannot recognize the device as hybrid joined (CA007 relies on that).
- Production: after a device completes hybrid join, the user needs a fresh sign-in or a restart. That line belongs in the help desk script.

---

## 6. Intune auto-enrollment fails silently (no license)

**Area:** Intune / licensing · **Phase:** 3 and 6 · **Status:** ✅ Resolved · **Guide:** [06 CL01 hybrid join and Intune](guide/06-cl01-hybrid-join-and-intune.md)

### Symptom

CL01 was hybrid joined and had a PRT, but it never appeared in Intune. No error was shown on the device.

### Diagnosis

I worked down the enrollment chain one layer at a time: `gpresult` → `schtasks` → event log 75/76 → task last result.

1. **GPO applied?** `GPO-Workstations-MDM-AutoEnrollment` had applied. It is the GPO that creates the enrollment task checked next.

   ```cmd
   gpresult /r /scope computer
   ```

2. **Enrollment task?** The task created by the GPO under `\Microsoft\Windows\EnterpriseMgmt\` existed, with **`Last Result: -2145910760`**.

   ```cmd
   schtasks /query /tn "\Microsoft\Windows\EnterpriseMgmt\" /v /fo list
   ```

   PowerShell equivalent:

   ```powershell
   Get-ScheduledTask -TaskPath "\Microsoft\Windows\EnterpriseMgmt\" | Get-ScheduledTaskInfo |
       Select-Object TaskName, LastRunTime, LastTaskResult
   ```

3. **Event log?** No event 75 (auto-enrollment succeeded) and no event 76 (auto-enrollment failed). The log had nothing to say; the task result was the only clue.

   ```powershell
   Get-WinEvent -FilterHashtable @{
       LogName = 'Microsoft-Windows-DeviceManagement-Enterprise-Diagnostics-Provider/Admin'
       Id      = 75, 76
   } -ErrorAction SilentlyContinue | Format-List TimeCreated, Id, Message
   ```

4. **Decode the result.** Task Scheduler shows the HRESULT as a signed decimal. Converted to hex:

   ```powershell
   '{0:X}' -f (-2145910760)   # 80180018
   ```

   `0x80180018` = **`MENROLL_E_USERLICENSE`**: the user is not licensed for Intune.

### Root cause

The pilot user had **no Intune license**. The build guide planned group-based licensing on `GG-ZT-AllStaff`, but it had not been applied. MDM user scope was already set to *All*, so scope was not the problem.

### Fix

1. Assigned the Microsoft 365 Business Premium license (which includes Intune) **directly** to the pilot user, on 2026-12-22.
2. Ran the enrollment task again:

   ```powershell
   # CL01, elevated
   Get-ScheduledTask -TaskPath "\Microsoft\Windows\EnterpriseMgmt\" | Start-ScheduledTask
   ```

3. CL01 enrolled: *Managed by = Intune*, *Ownership = Corporate*, primary user Émilie Roy. The GPO enrollment task disappeared, which is expected once enrollment succeeds.

### Lesson / what I would do in production

- "Silent" failures usually leave a trace somewhere. Here it was the scheduled task's last result. Always convert a negative result to hex before searching for it.
- Check the license before blaming the GPO or the MDM configuration.
- Production: assign licenses through the synced group (`GG-ZT-AllStaff`) with group-based licensing, so every user created in AD gets Intune automatically, and watch the group for license assignment errors (for example, not enough seats). Quick per-user check: `Get-MgUserLicenseDetail -UserId user@<tenant>.onmicrosoft.com`.

---

## 7. Compliance error on encryption (wrong BitLocker cipher)

**Area:** Intune / BitLocker · **Phase:** 5 and 6 · **Status:** 🔄 In progress · **Guides:** [05 Intune](guide/05-intune.md), [06 CL01 hybrid join and Intune](guide/06-cl01-hybrid-join-and-intune.md)

### Symptom

CL01 against the compliance policy `CP-Win11-Baseline` ([screenshot 14](screenshots/14-intune-compliance-policy.png)): **8 of 9 settings compliant**. The 9th:

> *Encryption of data storage on device*: **Error**, *Remediation failed*

### Diagnosis

```cmd
manage-bde -status C:
```

```text
Encryption Method:    XTS-AES 128
Protection Status:    Protection Off
Key Protectors:       None Found
```

- The disk was already encrypted, with **XTS-AES 128**, and nothing protected the key.
- Windows 11 (24H2 and later) **automatic device encryption** had encrypted the disk during setup, before CL01 was enrolled in Intune. With no key protector, this is the "waiting for activation" state: the data is encrypted with a clear key, so it is not actually protected.
- The Intune profile `ES-BitLocker-Win11` requires **XTS-AES 256**. BitLocker cannot change the cipher of a volume that is already encrypted, so the policy could not apply, and the compliance check reported an error.

### Root cause

Order of operations: Windows encrypted the disk at setup with its default cipher, before any management policy existed on the device.

### Fix (🔄 in progress)

1. Decrypt the volume:

   ```powershell
   manage-bde -off C:
   manage-bde -status C:   # repeat until Conversion Status shows Fully Decrypted
   ```

2. Let `ES-BitLocker-Win11` re-encrypt silently with XTS-AES 256 (TPM protector, recovery password escrowed in Entra ID before encryption).
3. Verify (⏳ target state, evidence not yet captured):
   - `manage-bde -status C:` → XTS-AES 256, Protection On, key protectors TPM and Numerical Password.
   - Entra admin center → Devices → CL01 → **BitLocker keys**: recovery key present.
   - Intune → CL01 → Device compliance → all 9 settings **Compliant**.

### Lesson / what I would do in production

- A device that configures itself before management arrives keeps its own defaults. Policy has to land before the user reaches the desktop.
- Production: Windows Autopilot with the Enrollment Status Page, so the BitLocker, LAPS and compliance policies apply during provisioning, before automatic encryption picks a cipher.
- For a fleet already encrypted with XTS-AES 128, decrypting every device opens a window where data is not protected. I would weigh that against accepting XTS-AES 128 on existing devices and enforcing XTS-AES 256 for new builds only. In this lab, decrypting one VM is an acceptable risk.

---

## 8. Evidence review catches 6 misconfigurations before enforcement

**Area:** Entra ID (Conditional Access, PIM) / Azure Monitor / Intune · **Phase:** 2, 4 and 5 · **Status:** ✅ Resolved (2026-12-21) · **Guides:** [04 Zero Trust access](guide/04-zero-trust-access.md), [05 Intune](guide/05-intune.md)

### Symptom

Nothing visible to users: all 9 Conditional Access policies were in **Report-only**, so nothing was blocked. The issues surfaced while I reviewed each screenshot before publishing it.

### Findings and fixes

| # | Finding | Risk if left in place | Fix | Evidence |
|---|---|---|---|---|
| 1 | `CA009-MediumHighSignInRisk-RequireMFA` had **no target resources** | A policy with no target resources never applies, so risky sign-ins would not be challenged | Target set to *All resources* | [06](screenshots/06-conditional-access-policies.png) |
| 2 | `CA006-Global-RegisterOrJoinDevice-RequireMFA` targeted *All resources* instead of the **user action** *Register or join devices* | Device registration not covered by MFA (the tenant-wide "Require MFA to register or join devices" is set to No because CA006 handles it) | Target changed to the user action | [07](screenshots/07-what-if-break-glass-excluded.png) |
| 3 | PIM Global Administrator: approval required, but **no approver** set | No named owner for activation approvals | Main admin added as approver | [08](screenshots/08-pim-global-admin-settings.png) |
| 4 | `adm.cloudops` was missing the **Security Administrator** eligibility | The admin would need a broader role for security tasks | Eligibility added | [09](screenshots/09-pim-eligible-admin-roles.png) |
| 5 | The 2 break-glass alerts were still **New** | Fired alerts left untriaged | Triaged and **closed with a comment** | [12](screenshots/12-break-glass-alert-fired.png) |
| 6 | The compliance policy required **Device Health Attestation** (BitLocker, Secure Boot, Code Integrity attestation) | Unreliable on VMs: CL01 would be non-compliant for a reason unrelated to its real security state, then blocked once CA007 is enforced | Set to *Not configured*; encryption is still required through *System Security → Require encryption* | [14](screenshots/14-intune-compliance-policy.png) |

### Root cause

Configuration mistakes made while building by hand in the portals. The portals saved each of them; only a deliberate review caught them.

### Lesson / what I would do in production

- **Report-only + What If + evidence review = safe rollout.** None of these six issues ever reached a user.
- Production: a peer review or a change checklist before switching any Conditional Access policy to **On**. Keeping the policy definitions as code (the [`automation/`](../automation/README.md) folder holds JSON definitions of the 9 policies) makes that review a diff instead of a click-through.

---

## Troubleshooting toolkit

| Tool / command | Run on | What it tells you |
|---|---|---|
| `dsregcmd /status` | CL01 | *Device State*: `AzureAdJoined`, `DomainJoined`, `DeviceAuthStatus`, `TpmProtected`. *SSO State*: `AzureAdPrt`. After a failure, *Diagnostic Data*: AD Configuration / DRS Discovery / DRS Connectivity tests, `Error Phase`, client and server error codes. |
| `Get-ADObject -SearchBase "CN=Device Registration Configuration,CN=Services,<configNC>" -LDAPFilter "(objectClass=serviceConnectionPoint)" -Properties keywords` | DC01 | Whether the SCP exists and which tenant it points to (`azureADName`, `azureADId` keywords). |
| `Get-ADComputer CL01 -Properties userCertificate` | DC01 | Whether the device has written its certificate (first pass of a managed-domain hybrid join). |
| `Start-ADSyncSyncCycle -PolicyType Delta` | DC01 | Forces an Entra Connect export now instead of waiting for the next scheduled cycle. |
| `schtasks /query /tn "\Microsoft\Windows\Workplace Join\Automatic-Device-Join" /v /fo list` | CL01 | When the hybrid join task last ran and its last result. `schtasks /run /tn <same path>` retries the join. |
| `schtasks /query /tn "\Microsoft\Windows\EnterpriseMgmt\" /v /fo list` | CL01 | The MDM auto-enrollment task created by the GPO and its *Last Result*. The task disappears once enrollment succeeds. |
| `gpresult /r /scope computer` | CL01 | Which computer GPOs applied (here `GPO-Workstations-MDM-AutoEnrollment` and `GPO-Workstations-Hardening`) and which were filtered out. |
| `Get-WinEvent` on `Microsoft-Windows-DeviceManagement-Enterprise-Diagnostics-Provider/Admin`, IDs 75 and 76 | CL01 | 75 = auto MDM enrollment succeeded. 76 = failed, with an error code. No event = the attempt never got that far. |
| `'{0:X}' -f (-2145910760)` | Any PowerShell | Converts a negative decimal result into the hex HRESULT you can search for (`80180018`). |
| `manage-bde -status C:` (or `Get-BitLockerVolume -MountPoint C:`) | CL01 | Encryption method (XTS-AES 128 or 256), protection status, key protectors, conversion status. |
| Intune per-setting compliance view (Devices → CL01 → Device compliance → policy) | Intune admin center | Which compliance setting fails and how: *Compliant*, *Not compliant* or *Error*. |
| Entra sign-in logs (portal, or `SigninLogs` in Log Analytics) | Entra admin center / `law-zt-lab` | Result codes, Conditional Access result per policy (including Report-only), device details for each sign-in. |
| `vmware.log` in the VM folder | Host | Hypervisor-side errors (graphics renderer, devices) when the guest console shows nothing. |
| User Device Registration event log (Applications and Services Logs → Microsoft → Windows → User Device Registration → Admin) | CL01 | Device-side hybrid join events and errors. |

### Decoding negative error codes

Task Scheduler and some logs show HRESULTs as signed 32-bit decimals. Search engines and Microsoft documentation use the hex form. One line converts it:

```powershell
'{0:X}' -f (-2145910760)   # 80180018 -> 0x80180018 = MENROLL_E_USERLICENSE
```

### Error codes seen in this lab

| Code | Where it appeared | Meaning here | Incident |
|---|---|---|---|
| `DXGI_ERROR_DEVICE_REMOVED` | `vmware.log` on the host | Host GPU renderer lost its device (3D acceleration) | [1](#1-cl01-setup-stuck-on-a-black-screen) |
| `0x80070002` | `dsregcmd`, AD Configuration Test | File (object) not found: no readable SCP | [3](#3-hybrid-join-fails-in-the-discover-phase-scp-missing) |
| `0x801c001d` | `dsregcmd`, Client ErrorCode, discover phase | The client could not read the SCP | [3](#3-hybrid-join-fails-in-the-discover-phase-scp-missing) |
| `0x801c03f3` + `error_missing_device` | `dsregcmd`, join phase | Device object not yet in Entra ID (waiting for Entra Connect) | [4](#4-hybrid-join-fails-in-the-join-phase-device-object-not-found) |
| `-2145910760` = `0x80180018` | Enrollment task *Last Result* | `MENROLL_E_USERLICENSE`: user not licensed for Intune | [6](#6-intune-auto-enrollment-fails-silently-no-license) |
| `50126` / `50055` | Sign-in logs (break-glass tests, [screenshot 11](screenshots/11-kql-break-glass-signins.png)) | Invalid username or password / password expired | Phase 2 alerting |

---

## Related pages

- [03 Hybrid identity](guide/03-hybrid-identity.md): Entra Connect, OU filtering, manual SCP.
- [06 CL01 hybrid join and Intune](guide/06-cl01-hybrid-join-and-intune.md): the full CL01 build sequence, from domain join to Intune.
- [05 Intune](guide/05-intune.md): compliance policy, BitLocker, LAPS and ASR profiles.
- [04 Zero Trust access](guide/04-zero-trust-access.md): Conditional Access, PIM, break-glass accounts.
- [Evidence gallery](screenshots/README.md): all 16 screenshots.

---

← [Design decisions](design-decisions.md) · [Back to README](../README.md) · [Skills matrix](skills-matrix.md) →
