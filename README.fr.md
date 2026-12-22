# Lab Zero Trust hybride : Active Directory · Microsoft Entra ID · Intune · Azure Monitor

Un environnement Microsoft hybride construit **à la main**, de bout en bout : Active Directory sur site synchronisé avec Microsoft Entra ID, accès protégé selon l'approche **Zero Trust** (MFA résistante à l'hameçonnage, Conditional Access, PIM), journaux et alertes dans Azure Log Analytics, et un poste Windows 11 **joint en hybride et géré par Intune**.

[![CI](https://github.com/buildwithRiyad-0x/ad-entra-id-intune-zero-trust-lab/actions/workflows/ci.yml/badge.svg)](https://github.com/buildwithRiyad-0x/ad-entra-id-intune-zero-trust-lab/actions/workflows/ci.yml)

🇬🇧 [English version](README.md)

![Architecture cible du lab : DC01 et CL01 sur site, Microsoft Entra ID, Microsoft Intune et Azure Monitor](docs/architecture/architecture-diagram.png)

*Architecture **cible** (état final visé : CL01 conforme, Conditional Access appliqué). L'état réel de chaque phase est dans le tableau [Avancement](#avancement).*

---

## En 30 secondes

J'ai bâti seul, de A à Z, l'environnement informatique d'une petite entreprise, puis je l'ai sécurisé selon l'approche Zero Trust (« ne jamais faire confiance, toujours vérifier ») : chaque connexion est évaluée selon **qui** se connecte, **depuis quel appareil**, **d'où** et avec **quel niveau de risque**.

- **Construit à la main** dans les portails et consoles : Entra admin center, Intune admin center, portail Azure, ADUC, GPMC, Entra Connect. Réalisé en novembre et décembre 2026.
- **2 VM** sous VMware Workstation Pro 17 : DC01 (Windows Server 2022, AD DS, DNS, Entra Connect Sync) et CL01 (Windows 11 Pro 26H2, Secure Boot, vTPM). Licences d'essai Microsoft 365 Business Premium et Entra ID P2.
- **9 politiques Conditional Access** en Report-only, **PIM** sur les rôles d'administration, **2 comptes d'urgence** surveillés par une alerte Sev 0 qui s'est réellement déclenchée.
- **CL01 joint en hybride** et **inscrit dans Intune** par GPO : 8 des 9 paramètres de conformité respectés, le chiffrement est en cours de correction.
- **8 incidents réels** diagnostiqués et documentés. La relecture des preuves a révélé **6 erreurs de configuration**, corrigées avant toute application.
- **Bonus** : une version scriptée (PowerShell, Microsoft Graph, modèle ARM, KQL) validée hors ligne par la CI. Elle **n'a pas été exécutée de bout en bout sur un tenant**.

**Pourquoi c'est pertinent pour un employeur :** beaucoup d'organisations utilisent exactement ce modèle hybride. Ce lab montre que je sais le construire, le sécuriser, le dépanner à partir des codes d'erreur et le documenter pour que quelqu'un d'autre puisse le vérifier.

| Risque pour l'entreprise | Contrôle dans ce lab | Preuve |
|---|---|---|
| Un seul mot de passe volé suffit pour entrer | MFA pour tous les utilisateurs (CA002), authentification héritée bloquée (CA001) | [Politiques CA](docs/screenshots/06-conditional-access-policies.png) |
| Les administrateurs se font hameçonner | MFA résistante à l'hameçonnage pour les admins (CA003), passkeys (FIDO2) ; SMS et appel vocal désactivés | [Méthodes d'authentification](docs/screenshots/05-authentication-methods.png) |
| Des comptes admin avec des privilèges permanents | PIM : rôles éligibles, activation de Global Administrator limitée à 2 h avec MFA, justification et approbation | [Réglages PIM](docs/screenshots/08-pim-global-admin-settings.png) |
| Une compromission d'AD s'étend au nuage | Administration AD par niveaux ; comptes admin jamais synchronisés ; rôles Entra attribués uniquement à des comptes 100 % infonuagiques | [Structure des UO](docs/screenshots/01-ad-tiered-ou-structure.png) · [Utilisateurs](docs/screenshots/04-synced-users.png) |
| Des appareils non gérés ou en mauvais état accèdent aux données | Politique de conformité Intune + CA007 (appareil conforme ou joint en hybride exigé) | [Politique de conformité](docs/screenshots/14-intune-compliance-policy.png) |
| Portable perdu, mouvement latéral, techniques de rançongiciel | BitLocker XTS-AES 256 (rechiffrement de CL01 🔄), Windows LAPS (mot de passe admin local unique par poste), 8 règles ASR | [Guide Intune](docs/guide/05-intune.md) |
| Une attaque passe inaperçue | Journaux Entra dans Log Analytics ; alerte Sev 0 sur toute connexion d'un compte d'urgence, déclenchée et triée | [Alerte déclenchée](docs/screenshots/12-break-glass-alert-fired.png) |
| Une politique mal conçue bloque tout le monde | Report-only d'abord, What If, deux comptes d'urgence exclus de toutes les politiques | [What If](docs/screenshots/07-what-if-break-glass-excluded.png) |

> Les 9 politiques Conditional Access sont en **Report-only** : évaluées et journalisées, pas encore appliquées. Leur application est l'objet de la [phase 8](docs/guide/08-validation-and-demo.md) (⏳ planifiée).

**Mots-clés :** Active Directory · Group Policy · DNS · Microsoft Entra ID · Entra Connect Sync · Conditional Access · MFA · Passkeys (FIDO2) · PIM · Identity Protection · Microsoft Intune · BitLocker · Windows LAPS · ASR · Windows Update for Business · Azure Monitor · Log Analytics · KQL · Azure Policy · PowerShell · VMware

---

## Ce que ce lab démontre

| Domaine | Ce que j'ai fait | Preuve |
|---|---|---|
| **Active Directory** | Forêt `corp.zerotrust.internal`, UO par service, **modèle d'administration par niveaux** (Tier 0/1/2) avec comptes admin séparés jamais synchronisés, groupes AGDLP, FGPP Tier 0 (20 caractères min.), Protected Users, corbeille AD, délégation au soutien technique | [Structure des UO](docs/screenshots/01-ad-tiered-ou-structure.png) |
| **Group Policy** | 2 GPO liées à l'UO `Workstations` : inscription MDM automatique, LLMNR désactivé (contre l'empoisonnement de type Responder), journalisation des blocs de script PowerShell | [GPO liées](docs/screenshots/02-gpo-linked-to-workstations.png) |
| **Identité hybride** | Entra Connect Sync : Password Hash Sync + password writeback, filtrage par UO, Seamless SSO, PTA et fédération désactivés volontairement (SSO par le PRT), suffixe UPN routable, SCP de jonction hybride créé en PowerShell | [Entra Connect](docs/screenshots/03-entra-connect-sync-health.png) · [Utilisateurs synchronisés](docs/screenshots/04-synced-users.png) |
| **Authentification** | Passkeys (FIDO2), Microsoft Authenticator, Temporary Access Pass ; SMS et appel vocal désactivés | [Méthodes](docs/screenshots/05-authentication-methods.png) |
| **Conditional Access** | 9 politiques en Report-only : blocage de l'authentification héritée, MFA pour tous, MFA résistante à l'hameçonnage pour les admins, pays autorisés, appareil conforme ou joint en hybride, risque utilisateur et risque de connexion (P2) ; exclusion des comptes d'urgence prouvée avec What If | [Politiques](docs/screenshots/06-conditional-access-policies.png) · [What If](docs/screenshots/07-what-if-break-glass-excluded.png) |
| **Accès privilégié (PIM)** | Global Administrator : activation de 2 h max, MFA, justification, approbation ; compte admin éligible (Intune Administrator, Security Administrator) ; seuls les comptes d'urgence restent Global Administrator actifs en permanence | [Réglages](docs/screenshots/08-pim-global-admin-settings.png) · [Rôles éligibles](docs/screenshots/09-pim-eligible-admin-roles.png) · [Comptes d'urgence](docs/screenshots/10-pim-break-glass-permanent.png) |
| **Détection** | Journaux Entra et Intune vers Log Analytics, requêtes KQL, règle d'alerte Sev 0 sur toute connexion d'un compte d'urgence : **déclenchée réellement**, triée et fermée avec un commentaire | [KQL](docs/screenshots/11-kql-break-glass-signins.png) · [Alerte](docs/screenshots/12-break-glass-alert-fired.png) |
| **Gouvernance Azure** | Azure Policy *Allowed locations* (régions canadiennes), verrou anti-suppression, budget avec alertes, plafond quotidien de 1 Go, étiquettes | [Guide, phase 2](docs/guide/02-azure-monitoring.md) |
| **Posture** | Identity Secure Score de référence : **57,20 %**, mesuré avant la phase 8 | [Secure Score](docs/screenshots/13-identity-secure-score-baseline.png) |
| **Intune** | Conformité `CP-Win11-Baseline` (OS min. 24H2, pare-feu, TPM, Defender, chiffrement), anneaux Windows Update for Business pilote et large, BitLocker XTS-AES 256, Windows LAPS (sauvegarde vers Entra ID), 8 règles ASR, filtre d'assignation | [Conformité](docs/screenshots/14-intune-compliance-policy.png) |
| **Poste hybride** | CL01 : jonction au domaine → jonction hybride (clé dans le TPM, PRT obtenu) → inscription Intune par GPO | [dsregcmd](docs/screenshots/15-cl01-hybrid-join-dsregcmd.png) · [Entra](docs/screenshots/16-cl01-entra-hybrid-joined.png) |
| **Dépannage** | 8 incidents réels, du journal VMware aux codes d'erreur `dsregcmd` et Intune | [Incidents](docs/troubleshooting.md) |

