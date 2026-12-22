# Guide étape par étape — Lab AD · Entra ID · Intune Zero Trust

[← Retour à l'accueil](../../README.fr.md) · [English build guide](../guide/README.md)

> **Guide d'origine (français), écrit avant le lab.** Il décrit le plan complet. Ce qui a vraiment été fait, ce qui reste à faire et ce qui a été retiré du périmètre (✂️ phase 7, applications, Group Policy analytics, profils antivirus/pare-feu) est dans le tableau d'avancement de [README.fr.md](../../README.fr.md). Quelques noms ont changé pendant la réalisation (ex. comptes d'urgence `bg-admin-01/02` au lieu de `ea-breakglass01/02`).

> Tout se fait **à la main**, dans les consoles Windows et les portails Microsoft, pour comprendre chaque étape.
> Chaque étape indique **où cliquer**, **quoi saisir**, **pourquoi** et **comment vérifier**.
> 📸 = capture d'écran à prendre pour GitHub / LinkedIn. Coche les cases au fur et à mesure.

**Durée réaliste en manuel : 5 h à 5 h 30.** Pour tenir en 4 h 30 : crée 6 utilisateurs au lieu de 20 et saute la phase 7 (bonus).

| Phase | Contenu | Durée |
|---|---|---|
| 0 | Préparation : ISO, tenant, licences, VM | 30 min |
| 1 | DC01 : Active Directory en modèle de tiers | 60 min |
| 2 | Surveillance Azure (tôt, car les journaux arrivent avec du délai) | 20 min |
| 3 | Identité hybride : Entra Connect | 40 min |
| 4 | Identité Zero Trust : break-glass, MFA, accès conditionnel, PIM | 45 min |
| 5 | Intune : paramètres, conformité, sécurité des postes | 45 min |
| 6 | CL01 : jonction hybride → Intune | 30 min |
| 7 | *(Bonus)* CL02 infonuagique | 25 min |
| 8 | Validation, démo et preuves | 30 min |

---

## Phase 0 — Préparation

### 0.1 Télécharger les ISO (en-US)
- [ ] Windows Server 2022 Evaluation : https://www.microsoft.com/en-us/evalcenter/evaluate-windows-server-2022
- [ ] Windows 11 Enterprise Evaluation : https://www.microsoft.com/en-us/evalcenter/evaluate-windows-11-enterprise

> **Pourquoi en-US ?** Les menus seront identiques à ceux de ce guide et de la documentation Microsoft.

### 0.2 Créer le tenant
- [ ] Dans une fenêtre de navigation privée, commence l'essai gratuit **Microsoft 365 Business Premium**.
- [ ] Choisis un nom de tenant, par exemple `ztlabdemo` → domaine `ztlabdemo.onmicrosoft.com`. **Note-le** : on l'appelle `<tenant>` dans la suite.
- [ ] ⚠️ Désactive la facturation récurrente : https://admin.microsoft.com → **Facturation → Vos produits → Microsoft 365 Business Premium → Facturation récurrente : Désactivée**.
- [ ] Configure Microsoft Authenticator sur le compte admin (MFA obligatoire pour les portails d'administration).
- [ ] *(Recommandé)* **Facturation → Acheter des services** → cherche « Microsoft Entra ID P2 » ou « Microsoft 365 E5 » → **Essai gratuit**.

> **Pourquoi P2 ?** P2 débloque PIM (accès admin juste-à-temps) et Identity Protection (politiques basées sur le risque). Sans P2, saute les étapes marquées *(P2)*.

📸 Page **Facturation → Licences**.

### 0.3 Créer les VM dans VMware
Pour chaque VM : **File → New Virtual Machine → Custom → « I will install the operating system later »**.

| VM | OS | CPU | RAM | Disque | Réseau | Particularités |
|---|---|---|---|---|---|---|
| DC01 | Windows Server 2022 | 2 | 4 Go | 60 Go | NAT | UEFI |
| CL01 | Windows 11 x64 | 2 | 4-6 Go | 64 Go | NAT | Chiffrement : **« Only the files needed to support a TPM »** (ajoute le vTPM) |

- [ ] ⚠️ Ne coche **pas** *Virtualize Intel VT-x/EPT* : VBS est actif sur ton PC, la VM ne démarrerait pas.
- [ ] Monte l'ISO dans le lecteur CD et installe l'OS.
  - DC01 : **Windows Server 2022 Standard Evaluation (Desktop Experience)**.
  - CL01 : à l'écran de configuration, choisis **Sign-in options → Domain join instead**, puis un compte local `labadmin`.
- [ ] Ensuite : **VM → Install VMware Tools** → redémarrer.
- [ ] Snapshot **00-Clean** pour chaque VM.

---

## Phase 1 — DC01 : Active Directory

### 1.1 Nom, réseau, fuseau horaire
- [ ] **Server Manager → Local Server**
  - **Time zone** → *(UTC-05:00) Eastern Time*.
  - **Ethernet0** → clic droit sur la carte → **Properties → Internet Protocol Version 4 → Properties** :
    - IP `192.168.214.10`, masque `255.255.255.0`, passerelle `192.168.214.2`
    - DNS préféré `192.168.214.2` (temporaire)
  - **Computer name → Change** → `DC01` → redémarrer.

> **Pourquoi une IP fixe ?** Un contrôleur de domaine est aussi le serveur DNS du domaine : son adresse ne doit jamais changer.
> **Pourquoi .2 ?** C'est la passerelle NAT de VMware (VMnet8), qui donne accès à Internet.

### 1.2 Installer AD DS et créer la forêt
- [ ] **Server Manager → Manage → Add Roles and Features** → coche **Active Directory Domain Services** (accepte les outils) → **Install**.
- [ ] Drapeau jaune **→ Promote this server to a domain controller** :
  - **Add a new forest** → nom de domaine racine `corp.zerotrust.internal`.
  - Niveaux fonctionnels **Windows Server 2016** ; DNS coché ; mot de passe DSRM (phrase de passe de 16 caractères ou plus).
  - NetBIOS `CORP` → **Install** → redémarrage automatique.
- [ ] Connecte-toi en `CORP\Administrator`.

> **Pourquoi `.internal` ?** C'est un domaine de premier niveau réservé par l'ICANN en 2024 pour un usage privé. Il remplace l'ancien `.local`.
> Il n'est pas routable sur Internet : on corrigera les UPN à la phase 3. C'est un vrai cas de migration en entreprise.

### 1.3 DNS
- [ ] **Server Manager → Tools → DNS** → clic droit **DC01 → Properties → Forwarders → Edit** → `192.168.214.2` et `1.1.1.1`.
- [ ] Carte réseau → DNS préféré `192.168.214.10`, auxiliaire `127.0.0.1`.

> **Pourquoi ?** Le DC résout lui-même le domaine et transfère le reste vers Internet. Les postes clients utiliseront le DC comme DNS.

### 1.4 Unités d'organisation (modèle en tiers)
**Tools → Active Directory Users and Computers (ADUC)** → clic droit `corp.zerotrust.internal` → **New → Organizational Unit** (laisse *Protect from accidental deletion* coché) :

```
CORP
├── Admin
│   ├── Tier0   (Accounts, Groups)
│   ├── Tier1   (Accounts, Groups)
│   └── Tier2   (Accounts, Groups)
├── Staff       (Direction, Finances, TI, Security)   ← « Users » existe déjà (conteneur CN=Users par défaut)
├── Groups      (Security, Resource)
├── Workstations
│   └── Windows11
├── Servers
└── Disabled
```

> **Pourquoi des tiers ?** On sépare l'administration selon ce qu'elle contrôle :
> - **Tier 0** : AD, les DC, Entra Connect ;
> - **Tier 1** : les serveurs ;
> - **Tier 2** : les postes et le soutien.
>
> Un compte Tier 2 compromis ne doit jamais mener au Tier 0.
> L'OU `Admin` **ne sera pas synchronisée** vers le cloud.

📸 Arborescence des OU.

### 1.5 Utilisateurs
Dans chaque OU de département : clic droit → **New → User**. Coche **Password never expires** seulement si tu veux éviter les expirations pendant le lab.

| Prénom Nom | Nom d'ouverture de session | OU | Pilote ? |
|---|---|---|---|
| Isabelle Tremblay | isabelle.tremblay | Staff\Direction | oui |
| Émilie Roy | emilie.roy | Staff\Finances | oui |
| Catherine Morin | catherine.morin | Staff\Finances | non |
| Alexandre Lavoie | alexandre.lavoie | Staff\TI | oui |
| Olivier Gagné | olivier.gagne | Staff\TI | oui |
| Philippe Pelletier | philippe.pelletier | Staff\Security | oui |

Pour chacun, ouvre **Properties** :
- [ ] onglet *General* → **Office** ;
- [ ] onglet *Organization* → **Department** et **Job title**.

> **Pourquoi remplir ces attributs ?** Ils sont synchronisés vers Entra ID et servent aux groupes dynamiques, à la recherche et aux rapports.

### 1.6 Comptes admin séparés
Dans `Admin\Tier0\Accounts` → **New User** `t0-alavoie` (*ADM T0 - Alexandre Lavoie*), puis dans `Admin\Tier2\Accounts` → `t2-ogagne`.
- [ ] *Properties → Account* → coche **Account is sensitive and cannot be delegated** (pour `t0-alavoie`).

> **Pourquoi ?** On ne navigue jamais sur le Web ni ne lit ses courriels avec un compte admin. Le compte quotidien et le compte admin sont distincts.

### 1.7 Groupes (AGDLP)
Dans `Groups\Security`, crée ces groupes : **New → Group**, *Global / Security*.
- [ ] `GG-ZT-AllStaff` : les 6 utilisateurs.
- [ ] `GG-ZT-Intune-Pilot` : les utilisateurs pilotes.

Dans `Admin\Tier0\Groups` :
- [ ] `GG-T0-Admins` : membre `t0-alavoie`. Puis *Properties → Member Of → Add* → **Domain Admins**.

Dans `Admin\Tier2\Groups` :
- [ ] `GG-T2-Helpdesk` : membre `t2-ogagne`.

Dans `Groups\Resource` (*Domain local*) :
- [ ] `DL-ZT-FS-Finances-RW` : membre `GG-ZT-AllStaff` (exemple d'AGDLP).

> **AGDLP** : les comptes (**A**) vont dans des groupes globaux (**G**), qui vont dans des groupes de domaine local (**DL**), qui reçoivent les permissions (**P**).
> C'est le modèle classique d'attribution des droits sur les ressources.

### 1.8 Délégation au soutien
- [ ] Clic droit sur l'OU `Staff` → **Delegate Control** → ajoute `GG-T2-Helpdesk` → coche **Reset user passwords and force password change at next logon**.

> **Pourquoi ?** Le soutien peut réinitialiser des mots de passe **sans** être admin du domaine : c'est le moindre privilège.

### 1.9 Durcissement AD
- [ ] **Corbeille AD** : *Tools → Active Directory Administrative Center* → clic sur `corp (local)` → panneau de droite **Enable Recycle Bin**.
- [ ] **Protected Users** : ADUC → `Users` (conteneur par défaut) → **Protected Users** → ajoute `t0-alavoie`.
- [ ] **Stratégie de mot de passe fine (FGPP)** : ADAC → `corp` → `System` → **Password Settings Container** → *New → Password Settings* :
  - nom `FGPP-Tier0-Admins`, précédence 10, longueur minimale 20, verrouillage après 5 essais ;
  - **Directly Applies To** → `GG-T0-Admins`.
- [ ] **Stratégie du domaine** : *Tools → Group Policy Management* → `Default Domain Policy` → **Edit** → *Computer Configuration → Policies → Windows Settings → Security Settings → Account Policies → Password Policy* → **Minimum password length = 14**.

> **Pourquoi ?**
> - *Protected Users* interdit NTLM, la délégation et la mise en cache des identifiants pour ses membres.
> - La FGPP impose des règles plus strictes aux seuls admins.
> - La corbeille AD permet de restaurer un objet supprimé.

### 1.10 GPO qui préparent Intune
Dans *Group Policy Management*, clic droit sur l'OU **Workstations → Create a GPO in this domain, and Link it here**.

- [ ] `GPO-Workstations-MDM-AutoEnrollment` → **Edit** → *Computer Configuration → Policies → Administrative Templates → Windows Components → MDM* → **Enable automatic MDM enrollment using default Microsoft Entra credentials** = *Enabled*, **Select Credential Type to Use = User Credential**.
- [ ] `GPO-Workstations-Hardening` → **Edit** :
  - *Administrative Templates → Network → DNS Client* → **Turn off multicast name resolution** = *Enabled* ;
  - *Windows Components → Windows PowerShell* → **Turn on PowerShell Script Block Logging** = *Enabled*.

> **Pourquoi ?**
> - La 1re GPO inscrit automatiquement dans Intune les postes joints hybrides, sans action de l'utilisateur.
> - La 2e désactive LLMNR, vecteur d'empoisonnement (outil Responder, MITRE ATT&CK T1557.001), et journalise le PowerShell malveillant (événement 4104).

📸 GPMC avec les 2 GPO liées. Clic droit sur la GPO → **Save Report** : on la réutilisera dans Intune (phase 5.6).

- [ ] Snapshot **01-AD-ready**.

---

## Phase 2 — Surveillance Azure (portail)

> On la fait **tôt** : les premiers journaux Entra peuvent mettre plusieurs heures à arriver.

### 2.1 Abonnement et groupe de ressources
- [ ] https://portal.azure.com (compte admin du tenant) → **Subscriptions → + Add** (compte gratuit ou paiement à l'utilisation).
- [ ] **Resource groups → Create** :
  - nom `rg-zt-lab-monitoring`, région **Canada Central** ;
  - onglet *Tags* : `project = hybrid-zero-trust-lab`.

### 2.2 Espace de travail Log Analytics
- [ ] **Log Analytics workspaces → Create** → `law-zt-lab`, Canada Central.
- [ ] Une fois créé, ouvre **Usage and estimated costs → Daily cap** → **1 Go**.

> **Pourquoi un plafond ?** Il garantit que le lab ne coûte presque rien (moins de 2 $).

### 2.3 Gouvernance (AZ-104)
- [ ] **Azure Policy → Assignments → Assign policy** :
  - scope = `rg-zt-lab-monitoring` ;
  - définition **Allowed locations** ;
  - paramètres : *Canada Central*, *Canada East*.
- [ ] Workspace → **Locks → Add** → `lock-law-cannotdelete`, type **Delete**.
- [ ] **Cost Management → Budgets → Add** → 10 $ par mois, alertes à 80 % et 100 % vers ton courriel.

> **Pourquoi ?**
> - Résidence des données au Canada (au Québec, la Loi 25 encadre la communication de renseignements personnels hors Québec).
> - Le verrou empêche de supprimer les journaux de sécurité par erreur.
> - Le budget contrôle les coûts.

### 2.4 Envoyer les journaux Entra
- [ ] https://entra.microsoft.com → **Monitoring & health → Diagnostic settings → + Add diagnostic setting**.
- [ ] Coche *AuditLogs, SignInLogs, NonInteractiveUserSignInLogs, ServicePrincipalSignInLogs, ManagedIdentitySignInLogs* (+ *RiskyUsers, UserRiskEvents* si tu as P2).
- [ ] **Send to Log Analytics workspace** → `law-zt-lab`.

📸 Groupe de ressources (ressources + Policy + verrou).

---

## Phase 3 — Identité hybride

### 3.1 Suffixe UPN routable
- [ ] Sur DC01 : *Tools → Active Directory Domains and Trusts* → clic droit sur la racine → **Properties → UPN Suffixes** → ajoute `<tenant>.onmicrosoft.com`.
- [ ] ADUC → chaque utilisateur de `CORP\Users` :
  - *Properties → Account* → choisis le suffixe **@`<tenant>`.onmicrosoft.com** ;
  - onglet *General* → **E-mail** = la même adresse.

> **Pourquoi ?** L'UPN est l'identifiant de connexion dans le cloud. Avec `@corp.zerotrust.internal`, il est non routable : la synchronisation fonctionnerait, mais l'inscription Intune échouerait (erreur `0x8018002b`).
> Les comptes admin `t0-` / `t2-` gardent leur suffixe interne : ils ne seront pas synchronisés.

### 3.2 Installer Microsoft Entra Connect Sync
- [ ] Téléchargement : https://entra.microsoft.com → **Entra Connect → Get started → Manage** → télécharger le .msi.
  - Copie-le dans DC01 en glisser-déposer (VMware Tools).
  - Désormais, il n'est plus publié sur le Download Center.
- [ ] Si la fenêtre de connexion reste blanche : *Server Manager → Local Server → IE Enhanced Security Configuration* = **Off** pour les administrateurs.
- [ ] Lance l'installation → **Customize** :

| Écran | Choix | Pourquoi |
|---|---|---|
| User sign-in | **Password Hash Synchronization**, SSO décoché | Aucune dépendance sur site pour se connecter ; détection des mots de passe divulgués. Le SSO des postes hybrides passe par le PRT |
| Connect to Microsoft Entra ID | Ton compte Global Admin | Les nouvelles versions créent une identité d'application (certificat), plus de compte de synchronisation « utilisateur » |
| Connect your directories | Add Directory → **Create new AD account** → `CORP\Administrator` | L'assistant crée un compte AD dédié aux droits minimaux |
| Sign-in configuration | Coche **Continue without matching all UPN suffixes** | Le suffixe `.internal` reste « Not Added », c'est normal |
| Domain and OU filtering | **Sync selected** → uniquement `Staff`, `Groups\Security`, `Workstations` | Le Tier 0/1/2 n'est jamais exposé au cloud |
| Optional features | ✅ Password hash sync, ✅ **Password writeback** | Le SSPR cloud écrira le nouveau mot de passe dans AD |
| Configure | ✅ Start synchronization | |

### 3.3 Activer la jonction hybride
- [ ] Relance Entra Connect → **Configure → Configure device options → Configure Microsoft Entra hybrid join** → *Windows 10 or later domain-joined devices*.
- [ ] **SCP** : coche la forêt, *Authentication Service = Microsoft Entra ID* → **Add** (compte `CORP\Administrator`) → **Configure**.

> **Pourquoi ?** Le SCP (Service Connection Point) est un objet AD qui indique aux postes du domaine **à quel tenant s'inscrire**.

### 3.4 Vérifier
- [ ] Menu Démarrer → **Synchronization Service Manager** → les exécutions sont en *success*.
- [ ] Portail Entra → **Users** : tes 6 utilisateurs, *On-premises sync enabled = Yes*. Les comptes `t0-` et `t2-` **sont absents**, c'est voulu.
- [ ] Pour forcer une synchronisation (PowerShell sur DC01) : `Start-ADSyncSyncCycle -PolicyType Delta`.

📸 Utilisateurs synchronisés.

### 3.5 Licences par groupe
- [ ] https://admin.microsoft.com → **Facturation → Licences → Microsoft 365 Business Premium → Groupes → + Attribuer des licences** → `GG-ZT-AllStaff`. Même chose avec la licence P2 si tu l'as.

> **Pourquoi ?** Tu ajoutes quelqu'un au groupe **dans AD** et il reçoit sa licence automatiquement dans le cloud : c'est la gestion hybride du cycle de vie.

### 3.6 SSPR + writeback
- [ ] Entra → **Protection → Password reset** :
  - *Properties* → **Selected** → `GG-ZT-AllStaff` ;
  - *On-premises integration* → **Write back passwords** = Oui, **Allow users to unlock accounts** = Oui.

---

## Phase 4 — Identité Zero Trust

### 4.1 Comptes d'urgence (break-glass)
- [ ] Entra → **Users → New user → Create new user** :
  - `ea-breakglass01@<tenant>.onmicrosoft.com`, nom affiché *Emergency Access 01* ;
  - copie le mot de passe généré ;
  - *Properties* : **Usage location = Canada** ;
  - *Assignments* : **Global Administrator**.
- [ ] Répète pour `ea-breakglass02`.
- [ ] **Groups → New group** :
  - *Security* `SG-CA-Exclusion-EmergencyAccess` ;
  - **Microsoft Entra roles can be assigned to the group = Yes** ;
  - membres : les 2 comptes d'urgence.
- [ ] Sur chaque compte (en navigation privée) : https://mysignins.microsoft.com → **Security info → Add sign-in method → Passkey** (clé FIDO2 ou passkey dans Authenticator).
- [ ] Range les mots de passe hors ligne.

> **Pourquoi ?** Si une politique d'accès conditionnel te bloque, ces comptes te permettent de reprendre la main.
> Le groupe *role-assignable* est protégé : seul un admin privilégié peut en modifier les membres.

### 4.2 Méthodes d'authentification
- [ ] Entra → **Protection → Authentication methods → Policies** :
  - **Microsoft Authenticator** → Enable → All users ;
  - **Passkey (FIDO2)** → Enable → All users ;
  - **Temporary Access Pass** → Enable (60 min).
- [ ] **Registration campaign → Edit** → *Enabled*, Microsoft Authenticator.

> **Pourquoi ?** Les passkeys résistent à l'hameçonnage, contrairement aux SMS. Le TAP sert à intégrer un nouvel employé ou à remplacer un téléphone perdu.

### 4.3 Désactiver les paramètres de sécurité par défaut
- [ ] Entra → **Overview → Properties → Manage security defaults** → **Disabled** → *My organization is planning to use Conditional Access*.

> **Pourquoi ?** Les paramètres de sécurité par défaut et l'accès conditionnel ne peuvent pas coexister. L'accès conditionnel est plus fin.

### 4.4 Emplacement nommé
- [ ] **Protection → Conditional Access → Named locations → + Countries location** → `NL-Allowed-Countries` → **Canada**.

### 4.5 Les 9 politiques d'accès conditionnel
Chemin : **Protection → Conditional Access → + Create new policy**.

**Règles communes à toutes les politiques** :
- **Users → Exclude** → `SG-CA-Exclusion-EmergencyAccess` (+ *Directory roles : Directory Synchronization Accounts*).
- **Enable policy = Report-only**. Ne mets rien sur *On* avant la phase 8.

**Exemple détaillé — CA002 :**
1. Nom `CA002-Global-AllApps-AnyPlatform-RequireMFA`.
2. **Users** → Include *All users*, Exclude (voir ci-dessus).
3. **Target resources** → *All resources*.
4. **Grant** → *Grant access* → ✅ **Require multifactor authentication**.
5. **Enable policy** → *Report-only* → **Create**.

**Les autres politiques** (même structure) :

| Nom | Users | Resources | Conditions | Contrôle |
|---|---|---|---|---|
| CA001-Global-AllApps-AnyPlatform-BlockLegacyAuthentication | All users | All resources | *Client apps* : Exchange ActiveSync + Other clients | **Block** |
| CA003-Admins-AllApps-AnyPlatform-RequirePhishingResistantMFA | *Directory roles* : Global Admin, Security Admin, Conditional Access Admin, Intune Admin, User Admin, Privileged Role Admin… | All resources | — | Grant → **Require authentication strength : Phishing-resistant MFA** |
| CA004-Admins-AllApps-AnyPlatform-SessionControls | mêmes rôles | All resources | — | Session → **Sign-in frequency 4 h** + **Persistent browser : Never** |
| CA005-Global-AllApps-AnyPlatform-BlockNonAllowedCountries | All users | All resources | *Locations* : Include Any, **Exclude** NL-Allowed-Countries | **Block** |
| CA006-Global-RegisterOrJoinDevice-RequireMFA | All users | **User actions → Register or join devices** | — | Require MFA |
| CA007-Global-AllApps-Windows-RequireCompliantOrHybridJoined | All users | All resources | *Device platforms* : Windows | Require **compliant device** OU **Microsoft Entra hybrid joined device** (*Require one of*) |
| CA008 *(P2)* -HighUserRisk-SecurePasswordChange | All users | All resources | *User risk* : High | Require MFA **+** password change (*all*) ; Session : sign-in frequency *Every time* |
| CA009 *(P2)* -MediumHighSignInRisk-RequireMFA | All users | All resources | *Sign-in risk* : High, Medium | Require MFA ; sign-in frequency *Every time* |

> **Pourquoi report-only ?** La politique est évaluée et journalisée, mais ne bloque personne. Tu vois l'impact **avant** d'appliquer.
> C'est exactement ce qu'on fait en production.

📸 Liste des 9 politiques.

### 4.6 What If
- [ ] **Conditional Access → Policies → What If** → utilisateur `emilie.roy`, plateforme Windows → **What If** → regarde quelles politiques s'appliqueraient.

📸 Résultat du What If.

### 4.7 PIM *(P2)*
- [ ] **Users → New user** `adm.cloudops@<tenant>` (compte cloud uniquement, sans rôle direct).
- [ ] **Identity Governance → Privileged Identity Management → Microsoft Entra roles → Roles → Intune Administrator → + Add assignments** → `adm.cloudops` → type **Eligible**. Même chose pour *Security Administrator*.
- [ ] **Settings → Global Administrator → Edit** → durée d'activation max 2 h, MFA requise, justification requise, **approbation requise**.
- [ ] Test : connecte-toi en `adm.cloudops` → **PIM → My roles → Activate** avec une justification.

> **Pourquoi ?** C'est l'accès admin **juste-à-temps** : personne n'est admin en permanence, sauf les comptes d'urgence.

📸 Activation PIM.

---

## Phase 5 — Intune

Portail : https://intune.microsoft.com

### 5.1 Paramètres du tenant
- [ ] **Devices → Enrollment → Windows → Automatic Enrollment** → **MDM user scope = All** ; *WIP user scope = None*.
- [ ] Entra → **Devices → Device settings** :
  - *Users may join devices* = All ;
  - **Require MFA to register or join devices = No** (CA006 s'en charge) ;
  - **Enable Local Administrator Password Solution (LAPS) = Yes**.
- [ ] Intune → **Devices → Compliance → Compliance settings** → *Mark devices with no compliance policy assigned as* = **Not compliant**.
- [ ] **Tenant administration → Diagnostic settings → Add** → AuditLogs, OperationalLogs, DeviceComplianceOrg, Devices → `law-zt-lab`.

### 5.2 Filtre d'assignation
- [ ] **Tenant administration → Filters → Create** → `FLT-Windows11-Corporate`, plateforme *Windows 10 and later* :
  - `operatingSystemVersion` **GreaterThanOrEquals** `10.0.22000.0`
  - **And** `deviceOwnership` **Equals** `Corporate`

> **Pourquoi un filtre plutôt qu'un groupe dynamique ?** Le filtre est évalué au moment où l'appareil se connecte, sans le délai de calcul des groupes dynamiques.

### 5.3 Politique de conformité
- [ ] **Devices → Compliance → Create policy → Windows 10 and later** → `CP-Win11-Baseline` :
  - *Device Properties* → **Minimum OS version** `10.0.26100.0` (24H2 ; la 23H2 n'est plus prise en charge) ;
  - *System Security* → **Require encryption of data storage**, **Firewall**, **TPM**, **Antivirus**, **Antispyware**, **Microsoft Defender Antimalware**, **Real-time protection** = *Require* ;
  - *Device Health* (attestation BitLocker / Secure Boot) : **laisse Not configured** ;
  - *Actions* : marquer non conforme immédiatement ;
  - *Assignments* : `GG-ZT-AllStaff`.

> **Pourquoi pas Device Health ?** L'attestation d'intégrité est mesurée au démarrage et n'est pas fiable dans une VM. Sur du vrai matériel, on l'active.

### 5.4 Anneaux de mise à jour
**Devices → Windows updates → Update rings → Create** :
- [ ] `WUfB-Ring0-Pilot` : qualité 0 j, fonctionnalités 0 j, échéances 2 j / 7 j, grâce 1 j → `GG-ZT-Intune-Pilot`.
- [ ] `WUfB-Ring1-Broad` : qualité 7 j, fonctionnalités 30 j, échéances 3 j / 7 j, grâce 2 j → Include `GG-ZT-AllStaff`, **Exclude** `GG-ZT-Intune-Pilot`.

> **Pourquoi ?** Le pilote reçoit les mises à jour en premier. Si rien ne casse, tout le monde suit une semaine plus tard.

### 5.5 Sécurité des postes (Endpoint security)
Assignation de chaque profil : **Include → All devices → filtre `FLT-Windows11-Corporate` (Include)**.

| Profil | Chemin | Paramètres clés |
|---|---|---|
| ES-BitLocker-Win11 | Disk encryption → BitLocker | Require device encryption · Allow warning for other disk encryption = **Disabled** + Allow standard user encryption · Chiffrement **XTS-AES 256** · Pas de PIN au démarrage · Recovery password rotation = Enabled |
| ES-LAPS-Win11 | Account protection → Windows LAPS | Backup directory = **Microsoft Entra ID** · Password age 7 j · Longueur 16 · Complexité maximale · Post-authentication action = reset + logoff |
| ES-Defender-AV | Antivirus → Microsoft Defender Antivirus | Real-time, cloud protection = Allowed · Cloud block level = High · PUA = On · Network protection = Block |
| ES-ASR-Win11 | Attack surface reduction → ASR Rules | **Block** : vulnerable signed drivers, LSASS credential stealing, WMI persistence, Office child processes, obfuscated scripts, executable content from email, untrusted USB processes · **Audit** : *PSExec and WMI* (incompatible avec SCCM) |
| ES-Firewall-Win11 | Firewall → Windows Firewall | Domain / Private / Public = On · Inbound = Block |
| CFG-Win11-Hardening | Devices → Configuration → *Settings catalog* | Turn off multicast name resolution · PowerShell script block logging · **MDM Wins Over GP** |

> **Pourquoi ces choix ?**
> - **BitLocker silencieux** : l'utilisateur n'a rien à faire, la clé est déposée dans Entra.
> - **LAPS** : un mot de passe admin local unique par poste, ce qui bloque le mouvement latéral.
> - **ASR** : bloque les techniques des rançongiciels.
> - **MDM Wins Over GP** : pour un même paramètre, c'est Intune qui gagne sur la GPO.

### 5.6 Analyse des GPO
- [ ] **Devices → Group Policy analytics → Import** → les XML sauvegardés en 1.10 → lis le pourcentage de prise en charge MDM.

📸 Group Policy analytics.

### 5.7 Applications
- [ ] **Apps → Windows → Add → Microsoft 365 Apps** → Required → `GG-ZT-Intune-Pilot`.
- [ ] **Apps → Windows → Add → Microsoft Store app (new)** → « Company Portal » → Required → `GG-ZT-AllStaff`.

---

## Phase 6 — CL01 : du domaine à Intune

### 6.1 Jonction au domaine
- [ ] CL01 → **Paramètres → Réseau → Ethernet → Attribution du serveur DNS → Modifier** → manuel → `192.168.214.10`.
- [ ] **Paramètres → Système → Informations système → Domaine ou groupe de travail → Modifier** → nom `CL01`, domaine `corp.zerotrust.internal` → compte `CORP\Administrator` → redémarrer.
- [ ] Sur DC01, ADUC : déplace l'ordinateur `CL01` de `Computers` vers **`Workstations\Windows11`**.

> **Pourquoi le déplacer ?** C'est là que s'appliquent les GPO et c'est une OU synchronisée. Sans ça, il n'y aurait pas de jonction hybride.

### 6.2 Suivre la jonction hybride
- [ ] CL01 : connecte-toi en **`CORP\emilie.roy`**.
- [ ] Invite de commandes : `gpupdate /force`, puis `dsregcmd /status`.
- [ ] DC01 : `Start-ADSyncSyncCycle -PolicyType Delta` (l'ordinateur est synchronisé vers Entra).
- [ ] Déconnexion / reconnexion d'Émilie, puis `dsregcmd /status` → **AzureAdJoined : YES**, **DomainJoined : YES**, **AzureAdPrt : YES**.

> **Ce qui se passe en coulisse :**
> 1. Le poste lit le SCP dans AD.
> 2. Il génère un certificat et l'écrit dans son objet ordinateur AD.
> 3. Entra Connect synchronise cet objet vers le cloud.
> 4. Le poste termine son inscription.
> 5. L'utilisatrice obtient un PRT (jeton d'authentification principal) : c'est son SSO vers le cloud.

📸 `dsregcmd /status`.

### 6.3 Inscription Intune
- [ ] Attends 5 à 10 minutes : la GPO crée une tâche planifiée qui inscrit le poste. Vérifie dans **Paramètres → Comptes → Accès professionnel ou scolaire**.
- [ ] Intune → **Devices → Windows** → CL01 apparaît (*Join type : Microsoft Entra hybrid joined*), puis passe à **Compliant**. Si besoin, redémarre après le chiffrement BitLocker.

📸 CL01 *Compliant*.

### 6.4 Preuves de sécurité
- [ ] Mot de passe LAPS : Entra → **Devices → CL01 → Local administrator password recovery → Show**.
- [ ] Clé BitLocker : Entra → **Devices → CL01 → BitLocker keys**.
- [ ] Action à distance : Intune → **CL01 → Rotate local admin password**.
- [ ] Sur CL01 : *Sécurité Windows → Protection contre les virus* (antivirus actif) et `manage-bde -status` (chiffrement XTS-AES 256).

📸 Mot de passe LAPS + clé BitLocker (floute les valeurs).

---

## Phase 7 — *(Bonus)* CL02 infonuagique
- [ ] Entra → **Groups → New group** `SG-Intune-AutopilotDP-Devices` (Security, *Assigned*) → **Owners → + Add** → *Intune Provisioning Client*.
- [ ] Intune → **Devices → Enrollment → Windows → Device preparation policies → Create** :
  - groupe d'appareils ci-dessus ;
  - User-driven, Microsoft Entra joined, utilisateur Standard ;
  - assignation `GG-ZT-Intune-Pilot`.
- [ ] Assigne Company Portal en **Required** au groupe `SG-Intune-AutopilotDP-Devices`.
- [ ] Nouvelle VM CL02 → à l'écran de configuration de Windows : **Configurer pour le travail ou l'école** → `emilie.roy@<tenant>.onmicrosoft.com`.
- [ ] `dsregcmd /status` → **AzureAdJoined YES / DomainJoined NO**.

> **Pourquoi ?** C'est la cible moderne : aucun lien avec AD, déploiement sans image.
> Microsoft documente cette fonction pour des appareils physiques. Si l'écran « device preparation » n'apparaît pas en VM, la jonction Entra + Intune se fait quand même.

---

## Phase 8 — Validation et démo

### 8.1 Appliquer les politiques (Report-only → **On**), dans cet ordre
1. [ ] CA001, CA002, CA006.
2. [ ] CA005 (si tu n'utilises pas de VPN étranger).
3. [ ] **CA007** — seulement quand CL01 est *Compliant*.
4. [ ] CA003 / CA004 — seulement après avoir enregistré une passkey sur **ton** compte admin.

> Garde un compte break-glass à portée de main pendant cette étape.

### 8.2 La démo
- [ ] Sur ton PC (non géré), en navigation privée : https://myapps.microsoft.com en tant qu'`emilie.roy` → **« You can't get there from here »** 📸
- [ ] Sur CL01 : même adresse → accès OK 📸
- [ ] Entra → **Sign-in logs** → clique une connexion → onglet **Conditional Access** 📸
- [ ] Connecte-toi une fois avec `ea-breakglass01` (pour l'alerte de 8.3).

### 8.3 Journaux et KQL
- [ ] Azure → `law-zt-lab` → **Logs** → colle les requêtes du dossier [`automation/infra/kql`](../../automation/infra/kql), par exemple `01-ca-report-only-impact.kql` 📸
- [ ] **Alerts → Create → Alert rule** sur le workspace :
  - condition *Custom log search* ;
  - requête `SigninLogs | where UserPrincipalName startswith "ea-breakglass"` ;
  - seuil > 0, toutes les 5 min ;
  - action : courriel.
- [ ] Entra → **Monitoring & health → Workbooks → Conditional Access Insights and Reporting** 📸

### 8.4 Publier
- [ ] Ajoute tes captures dans [`docs/screenshots`](../screenshots/README.md), ce que tu as appris et tes décisions (voir [`choix-techniques.md`](choix-techniques.md)).

---

## Dépannage rapide

| Problème | Solution |
|---|---|
| La VM ne démarre pas | Décoche *Virtualize Intel VT-x/EPT* |
| « Ce PC ne peut pas exécuter Windows 11 » | Ajoute le vTPM (chiffrement partiel), UEFI + Secure Boot, 4 Go de RAM minimum |
| La fenêtre de connexion d'Entra Connect est blanche | Désactive IE Enhanced Security Configuration |
| Les utilisateurs ne se synchronisent pas | Vérifie le filtrage par OU ; `Start-ADSyncSyncCycle -PolicyType Initial` |
| `AzureAdJoined : NO` | CL01 est-il dans `Workstations\Windows11` ? Fais une sync delta, puis déconnexion / reconnexion. Journal : *Applications and Services Logs → Microsoft → Windows → User Device Registration → Admin* |
| Erreur Intune `0x8018002b` | L'UPN n'est pas en `@<tenant>.onmicrosoft.com`, ou l'utilisatrice n'a pas de licence / n'est pas dans le MDM user scope |
| Poste *Not compliant* | *Accès professionnel → Infos → Synchroniser* ; redémarre après BitLocker |
| Bloqué par une politique d'accès conditionnel | Connecte-toi avec `ea-breakglass01` et remets la politique en report-only |
| Aucun journal dans Log Analytics | Patience : le premier flux est lent |
