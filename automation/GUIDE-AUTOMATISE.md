# Guide de la version scriptée (≈ 4 h 30)

> **Version bonus.** Le lab présenté dans ce dépôt a été construit **à la main**, dans les portails : voir le [guide étape par étape](../docs/01-guide-etape-par-etape.md).
> Ce guide décrit comment reconstruire le même environnement avec les scripts PowerShell du dossier `automation/`.
> Les scripts passent les tests hors ligne (syntaxe, tests Pester, validation du modèle ARM), mais ils n'ont pas encore été exécutés de bout en bout sur un tenant.
>
> Objectif : reproduire un environnement hybride d'entreprise (AD DS + Microsoft Entra ID + Intune)
> puis le moderniser vers Zero Trust, **de façon scriptée**, avec des preuves (captures, rapports, exports).
>
> Toutes les commandes s'exécutent depuis le dossier `automation/` du dépôt.

## 0. Chronologie

| Phase | Durée | Horloge | Contenu | Preuve principale |
|---|---|---|---|---|
| 0 | 30 min | 0:00 → 0:30 | Tenant, licences, abonnement Azure, hôte, création des VM | Page Licences |
| 1 | 40 min | 0:30 → 1:10 | DC01 : AD DS en tiers + base de sécurité (scripts 01-03) | Arborescence OU, GPMC |
| 2 | 15 min | 1:10 → 1:25 | Monitoring Azure (ARM + journaux Entra) — **tôt** car les journaux arrivent avec du délai | Déploiement ARM réussi |
| 3 | 35 min | 1:25 → 2:00 | Identité hybride : Entra Connect Sync, jonction hybride (SCP), writeback, licences par groupe | Utilisateurs synchronisés |
| 4 | 35 min | 2:00 → 2:35 | Zero Trust identité : rapport *before*, break-glass, méthodes d'auth, 9 politiques CA, PIM | Liste CA, What If |
| 5 | 60 min | 2:35 → 3:35 | Postes : CL01 hybride → Intune, conformité, sécurité des points de terminaison, apps | dsregcmd, appareil conforme |
| 6 | 25 min | 3:35 → 4:00 | *(Bonus)* CL02 infonuagique : Autopilot device preparation / Entra join | Appareil Entra joined |
| 7 | 30 min | 4:00 → 4:30 | Application progressive des CA, démo de blocage, rapport *after*, export, tests, Git | Rapport before/after |

**Parallélisme** : pendant qu'une VM installe Windows (≈ 15 min), avance sur le portail. Pendant les synchronisations, prépare les profils Intune.

**Plan B si tu es en retard** : saute la phase 6 (bonus) et garde la phase 2 pour la fin. Le projet reste complet.

**Règle d'or** : toutes les politiques CA sont créées en **report-only**. Tu ne peux pas te verrouiller dehors avec les scripts.

---

## Phase 0 — Préparation (0:00 → 0:30)

### 0.1 ISO (en-US — menus identiques à la doc Microsoft)
- Windows Server 2022 Evaluation (180 jours) : https://www.microsoft.com/en-us/evalcenter/evaluate-windows-server-2022
- Windows 11 Enterprise Evaluation 26H2 (90 jours) : https://www.microsoft.com/en-us/evalcenter/evaluate-windows-11-enterprise

### 0.2 Tenant Microsoft 365
1. Fenêtre de navigation privée → essai gratuit **Microsoft 365 Business Premium** (1 mois, 25 licences : Entra ID P1, Intune, Defender for Business).
2. Nom du tenant ex. `ztlabdemo` → `ztlabdemo.onmicrosoft.com`.
3. ⚠️ **Désactive tout de suite la facturation récurrente** : Centre d'admin Microsoft 365 → *Facturation → Vos produits → Business Premium → Facturation récurrente : Désactivée* (l'essai se convertit sinon en abonnement payant).
4. Configure l'authentification multifacteur du compte admin (Microsoft Authenticator). L'MFA est **obligatoire** pour les portails d'administration Azure / Entra / Intune.
5. *(Recommandé)* Ajoute un essai **Microsoft Entra ID P2** ou **Microsoft 365 E5** : *Centre d'admin M365 → Facturation → Acheter des services* → recherche « Entra ID P2 » / « Microsoft 365 E5 » → *Essai gratuit*. P2 débloque PIM, Identity Protection (CA008/CA009) et les journaux de risque.
   > Sans P2, les scripts **détectent l'absence de licence et sautent** automatiquement PIM et les politiques de risque.