---

## Preuves à la une

<table>
  <tr>
    <td width="50%" valign="top">
      <a href="docs/screenshots/07-what-if-break-glass-excluded.png"><img src="docs/screenshots/07-what-if-break-glass-excluded.png" alt="What If : aucune des 9 politiques Conditional Access ne s'applique au compte d'urgence" width="400"></a><br>
      <b>What If</b> : pour un compte d'urgence, les 9 politiques sont sous <i>Policies that will not apply</i> (exclusion par <i>Users and groups</i> ; CA006 cible une action utilisateur).
    </td>
    <td width="50%" valign="top">
      <a href="docs/screenshots/08-pim-global-admin-settings.png"><img src="docs/screenshots/08-pim-global-admin-settings.png" alt="PIM : réglages du rôle Global Administrator" width="400"></a><br>
      <b>PIM</b> : Global Administrator activable 2 h au maximum, avec MFA, justification et approbation.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <a href="docs/screenshots/11-kql-break-glass-signins.png"><img src="docs/screenshots/11-kql-break-glass-signins.png" alt="KQL : tentatives de connexion des comptes d'urgence dans Log Analytics" width="400"></a><br>
      <b>KQL</b> : tentatives de connexion d'un compte d'urgence (codes 50126 et 50055), Conditional Access <code>notApplied</code>.
    </td>
    <td width="50%" valign="top">
      <a href="docs/screenshots/15-cl01-hybrid-join-dsregcmd.png"><img src="docs/screenshots/15-cl01-hybrid-join-dsregcmd.png" alt="dsregcmd /status sur CL01 : jonction hybride réussie" width="400"></a><br>
      <b>dsregcmd /status</b> : CL01 joint en hybride, clé protégée par le TPM, <code>DeviceAuthStatus SUCCESS</code>, PRT obtenu.
    </td>
  </tr>
</table>

Les 16 captures, caviardées et expliquées : [galerie de preuves](docs/screenshots/README.md) *(en anglais)*.

---

## Avancement

| Phase | Contenu | État | Guide |
|---|---|---|---|
| 0 | Préparation : ISO, tenant, licences d'essai, VM, instantanés | ✅ Terminé | [Index](docs/guide/README.md#phase-0-preparation) |
| 1 | Active Directory sur site (DC01) : UO par niveaux, AGDLP, FGPP, GPO | ✅ Terminé | [01](docs/guide/01-active-directory.md) |
| 2 | Surveillance et gouvernance Azure : Log Analytics, KQL, alerte Sev 0, Azure Policy, budget | ✅ Terminé | [02](docs/guide/02-azure-monitoring.md) |
| 3 | Identité hybride : Entra Connect Sync (PHS + writeback), filtrage par UO, SCP | ✅ Terminé | [03](docs/guide/03-hybrid-identity.md) |
| 4 | Identité Zero Trust : comptes d'urgence, méthodes d'authentification, 9 politiques, PIM, Identity Protection | ✅ Terminé (politiques en Report-only) | [04](docs/guide/04-zero-trust-access.md) |
| 5 | Intune : conformité, anneaux de mises à jour, BitLocker, Windows LAPS, ASR | ✅ Terminé (certains éléments ✂️) | [05](docs/guide/05-intune.md) |
| 6 | CL01 : jonction au domaine → jonction hybride → inscription Intune | 🔄 En cours | [06](docs/guide/06-cl01-hybrid-join-and-intune.md) |
| 7 | CL02 : poste Windows 11 100 % infonuagique (Entra joined) | ✂️ Retiré | [Index](docs/guide/README.md#phases) |
| 8 | Application des politiques (Report-only → On), démo, preuves finales | ⏳ Planifié | [08](docs/guide/08-validation-and-demo.md) |

**Légende :** ✅ Terminé · 🔄 En cours · ⏳ Planifié · ✂️ Retiré volontairement pour garder le lab ciblé

- **Phase 6, reste à faire :** rechiffrement BitLocker en XTS-AES 256 pour que CL01 soit *Compliant*, preuve du mot de passe LAPS et de la clé de récupération BitLocker dans Entra ID, `manage-bde -status`.
- **Phase 5, ✂️ retiré :** profils antivirus et pare-feu séparés, profil de durcissement *settings catalog*, Group Policy analytics, déploiement d'applications.
- **Phase 8 :** les politiques Conditional Access sont aujourd'hui **évaluées et journalisées, pas appliquées**. La démo prévue : connexion bloquée par CA007 depuis le PC hôte non géré, autorisée depuis CL01.

---

## Dépannage : incidents réels

| Problème | Cause racine | Correctif |
|---|---|---|
| Jonction hybride bloquée à la phase *discover* (`0x801c001d`) | Le poste ne trouvait pas le SCP : l'assistant Entra Connect qui devait le créer ne pouvait pas s'authentifier | SCP créé manuellement en PowerShell, selon la procédure documentée par Microsoft |
| Phase *join* en erreur `0x801c03f3` (`error_missing_device`) | Domaine géré (PHS) : Entra Connect n'avait pas encore exporté l'objet ordinateur avec son `userCertificate` | Synchronisation delta, puis relance de la tâche `Automatic-Device-Join` |
| Inscription Intune en échec silencieux (`0x80180018`, MENROLL_E_USERLICENSE) | Aucune licence Intune pour l'utilisateur (licences par groupe non appliquées) | Licence attribuée, tâche relancée, poste inscrit |
| Conformité « Error » sur le chiffrement | Le chiffrement automatique de Windows 11 avait chiffré le disque en XTS-AES 128 avant l'arrivée de la politique Intune | Déchiffrement, puis rechiffrement silencieux en XTS-AES 256 par Intune (🔄 en cours) |
| Relecture des preuves avant publication | 6 erreurs de configuration réelles (CA009 sans ressource cible, CA006 mal ciblée, approbation PIM sans approbateur, etc.) | Toutes corrigées avant toute application |

Les 8 incidents en détail (symptôme → diagnostic → cause racine → correctif → leçon) : [docs/troubleshooting.md](docs/troubleshooting.md) *(en anglais)*.

---

## Décisions clés

- **Tester avant d'appliquer.** Les 9 politiques sont en Report-only, vérifiées avec What If et par la relecture des preuves, avant de passer à On.
- **Ce qu'on retire en protection, on le compense en détection.** Les comptes d'urgence échappent aux politiques, donc chaque tentative de connexion déclenche une alerte Sev 0.
- **Les comptes qui contrôlent Active Directory ne vont jamais dans le nuage.** Comptes admin séparés par niveau, exclus de la synchronisation par le filtrage par UO.
- **Aucun droit d'administration permanent au quotidien.** Les rôles sensibles sont *éligibles* dans PIM : activés au besoin, pour une durée limitée. Seuls les 2 comptes d'urgence restent Global Administrator en permanence, sous surveillance.
- **Password Hash Sync, sans Seamless SSO ni PTA.** Aucune dépendance sur site pour l'authentification ; le SSO des postes joints en hybride passe par le PRT.
- **MFA résistante à l'hameçonnage.** Les admins sont ciblés par CA003 (passkeys FIDO2) ; SMS et appel vocal sont désactivés.
- **Forêt `.internal` non routable, suffixe UPN routable.** Reproduit le cas fréquent d'une ancienne forêt en `.local` ; sans UPN routable, l'inscription Intune échoue.
- **Filtres d'assignation et conformité adaptée aux VM.** Les profils de sécurité des points de terminaison ciblent *All devices* + `FLT-Windows11-Corporate` ; l'attestation d'intégrité (Device Health Attestation) n'est pas exigée sur les VM (*Not configured*), mais le chiffrement reste obligatoire.

Toutes les décisions (contexte, décision, raison, alternative écartée) : [docs/design-decisions.md](docs/design-decisions.md) *(en anglais)* · version française d'origine : [docs/fr/choix-techniques.md](docs/fr/choix-techniques.md).

---

## Compétences démontrées

Alignées sur **SC-300** (identité), **MD-102** (postes de travail) et **AZ-104** (Azure). Correspondance complète : **[matrice des compétences](docs/skills-matrix.md)** *(en anglais)* · [détail MD-102 / AZ-104](docs/certifications-md102-az104.md).

| Domaine | Compétences et mots-clés | Preuve |
|---|---|---|
| Active Directory | AD DS, DNS, conception des UO, administration par niveaux, AGDLP, FGPP, Protected Users, délégation, Group Policy | [01](docs/screenshots/01-ad-tiered-ou-structure.png) · [02](docs/screenshots/02-gpo-linked-to-workstations.png) |
| Identité hybride | Entra Connect Sync, PHS, password writeback, filtrage par UO, suffixe UPN, SCP, jonction hybride, PRT | [03](docs/screenshots/03-entra-connect-sync-health.png) · [04](docs/screenshots/04-synced-users.png) · [15](docs/screenshots/15-cl01-hybrid-join-dsregcmd.png) · [16](docs/screenshots/16-cl01-entra-hybrid-joined.png) |
| Identité et accès (SC-300) | Conditional Access, MFA, passkeys (FIDO2), TAP, emplacements nommés, What If, Identity Protection, comptes d'urgence | [05](docs/screenshots/05-authentication-methods.png) · [06](docs/screenshots/06-conditional-access-policies.png) · [07](docs/screenshots/07-what-if-break-glass-excluded.png) |
| Accès privilégié (SC-300) | Attributions éligibles PIM, réglages d'activation, flux d'approbation, moindre privilège | [08](docs/screenshots/08-pim-global-admin-settings.png) · [09](docs/screenshots/09-pim-eligible-admin-roles.png) · [10](docs/screenshots/10-pim-break-glass-permanent.png) |
| Gestion des postes (MD-102) | Inscription automatique par GPO, politiques de conformité, filtres d'assignation, anneaux de mises à jour, BitLocker, Windows LAPS, ASR | [14](docs/screenshots/14-intune-compliance-policy.png) · [Guide Intune](docs/guide/05-intune.md) |
| Administration Azure (AZ-104) | Groupes de ressources, étiquettes, Azure Policy, verrous de ressources, budgets, paramètres de diagnostic, groupes d'actions | [Guide de surveillance](docs/guide/02-azure-monitoring.md) |
| Surveillance et détection | Log Analytics, KQL, règles d'alerte planifiées sur les journaux, triage des alertes | [11](docs/screenshots/11-kql-break-glass-signins.png) · [12](docs/screenshots/12-break-glass-alert-fired.png) · [13](docs/screenshots/13-identity-secure-score-baseline.png) |
| Dépannage | `dsregcmd`, Observateur d'événements, `schtasks`, `gpresult`, `manage-bde`, codes d'erreur Entra et MDM | [Incidents](docs/troubleshooting.md) |
| Automatisation (bonus) | PowerShell, Microsoft Graph, modèles ARM, Pester, PSScriptAnalyzer, GitHub Actions | [automation/](automation/README.md) |

---

## Plan de la documentation

La documentation détaillée est **en anglais**. Le guide d'origine complet, étape par étape, est **en français** : [docs/fr/guide-etape-par-etape.md](docs/fr/guide-etape-par-etape.md).

**Par où commencer :** 2 minutes → [galerie de preuves](docs/screenshots/README.md) · 10 minutes → [matrice des compétences](docs/skills-matrix.md) · entrevue technique → [dépannage](docs/troubleshooting.md) et [décisions d'architecture](docs/design-decisions.md).

| Document | Pour qui | Contenu |
|---|---|---|
| [Galerie de preuves](docs/screenshots/README.md) | Recruteur, gestionnaire | Les 16 captures caviardées, expliquées |
| [Matrice des compétences](docs/skills-matrix.md) | Recruteur | Compétences → preuves → objectifs de certification (SC-300, MD-102, AZ-104, bases de SC-200) |
| [Guide de construction](docs/guide/README.md) | Technicien | Phase par phase : quoi, pourquoi, comment vérifier |
| [Décisions d'architecture](docs/design-decisions.md) *(EN)* | Gestionnaire, technicien | Chaque décision : contexte, choix, raison, alternative écartée |
| [Dépannage](docs/troubleshooting.md) | Technicien, intervieweur | Les 8 incidents réels |
| [Correspondance MD-102 et AZ-104](docs/certifications-md102-az104.md) | Recruteur technique | Lien entre le lab et les compétences des certifications |
| [Version scriptée](automation/README.md) | Technicien | Bonus PowerShell, Microsoft Graph, ARM et KQL ; validé hors ligne par la CI, non exécuté de bout en bout sur un tenant |
| [Guide étape par étape](docs/fr/guide-etape-par-etape.md) *(FR)* | Technicien francophone | Le guide d'origine complet : où cliquer, quoi saisir, pourquoi, comment vérifier |
| [Choix techniques d'origine](docs/fr/choix-techniques.md) *(FR)* | Gestionnaire, technicien | Les décisions d'origine, en français |

---

## Organisation du dépôt

```
README.md                    Page d'accueil (anglais)
README.fr.md                 Page d'accueil (français) ← vous êtes ici
docs/
  architecture/              Schéma de l'architecture cible (PNG + source HTML)
  screenshots/               Galerie de preuves + les 16 captures caviardées
  guide/                     Guide de construction, phase par phase (anglais)
  design-decisions.md        Décisions d'architecture (ADR)
  troubleshooting.md         Incidents réels
  skills-matrix.md           Compétences → preuves → certifications
  certifications-md102-az104.md
  fr/                        Guide étape par étape et choix techniques d'origine (français)
automation/                  Version scriptée bonus (PowerShell, Graph, ARM, KQL, tests Pester)
.github/workflows/ci.yml     CI : PSScriptAnalyzer, Pester, validation du modèle ARM
LICENSE                      MIT
```

---

## À propos

**Riyad Trii** : administrateur des identités et des postes de travail Microsoft (Entra ID, Intune, Active Directory, Azure, PowerShell). Expérience pratique en environnement hybride dans le secteur public. Bilingue français et anglais.

<!-- LinkedIn: add profile link -->

> Lab personnel avec des utilisateurs fictifs. Aucune donnée réelle d'employeur ni de client. Les captures sont caviardées (domaine du tenant, identifiants). Non affilié à Microsoft. Licence [MIT](LICENSE).