### 0.3 Abonnement Azure (pour la phase 2)
Avec le compte admin du tenant : https://portal.azure.com → *Abonnements → Ajouter* (compte gratuit Azure ou paiement à l'utilisation).
Coût estimé du lab : **moins de 2 $** (ingestion plafonnée à 1 Go/jour + 2 règles d'alerte). Budget de 10 $ avec alerte à 80 % déployé par le template.

### 0.4 Poste hôte
```powershell
cd "<dossier-du-depot>\automation"
Set-ExecutionPolicy -Scope Process Bypass -Force
.\scripts\00-Host\Install-LabPrerequisites.ps1   # installe PowerShell 7
# ouvre "PowerShell 7" (pwsh) puis :
.\scripts\00-Host\Install-LabPrerequisites.ps1   # modules Graph, Az, Pester, PSScriptAnalyzer
```
Édite `config\lab.config.psd1` : remplace les deux `CHANGEME` (`TenantDomain`, `UpnSuffix`) par ton domaine `.onmicrosoft.com`.

### 0.5 Machines virtuelles (VMware Workstation 17.6)

| VM | OS | vCPU | RAM | Disque | Réseau | Particularités |
|---|---|---|---|---|---|---|
| DC01 | Windows Server 2022 (Desktop Experience) | 2 | 4 Go | 60 Go | NAT (VMnet8) | UEFI |
| CL01 | Windows 11 Enterprise | 2 | 4–6 Go | 64 Go | NAT | UEFI + Secure Boot + **vTPM** |
| CL02 *(bonus)* | Windows 11 Enterprise | 2 | 4 Go | 64 Go | NAT | UEFI + Secure Boot + **vTPM** |

- *New Virtual Machine → Custom* → **« I will install the operating system later »** (évite Easy Install).
- Windows 11 : à l'étape chiffrement, choisis **« Only the files needed to support a TPM are encrypted »** → VMware ajoute le vTPM.
- ⚠️ Ne coche **pas** *Virtualize Intel VT-x/EPT* : VBS/Hyper-V est actif sur ton hôte, la VM ne démarrerait pas.
- Après l'installation de chaque OS : *VM → Install VMware Tools* → redémarrage.
- **Snapshots** : `00-Clean` après chaque installation d'OS.

📸 **Preuve** : page *Facturation → Licences* (Business Premium + P2/E5).

---

## Phase 1 — DC01 : Active Directory en tiers (0:30 → 1:10)

### 1.1 Copier le dépôt dans la VM
*DC01 → Settings → Options → Shared Folders → Always enabled → Add* → dossier `hybrid-zero-trust-lab`.

PowerShell **administrateur** sur DC01 :
```powershell
Copy-Item "\\vmware-host\Shared Folders\hybrid-zero-trust-lab" C:\Lab -Recurse
cd C:\Lab; Get-ChildItem -Recurse | Unblock-File
Set-ExecutionPolicy -Scope Process Bypass -Force
```

### 1.2 Scripts
```powershell
.\scripts\01-OnPrem\01-Initialize-DC.ps1          # fuseau horaire, IP 192.168.214.10, renommage -> redémarre
.\scripts\01-OnPrem\01-Initialize-DC.ps1          # (après reconnexion) AD DS + DNS, forêt corp.zerotrust.internal -> redémarre
# connexion : CORP\Administrator
.\scripts\01-OnPrem\02-New-ADTieredStructure.ps1  # OU Tier 0/1/2, 20 utilisateurs, AGDLP, comptes admin séparés, délégation helpdesk
.\scripts\01-OnPrem\03-Set-ADSecurityBaseline.ps1 # corbeille AD, FGPP Tier 0, Protected Users, KDS, LAPS serveurs, GPO MDM + durcissement
```
- Mot de passe DSRM et mot de passe initial des utilisateurs : **phrase de passe de 16 caractères ou plus**.
- Les mots de passe des comptes `t0-` / `t1-` / `t2-` s'affichent **une seule fois** → gestionnaire de mots de passe.

### 1.3 Vérifications
```powershell
Get-ADOrganizationalUnit -Filter * | Measure-Object            # ~26 OU
Get-ADUser -Filter * -SearchBase "OU=Users,OU=CORP,$((Get-ADDomain).DistinguishedName)" | Measure-Object   # 20
Get-ADGroupMember 'GG-T0-Admins'; Get-ADFineGrainedPasswordPolicy -Filter *
Get-GPInheritance -Target "OU=Workstations,OU=CORP,$((Get-ADDomain).DistinguishedName)" | Select-Object -ExpandProperty GpoLinks
```
Snapshot **`01-AD-ready`**.

📸 **Preuves** : arborescence des OU (*Active Directory Users and Computers*), GPO liées (*GPMC*), paramètre *Enable automatic MDM enrollment* visible dans le rapport GPMC de `GPO-Workstations-MDM-AutoEnrollment` (doit afficher **User Credential**).

> En parallèle : lance l'installation de Windows 11 sur **CL01** (OOBE : *Sign-in options → Domain join instead* → compte local `labadmin`).

---

## Phase 2 — Monitoring Azure (1:10 → 1:25)

Sur l'hôte, dans **pwsh**, à la racine du dépôt :
```powershell
Import-Module .\src\ZTLab\ZTLab.psd1
Connect-ZTLab                                   # consentement administrateur la première fois
.\scripts\04-Azure\30-Deploy-Monitoring.ps1 -AlertEmail <ton-courriel>
```
Le script déploie `infra/azuredeploy.json` (template **ARM JSON**, comme dans le parcours AZ-104) :
- espace de travail Log Analytics (Canada Central, 30 jours, **plafond 1 Go/jour**) ;
- **verrou CanNotDelete** ;
- **Azure Policy « Allowed locations »** (régions canadiennes uniquement — résidence des données) ;
- groupe d'actions + **2 alertes** : connexion d'un compte break-glass, modification d'une politique CA ;
- **budget** mensuel ;
- rôle **Log Analytics Reader** pour le groupe SOC (moindre privilège) ;
- paramètres de diagnostic **Entra ID → Log Analytics** (SignInLogs, AuditLogs, NonInteractive, ServicePrincipal, ManagedIdentity, Provisioning, MicrosoftGraphActivityLogs).

> Les premiers journaux peuvent prendre de quelques minutes à plusieurs heures (Microsoft documente jusqu'à 3 jours). C'est pourquoi cette phase est placée tôt.

**Alternative Cloud Shell** (module AZ-104 *Introduction to Azure Cloud Shell*) : téléverse `azuredeploy.json`, puis
```bash
az group create -n rg-zt-lab-monitoring -l canadacentral
az deployment group create -g rg-zt-lab-monitoring -f azuredeploy.json -p alertEmail=<ton-courriel>
```

📸 **Preuves** : groupe de ressources (onglet *Deployments* → Succeeded), *Policy → Compliance*, *Locks*.

---

## Phase 3 — Identité hybride (1:25 → 2:00)

### 3.1 Préparation AD (DC01)
Si tu as copié le dépôt avant d'éditer la config, corrige aussi `C:\Lab\config\lab.config.psd1`.
```powershell
.\scripts\01-OnPrem\04-Set-HybridIdentityPrereqs.ps1
```
Le script ajoute le suffixe UPN routable, met à jour les UPN et les adresses courriel, fait des contrôles de type IdFix et **affiche les 3 OU à synchroniser**.

### 3.2 Microsoft Entra Connect Sync
1. Téléchargement : **centre d'admin Entra** (https://entra.microsoft.com) → *Entra Connect → Get started → Manage* → télécharger (version **2.6.92 ou plus récente** ; les nouvelles versions ne sont plus publiées sur le Download Center). Copie le .msi dans DC01 via le dossier partagé.
2. Installation → **Customize** :

| Écran | Choix |
|---|---|
| Required components | Défauts → Install |
| User sign-in | **Password Hash Synchronization** (laisser *Enable single sign-on* décoché : le PRT fait le SSO sur les postes hybrides) |
| Connect to Microsoft Entra ID | Compte Global Admin (ou Hybrid Identity Admin) + MFA. L'authentification **par application** (certificat) est le défaut des nouvelles installations : pas de compte de synchro « utilisateur » dans le cloud |
| Connect your directories | `corp.zerotrust.internal` → *Add Directory* → *Create new AD account* → `CORP\Administrator` |
| Microsoft Entra sign-in configuration | `corp.zerotrust.internal` = *Not Added*, `<tenant>.onmicrosoft.com` = *Verified* → coche **Continue without matching all UPN suffixes to verified domains** ; attribut UPN = `userPrincipalName` |
| Domain and OU filtering | **Sync selected domains and OUs** → uniquement `CORP\Users`, `CORP\Groups\Security`, `CORP\Workstations` |
| Uniquely identifying your users | Défauts (ancre source `ms-DS-ConsistencyGuid`) |
| Filter users and devices | Synchronize all users and devices |
| Optional features | ✅ Password hash synchronization, ✅ **Password writeback** |
| Configure | ✅ Start the synchronization process → Install |

> Si la fenêtre de connexion reste blanche : *Server Manager → Local Server → IE Enhanced Security Configuration : Off* (Administrators).

3. **Jonction hybride** : relance Entra Connect → *Configure* → **Configure device options** → connexion → **Configure Microsoft Entra hybrid join** → *Windows 10 or later domain-joined devices* → SCP : coche la forêt, *Authentication Service = Microsoft Entra ID*, *Add* (Enterprise Admin) → *Configure*.

### 3.3 Vérifications (DC01)
```powershell
Get-ADSyncScheduler                          # SyncCycleEnabled = True
Start-ADSyncSyncCycle -PolicyType Delta
$cfgNc = (Get-ADRootDSE).configurationNamingContext
Get-ADObject "CN=62a0ff2e-97b9-4513-943f-0d221bd30080,CN=Device Registration Configuration,CN=Services,$cfgNc" -Properties keywords | Select-Object -ExpandProperty keywords
# -> azureADName:<tenant>.onmicrosoft.com / azureADId:<tenant id>  (SCP de la jonction hybride)
```
Dans Entra : *Users* → 20 utilisateurs, *On-premises sync enabled = Yes*. Les comptes `t0-/t1-/t2-` **ne sont pas** dans Entra : c'est la preuve que le modèle en tiers est respecté.

### 3.4 Groupes et licences (hôte, pwsh)
```powershell
.\scripts\02-Entra\12-New-EntraGroups.ps1
```
Le script crée 3 groupes dynamiques, le groupe Autopilot (propriétaire : *Intune Provisioning Client*) et attribue les **licences par groupe** au groupe AD synchronisé `GG-ZT-AllStaff`. Vérifie *Groups → GG-ZT-AllStaff → Licenses* (état *Active*).

### 3.5 SSPR + writeback (portail, 3 min)
*Entra → Protection → Password reset* : *Properties* = **Selected → GG-ZT-AllStaff** ; *On-premises integration* = **Enable password writeback** ✅ + *Allow users to unlock accounts without resetting their password* ✅.

📸 **Preuves** : écran final d'Entra Connect, liste des utilisateurs synchronisés, licences par groupe, mot de passe SSPR réinitialisé avec écriture dans AD (*bonus*).

---

## Phase 4 — Zero Trust : identité (2:00 → 2:35)

```powershell
.\scripts\05-Validation\40-Invoke-ZeroTrustAssessment.ps1 -Label before   # rapport AVANT (garde-le !)
.\scripts\02-Entra\11-New-EmergencyAccess.ps1        # 2 comptes break-glass + groupe d'exclusion role-assignable
.\scripts\02-Entra\13-Set-AuthenticationMethods.ps1  # Authenticator, FIDO2/passkeys, TAP, campagne d'inscription
.\scripts\02-Entra\14-New-ConditionalAccess.ps1 -DisableSecurityDefaults   # emplacement nommé + 9 CA en report-only
.\scripts\02-Entra\15-New-PimAssignments.ps1         # adm.cloudops : rôles ÉLIGIBLES seulement (P2)
```

**Politiques CA déployées (report-only)** :

| # | Politique | Contrôle |
|---|---|---|
| CA001 | Bloquer l'authentification héritée | Block |
| CA002 | MFA pour tous | MFA |
| CA003 | Admins : MFA résistante à l'hameçonnage | Authentication strength (passkey/FIDO2/WHfB) |
| CA004 | Admins : session 4 h, pas de navigateur persistant | Session |
| CA005 | Bloquer hors des pays autorisés (Canada) | Block |
| CA006 | Inscrire / joindre un appareil exige la MFA | User action |
| CA007 | Windows : appareil conforme **ou** joint hybride | Grant |
| CA008 | Risque utilisateur élevé → changement de mot de passe sécurisé (P2) | Grant |
| CA009 | Risque de connexion moyen/élevé → MFA (P2) | Grant |

**Portail (10 min)** :
1. **Break-glass** : range les mots de passe hors ligne. Enregistre une **clé FIDO2 / passkey** sur chaque compte (recommandation Microsoft, MFA obligatoire pour les portails d'administration).
2. **PIM** *(P2)* : *Identity Governance → PIM → Microsoft Entra roles → Settings → Global Administrator* → activation max 2 h, MFA, justification, **approbation**.
3. **What If** : *Conditional Access → Policies → What If* → utilisateur `emilie.roy`, plateforme Windows → montre les politiques évaluées.
4. Enregistre une **passkey** (Microsoft Authenticator) sur **ton** compte admin : nécessaire avant d'appliquer CA003 en phase 7.

📸 **Preuves** : liste des 9 CA, résultat *What If*, attribution éligible PIM, rapport *before*.

---

## Phase 5 — Postes hybrides + Intune (2:35 → 3:35)

### 5.1 Paramètres de locataire (portail, 5 min)
- *Intune → Devices → Enrollment → Windows → Automatic Enrollment* : **MDM user scope = All** (ou *Some → GG-ZT-AllStaff*) ; *WIP user scope = None*.
- *Entra → Devices → Device settings* : *Users may join devices* = All ; **Require MFA to register or join devices = No** (géré par CA006) ; **Enable Local Administrator Password Solution (LAPS) = Yes**.
- *Intune → Devices → Compliance → Compliance settings* : *Mark devices with no compliance policy assigned as* = **Not compliant**.
- *Intune → Tenant administration → Diagnostic settings → Add* : AuditLogs, OperationalLogs, DeviceComplianceOrg, Devices → `law-zt-lab`.

### 5.2 Fondation Intune (script)
```powershell
.\scripts\03-Intune\20-New-IntuneFoundation.ps1
```
Le script crée le filtre `FLT-Windows11-Corporate`, la politique de conformité `CP-Win11-Baseline` (assignée au groupe AD synchronisé) et les anneaux de mise à jour Ring0-Pilot et Ring1-Broad.

### 5.3 Sécurité des points de terminaison (portail, ~20 min)
Assignation de chaque profil : **Include → All devices + filtre `FLT-Windows11-Corporate` (Include)**.

| Profil (Endpoint security) | Paramètres clés |
|---|---|
| **ES-BitLocker-Win11** (Disk encryption → BitLocker) | Require Device Encryption = Enabled · Allow Warning For Other Disk Encryption = Disabled → Allow Standard User Encryption = Enabled · Recovery password rotation = Refresh on (Entra + hybrid) · Encryption method OS/Fixed = **XTS-AES 256** · Enforce drive encryption type = Used space only · Startup PIN / key = *Do not allow* (chiffrement silencieux) · Do not enable BitLocker until recovery information is stored = True |
| **ES-LAPS-Win11** (Account protection → Windows LAPS) | Backup Directory = **Microsoft Entra ID only** · Password Age Days = 7 · Complexity = large+small+numbers+special · Length = 16 · Post-authentication action = Reset password and logoff · *(24H2+)* Automatic Account Management = Enabled, Target = new custom account, Name = `lapsadmin`, Enable account = True |
| **ES-Defender-AV** (Antivirus → Microsoft Defender Antivirus) | Real-time, Behavior monitoring, Cloud protection = Allowed · Cloud Block Level = High · Cloud Extended Timeout = 50 · Submit samples = Send safe samples automatically · PUA = On · Network Protection = Enabled (block) |
| **ES-ASR-Win11** (Attack surface reduction → ASR Rules) | **Block** : vulnerable signed drivers, LSASS credential stealing, WMI persistence (3 règles *standard protection*), Office child processes, executable content from email, obfuscated scripts, JS/VBS launching downloads, Office injecting code, Office creating executables, Win32 API from macros, untrusted USB processes, advanced ransomware protection · **Audit** : *PSExec and WMI process creation* (incompatible avec le client ConfigMgr → co-gestion) et *prevalence/age/trusted list* |
| **ES-Firewall-Win11** (Firewall → Windows Firewall) | Domain / Private / Public = Enabled · Default inbound = Block · Default outbound = Allow |
| **CFG-Win11-Hardening** (Configuration → Settings catalog) | *Turn off multicast name resolution* = Enabled · *Turn on PowerShell Script Block Logging* = Enabled · *Control Policy Conflict → MDM Wins Over GP* = Enabled (arbitrage GPO/Intune) |

> Les libellés exacts peuvent varier légèrement selon la version du portail.

### 5.4 Joindre CL01 (hybride)
Copie le dossier `scripts` sur CL01 (dossier partagé VMware), puis en PowerShell **admin** :
```powershell
Set-ExecutionPolicy -Scope Process Bypass -Force
.\scripts\01-OnPrem\05-Join-LabDomain.ps1      # DNS -> DC01, nom CL01, OU=Windows11 (synchronisée) -> redémarre
```
Connecte-toi en **`CORP\emilie.roy`** (utilisatrice pilote). Puis, pour accélérer la jonction hybride :
```powershell
# DC01
Start-ADSyncSyncCycle -PolicyType Delta
# CL01 (admin) - forcer l'inscription puis vérifier
schtasks /run /tn "\Microsoft\Windows\Workplace Join\Automatic-Device-Join"
dsregcmd /status | findstr /i "AzureAdJoined DomainJoined AzureAdPrt"
```
Attendu : `AzureAdJoined : YES`, `DomainJoined : YES`, puis (après déconnexion / reconnexion) `AzureAdPrt : YES`.
L'**inscription Intune** démarre ensuite toute seule (GPO → tâche *EnterpriseMgmt*, toutes les 5 min). `gpupdate /force` peut l'accélérer.
Vérifie dans *Paramètres → Comptes → Accès professionnel ou scolaire*, et dans *Intune → Devices* (*Join type : Microsoft Entra hybrid joined*).

### 5.5 Applications (portail, 10 min)
- **Microsoft 365 Apps** (*Apps → Windows → Add → Microsoft 365 Apps*) → Required → `GG-ZT-Intune-Pilot`.
- **Company Portal** (*Microsoft Store app (new)*) → Required → `GG-ZT-AllStaff` **et** `SG-Intune-AutopilotDP-Devices`.
- *(Bonus Win32)* 7-Zip MSI empaqueté avec `IntuneWinAppUtil.exe` → install `msiexec /i 7z-x64.msi /qn`, détection MSI.

### 5.6 Migration GPO → Intune (5 min)
Sur DC01 : `.\scripts\01-OnPrem\06-Export-GpoForAnalytics.ps1`, puis *Intune → Devices → Group Policy analytics → Import* des XML → pourcentage de prise en charge MDM.

### 5.7 *(Bonus)* Conformité personnalisée PowerShell (MD-102 : *Extend device compliance by using PowerShell*)
*Devices → Compliance → Scripts → Add* : `scripts/03-Intune/custom-compliance/Detect-ZTSecurityPosture.ps1` (64 bits, pas d'identifiants utilisateur), puis une politique `CP-Win11-CustomPosture` → *Custom compliance = Require* + `ZT-SecurityPosture.rules.json`.

### 5.8 Preuves
```powershell
# CL01 (admin)
.\scripts\03-Intune\Get-ClientEvidence.ps1
```
- Mot de passe LAPS : *Entra → Devices → CL01 → Local administrator password recovery*, ou depuis l'hôte : `Get-LapsAADPassword -DeviceIds CL01 -IncludePasswords -AsPlainText` (après `Connect-MgGraph -Scopes Device.Read.All,DeviceLocalCredential.Read.All`).
- Clé BitLocker : *Entra → Devices → CL01 → BitLocker keys*.
- Actions à distance (MD-102) : *Intune → CL01 → Rotate local admin password* et *BitLocker key rotation*.

📸 **Preuves** : `dsregcmd /status`, appareil **Compliant** dans Intune, rapport `automation/evidence/CL01-*.md`, Group Policy analytics.

---

## Phase 6 — *(Bonus)* CL02 infonuagique (3:35 → 4:00)

1. *Intune → Devices → Enrollment → Windows → **Device preparation policies** → Create* :
   - Device group = `SG-Intune-AutopilotDP-Devices` ; mode *User-driven* ; join *Microsoft Entra joined* ; compte *Standard user* ;
   - Apps = Company Portal (déjà **Required** sur le groupe d'appareils, contexte système) ;
   - Assignation = **`GG-ZT-Intune-Pilot`** (groupe d'utilisateurs).
2. CL02 : installer Windows 11, puis à l'OOBE se connecter avec `emilie.roy@<tenant>.onmicrosoft.com`.
3. Vérifier : `dsregcmd /status` → `AzureAdJoined : YES`, `DomainJoined : NO` ; l'appareil apparaît dans `SG-Intune-AutopilotDP-Devices` et `DYN-Devices-Windows-EntraJoined`.

> ⚠️ Microsoft documente *device preparation* pour des **appareils physiques** et ne liste pas les éditions *Evaluation*. Si la page « device preparation » ne s'affiche pas en VM, l'appareil fait quand même une **jonction Entra + inscription Intune automatique**. La trajectoire infonuagique est démontrée dans les deux cas. Ne jamais importer le hash matériel de la VM (le profil Autopilot classique aurait priorité).

---

## Phase 7 — Validation et preuves (4:00 → 4:30)

### 7.1 Appliquer les CA progressivement
*Portail → Conditional Access → politique → Enable policy : **On***, dans cet ordre :
1. CA001 (authentification héritée), CA002 (MFA), CA006 (inscription d'appareil) ;
2. CA005 (pays), si tu n'utilises pas de VPN étranger ;
3. **CA007** — **seulement** quand CL01 est *Compliant* ;
4. CA003 / CA004 (admins) — **seulement** après avoir enregistré une passkey sur ton compte admin. Sinon, laisse-les en report-only et explique pourquoi en entrevue : c'est une bonne réponse.

> Garde le mot de passe d'un compte break-glass à portée de main pendant cette étape.

### 7.2 La démo qui impressionne
- Sur l'**hôte** (appareil non géré), en InPrivate : https://myapps.microsoft.com en tant que `emilie.roy` → **« You can't get there from here »** (CA007) 📸
- Sur **CL01** (joint hybride, conforme) → accès OK 📸
- *Entra → Sign-in logs* → onglet *Conditional Access* d'une connexion 📸
- *(si journaux arrivés)* *Monitoring → Workbooks → Conditional Access Insights and Reporting* 📸
- Connexion test avec `ea-breakglass01` → courriel d'alerte (≈ 5–15 min une fois les journaux actifs) 📸

### 7.3 Rapports, configuration as code, tests
```powershell
.\scripts\05-Validation\40-Invoke-ZeroTrustAssessment.ps1 -Label after   # rapport APRÈS
.\scripts\03-Intune\21-Export-ZTLabConfig.ps1                            # exports/tenant (JSON)
Invoke-Pester .\tests\Repository.Tests.ps1 -Output Detailed               # hors ligne
Invoke-Pester .\tests\Tenant.Tests.ps1 -Output Detailed                   # état réel du tenant
```
📸 Rapports *before* et *after* côte à côte, sortie Pester verte.

### 7.4 Publier sur GitHub
```powershell
cd ..                                   # racine du dépôt
git add .; git status                   # vérifie : pas de logs/, reports/, secrets/
git config user.email "<id>+<login>@users.noreply.github.com"   # adresse noreply GitHub : ton courriel reste privé (GitHub > Settings > Emails)
git commit -m "Ajoute l'export de configuration du tenant"
git push
```
Avant de pousser : relis `automation/exports/tenant` (identifiant du tenant, noms de groupes — pas de secrets), et floute le nom du tenant sur les captures si tu préfères.

---

## Dépannage

| Symptôme | Cause / solution |
|---|---|
| La VM ne démarre pas | *Virtualize Intel VT-x/EPT* coché alors que VBS/Hyper-V est actif sur l'hôte → décocher |
| « This PC can't run Windows 11 » | Ajouter le vTPM (chiffrement partiel), UEFI + Secure Boot, ≥ 4 Go de RAM |
| Script bloqué | `Get-ChildItem -Recurse \| Unblock-File` + `Set-ExecutionPolicy -Scope Process Bypass` |
| Caractères accentués illisibles dans la console 5.1 | Normal pour l'affichage. Les fichiers sont en UTF-8 avec BOM et les comptes sont créés correctement |
| Utilisateurs non synchronisés | Filtrage OU dans Entra Connect ; `Start-ADSyncSyncCycle -PolicyType Initial` |
| Jonction hybride en attente | CL01 doit être dans `OU=Windows11` (synchronisée) ; `Get-ADComputer CL01 -Properties userCertificate` ; tâche *Automatic-Device-Join* + sync delta ; journal *User Device Registration → Admin* |
| Inscription MDM échoue `0x8018002b` | UPN non routable → relancer le script 04 / vérifier le suffixe ; licence Intune active ; MDM user scope |
| Inscription MDM échoue `0x80180026` | Inscription MDM bloquée (WIP/MAM scope ou restriction) → *WIP user scope = None* |
| Appareil *Not compliant* | Synchroniser (*Accès professionnel → Infos → Synchroniser*), redémarrer après BitLocker, mise à jour des signatures Defender |
| `14-New-ConditionalAccess` : erreur *security defaults* | Relancer avec `-DisableSecurityDefaults` |
| Graph 403 / consentement | `Disconnect-MgGraph; Connect-ZTLab` |
| Déploiement ARM `RequestDisallowedByPolicy` | Région hors Canada (Azure Policy) — comportement attendu |
| Verrouillé hors du tenant par une CA | Connexion avec `ea-breakglass01` → repasser la politique en report-only |
| Aucun journal dans Log Analytics | Patience (premier flux lent) ; *Entra → Monitoring & health → Diagnostic settings* |

## Nettoyage et coûts
```powershell
Remove-AzResourceLock -LockName lock-law-cannotdelete -ResourceGroupName rg-zt-lab-monitoring `
  -ResourceName law-zt-lab -ResourceType Microsoft.OperationalInsights/workspaces -Force
Remove-AzResourceGroup -Name rg-zt-lab-monitoring -Force
```
- Garde les **snapshots** des VM : le prochain projet (SCCM / co-gestion) réutilise DC01 et CL01.
- Vérifie que la facturation récurrente de l'essai est désactivée.
